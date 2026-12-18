import Foundation
import JavaScriptCore

/// Sandboxed runner for v2 script site configs (see
/// AI-SITE-CONFIG.md, "Script configs (v2)").
///
/// The script only transforms text the app already fetched into
/// board/post rows. The JSContext exposes no host objects — no
/// network, file system, Keychain, app state, or console bridge —
/// only the pure-text `extractLiteral` helper prelude (rev 3).
/// so a script cannot reach anything; the worst a malicious one
/// can do is return misleading rows, which the import preview
/// gate exists to catch.
///
/// Timeout: JavaScriptCore has no public interrupt API, so each
/// call runs on a background queue with a hard budget and the
/// context is abandoned on overrun (the result is discarded and
/// extraction falls back). An abandoned `while (true) {}` keeps
/// burning its thread until it returns on its own — it cannot
/// hang the list, but repeated calls to a hostile script can
/// accumulate spinning threads, which is why the budget is
/// small and every call gets a fresh context/virtual machine.
final class SiteScriptEngine {
    static let shared = SiteScriptEngine()
    private init() {}

    /// Per-call budget: script load + function call.
    static let timeout: TimeInterval = 0.5
    static let maxBoards = 500
    static let maxPosts = 200
    static let maxFieldLength = 500
    /// Approximate serialized-output cap (sum of field lengths).
    static let maxOutputCharacters = 256 * 1024

    /// Host helper injected before every script (contract rev 3):
    /// `extractLiteral(html, name)` finds an embedded JS/JSON
    /// literal (`name = [...]`, `name: {...}`, `"name": [...]`)
    /// and returns the parsed value, or null. Balanced-bracket
    /// scan respecting strings/escapes — the extraction step AI
    /// scripts kept getting wrong with non-greedy regexes.
    /// Pure text transform: no network, cookies, or host access.
    static let helperPrelude = """
    function extractLiteral(html, name) {
      if (typeof html !== "string" || !name) return null;
      var esc = String(name).replace(/[.*+?^${}()|[\\]\\\\]/g, "\\\\$&");
      var re = new RegExp("(?:^|[^A-Za-z0-9_$])\\\"?" + esc + "\\\"?\\\\s*[:=]\\\\s*", "g");
      var m;
      while ((m = re.exec(html)) !== null) {
        var i = m.index + m[0].length;
        var open = html[i];
        if (open !== "[" && open !== "{") continue;
        var close = open === "[" ? "]" : "}";
        var depth = 0, inStr = null, escaped = false, end = -1;
        for (var j = i; j < html.length; j++) {
          var ch = html[j];
          if (inStr) {
            if (escaped) escaped = false;
            else if (ch === "\\\\") escaped = true;
            else if (ch === inStr) inStr = null;
            continue;
          }
          if (ch === '"' || ch === "'" || ch === "`") { inStr = ch; continue; }
          if (ch === open) depth++;
          else if (ch === close) { depth--; if (depth === 0) { end = j; break; } }
          else if (ch === "[" || ch === "{") depth++;
          else if (ch === "]" || ch === "}") depth--;
        }
        if (end === -1) continue;
        var lit = html.slice(i, end + 1);
        try { return JSON.parse(lit); } catch (e) {}
        // Tolerate JS-literal syntax: unquoted keys, single
        // quotes, trailing commas, undefined.
        try {
          var norm = lit
            .replace(/([{,]\\s*)([A-Za-z_$][A-Za-z0-9_$]*)\\s*:/g, '$1"$2":')
            .replace(/'((?:[^'\\\\]|\\\\.)*)'/g, function (_, body) {
              return '"' + body.replace(/"/g, '\\\\"') + '"';
            })
            .replace(/,\\s*([}\\]])/g, "$1")
            .replace(/:\\s*undefined\\b/g, ":null");
          return JSON.parse(norm);
        } catch (e) {}
      }
      return null;
    }
    """

    struct BoardRow {
        var name: String
        var url: String
        var group: String?
    }

    struct PostRow {
        var title: String
        var url: String
        var author: String?
        var date: String?
        var views: String?
        var likes: Int?
        var comments: Int?
        var notice: Bool
    }

    enum ScriptError: LocalizedError {
        case timedOut
        case threw(String)
        case missingFunction(String)
        case badResult(String)

        var errorDescription: String? {
            switch self {
            case .timedOut: return String(localized: "스크립트 실행 시간 초과")
            case .threw(let message): return String(localized: "스크립트 오류: \(message)")
            case .missingFunction(let name): return String(localized: "스크립트에 \(name) 함수가 없습니다")
            case .badResult(let message): return String(localized: "스크립트 결과 오류: \(message)")
            }
        }
    }

    // MARK: - Public calls

    /// `boards(html, url)` -> board rows in display order.
    func boards(script: String, html: String, url: String) throws -> [BoardRow] {
        let raw = try call(script: script, function: "boards", arguments: [html, url])
        let rows = try rowObjects(raw, function: "boards")
        var boards: [BoardRow] = []
        var totalCharacters = 0
        for row in rows.prefix(Self.maxBoards) {
            guard let name = text(row["name"]), !name.isEmpty,
                  let rowURL = text(row["url"]), !rowURL.isEmpty else { continue }
            let group = text(row["group"])
            totalCharacters += name.count + rowURL.count + (group?.count ?? 0)
            guard totalCharacters <= Self.maxOutputCharacters else { break }
            boards.append(BoardRow(name: name, url: rowURL, group: group))
        }
        return boards
    }

    /// `posts(html, url, page, board)` -> post rows. `board` is
    /// `{name, url}` of the board being listed (identity the URL
    /// alone may not carry, e.g. aggregate boards), or null.
    func posts(script: String, html: String, url: String, page: Int,
               boardName: String?, boardURL: String?) throws -> [PostRow] {
        var boardArgument: Any = NSNull()
        if boardName != nil || boardURL != nil {
            boardArgument = ["name": boardName ?? "", "url": boardURL ?? ""]
        }
        let raw = try call(script: script, function: "posts",
                           arguments: [html, url, page, boardArgument])
        let rows = try rowObjects(raw, function: "posts")
        var posts: [PostRow] = []
        var totalCharacters = 0
        for row in rows.prefix(Self.maxPosts) {
            guard let title = text(row["title"]), !title.isEmpty,
                  let rowURL = text(row["url"]), !rowURL.isEmpty else { continue }
            let author = text(row["author"])
            let date = text(row["date"])
            let views = text(row["views"])
            totalCharacters += title.count + rowURL.count
                + (author?.count ?? 0) + (date?.count ?? 0) + (views?.count ?? 0)
            guard totalCharacters <= Self.maxOutputCharacters else { break }
            posts.append(PostRow(
                title: title, url: rowURL,
                author: author, date: date, views: views,
                likes: integer(row["likes"]),
                comments: integer(row["comments"]),
                notice: boolean(row["notice"])))
        }
        return posts
    }

    /// Optional `fetchURL(url, page, board)` -> URL string for
    /// page N, or null for "no more pages". Outer nil = the
    /// script defines no fetchURL (caller uses its normal page
    /// URL); inner nil = fetchURL returned null (no more pages).
    func fetchURL(script: String, url: String, page: Int,
                  boardName: String?, boardURL: String?) throws -> String?? {
        var boardArgument: Any = NSNull()
        if boardName != nil || boardURL != nil {
            boardArgument = ["name": boardName ?? "", "url": boardURL ?? ""]
        }
        let raw = try call(script: script, function: "fetchURL",
                           arguments: [url, page, boardArgument],
                           optional: true)
        guard let raw else { return nil }
        if raw is NSNull { return .some(nil) }
        guard let value = text(raw), !value.isEmpty else { return .some(nil) }
        return .some(value)
    }

    // MARK: - Runner

    /// Load the script in a fresh context and call one function,
    /// abandoning the context if it overruns the budget. The
    /// result is converted to plain Foundation objects
    /// (NSArray/NSDictionary/NSString/NSNumber/NSNull) inside
    /// the worker, so no JSValue crosses threads.
    private func call(script: String, function: String,
                      arguments: [Any], optional: Bool = false) throws -> Any? {
        let semaphore = DispatchSemaphore(value: 0)
        var outcome: Result<Any?, ScriptError> = .failure(.timedOut)
        DispatchQueue.global(qos: .userInitiated).async {
            outcome = Self.evaluate(script: script, function: function,
                                    arguments: arguments, optional: optional)
            semaphore.signal()
        }
        guard semaphore.wait(timeout: .now() + Self.timeout) == .success else {
            throw ScriptError.timedOut
        }
        return try outcome.get()
    }

    private static func evaluate(script: String, function: String,
                                 arguments: [Any], optional: Bool) -> Result<Any?, ScriptError> {
        guard let context = JSContext(virtualMachine: JSVirtualMachine()) else {
            return .failure(.badResult(String(localized: "JSContext를 만들 수 없습니다")))
        }
        var thrown: String? = nil
        context.exceptionHandler = { _, exception in
            thrown = exception?.toString() ?? String(localized: "알 수 없는 오류")
        }
        // No host objects. JavaScriptCore's bare context already
        // exposes nothing beyond standard JS; shadow `console`
        // anyway so no bridge can appear by accident.
        context.setObject(JSValue(undefinedIn: context),
                          forKeyedSubscript: "console" as NSString)
        context.evaluateScript(helperPrelude)
        context.evaluateScript(script)
        if let thrown { return .failure(.threw(thrown)) }
        guard let fn = context.objectForKeyedSubscript(function),
              !fn.isUndefined, !fn.isNull else {
            return optional ? .success(nil) : .failure(.missingFunction(function))
        }
        guard let result = fn.call(withArguments: arguments) else {
            return .failure(.threw(thrown ?? String(localized: "호출 실패")))
        }
        if let thrown { return .failure(.threw(thrown)) }
        if result.isUndefined || result.isNull { return .success(NSNull()) }
        guard let object = result.toObject() else {
            return .failure(.badResult(String(localized: "결과를 변환할 수 없습니다")))
        }
        return .success(object)
    }

    // MARK: - Row validation helpers

    private func rowObjects(_ raw: Any?, function: String) throws -> [[String: Any]] {
        guard let raw, !(raw is NSNull) else { return [] }
        guard let array = raw as? [Any] else {
            throw ScriptError.badResult(String(localized: "\(function) 결과가 배열이 아닙니다"))
        }
        return array.compactMap { $0 as? [String: Any] }
    }

    /// String field, trimmed and length-capped. Numbers are
    /// accepted for count-like fields (views may come back as a
    /// number); anything else is treated as absent — a field the
    /// page does not show stays blank, never invented.
    private func text(_ value: Any?) -> String? {
        let string: String?
        switch value {
        case let s as String: string = s
        case let n as NSNumber: string = n.stringValue
        default: string = nil
        }
        guard let string else { return nil }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(Self.maxFieldLength))
    }

    private func integer(_ value: Any?) -> Int? {
        switch value {
        case let n as NSNumber: return n.intValue
        case let s as String:
            return Int(s.replacingOccurrences(of: ",", with: "")
                .trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    private func boolean(_ value: Any?) -> Bool {
        switch value {
        case let n as NSNumber: return n.boolValue
        case let s as String: return s == "true"
        default: return false
        }
    }
}
