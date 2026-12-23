# AI Site Configuration (SiteConfig)

[한국어](AI-SITE-CONFIG.ko.md)

Commuse can carry per-community extraction metadata (`SiteConfig`). An AI
analyzes a site's structure and generates this config, so a new community can
be added — or a broken board/post list fixed — without code changes.

## How it works

1. Open **"AI로 분석 / 설정 가져오기"** (Analyze with AI / Import config) in a
   community's edit sheet.
2. The app fetches the homepage and one sample board and builds a
   **structure summary**: link counts by path shape with samples, headings,
   frequent class names. No post bodies or personal data.
3. Generate a config with one of the providers below.
4. **Preview**: board count/list and sample posts from the live pages.
   A config that finds zero boards or has invalid patterns cannot apply.
5. Confirm to **apply**. The generic config parser runs first; if it stops
   matching, extraction falls back to the built-in parsers.

## When the AI cannot access the site

Many AIs cannot fetch the site at all: some have no browsing, some fetch
from datacenter IPs that community sites block (403/bot walls — 뽐뿌 does
this), and login-walled or JS-rendered pages defeat the rest. Commuse
therefore never asks the AI to fetch the site. The division of labor is:
**the app fetches, the AI transforms evidence, the app validates live.**

### 1. In-app fetch → structure summary

The app itself fetches the homepage/menu page and one sample board from
the user's device and network, through the same fetch path extraction
uses (per-site User-Agent and Referer handling, windows-949/EUC-KR
decoding, canonical URL rewrites). A page the user can open in Commuse
is a page the summary can describe, even when every external AI is
blocked from it.

What goes to the AI is a **structure summary**, not the page:

- Link counts grouped by path shape (numeric segments generalized to
  `{n}`, query keys only), with up to three short samples per shape.
- Heading texts (h1–h4) and frequent class names with counts.
- **Embedded-data hints**: large JS/JSON literals (`menus:[...]`,
  `postsData`, `__NEXT_DATA__`, `application/json` blocks) with size and
  name/url counts, plus 2–3 **sanitized sample objects** — field names,
  nesting, and value types, with post titles, authors, ids, and
  credential-like fields replaced by placeholders (`"<string>"`, `123`).
  Public navigation values (board title/url) stay, truncated. For
  `postsData`, a full field inventory (including comment-count
  candidates) and slug-like field values are listed too, because the
  capped sample can cut exactly the field the AI needs.
- **Pagination hints**: page-link patterns actually observed in anchors
  (`?page={n}`, `/board/{n}`, …) and whether an embedded `pagination`
  object exists.
- **API URL hints**: quoted `/api/...` shapes found in the raw HTML,
  numeric segments generalized, query values dropped so no token or id
  leaks.

Hints come first in the summary, before the long link list, and a ⚠️
warning appears when embedded board/post candidates outnumber
board-like links — the signal to prefer a v2 script config over v1
regexes. The prompt also carries the full v1/v2 contract inline, so an
AI that cannot browse still has everything; the hosted contract page
(revision 3) and the
[commuse-config-skill](https://github.com/kewlmuse/commuse-config-skill)
validator are optional extras for AIs that can browse, never a
requirement. The prompt forbids inventing endpoints, field names, or
values the summary does not evidence: a field the page does not show
stays blank.

### 2. Live preview as the validator

The returned config is not trusted. Before anything is saved, the app
fetches the menu page and the first board it finds, runs the config
(v1 patterns or the v2 script) over them, and shows the real board
list and real sample posts — tappable into the board's post list and
the post view, with the unapplied config. Zero boards, invalid
patterns, or a throwing script cannot apply, and an existing config is
left untouched. Boards found but zero sample posts is a warning state,
not a silent pass.

This is what makes a blocked AI workable: the AI only has to be right
about structure, and the app — which can reach the site — checks the
result against the live pages.

### 3. Feedback loop to the same AI

On preview failure or warning, the app builds a feedback text the user
can copy/share back into the same AI conversation (in-app providers can
regenerate directly; ChatGPT/Gemini web providers get it filled into
the same conversation, never auto-sent). It contains what the app
actually found — board/group/sample-post counts, the error, the menu
URL fetched and its HTML size, `generatedBy` — plus the contract
revision/URL, the full failing config (script included), the
embedded-data hints excerpt with sanitized samples, and the common
failure causes (regex-slicing a nested literal and swallowing the
exception, inventing a global like `window.postsData`; use the host
helper `extractLiteral(html, name)` instead). The AI fixes the config
from evidence, still without fetching the site, and the corrected file
goes through the same preview gate.

### Limits of this approach

- **Only what the fetched HTML shows.** The summary covers the menu
  page and one sample board. URL shapes assembled in external JS
  bundles are invisible: 다모앙's HTML contains no `/api/...` string
  (its board API URL is built in a linked script), so no API hint
  fires and external AIs still guess `?page=N` pagination wrongly.
  Fetching linked JS bundles in-app to surface URL templates is a
  possible extension, not implemented.
- **Preview proves page 1 of the first board.** Later pages, other
  boards, aggregate boards, and login-only lists can still be wrong
  after a clean preview; the fallback ladder (script → v1 patterns →
  built-in parsers) bounds the damage.
- **Interaction-gated content is out of reach.** Captchas, content
  rendered only after JS execution/scrolling, and boards behind a
  login the fetch does not carry produce thin summaries; the AI is
  told to leave unevidenced fields blank rather than guess.
- **The summary is structure, not zero content.** Short link/heading
  texts and public board names/URLs are included so the AI can tell
  boards from noise; post bodies, authors, and ids are not.

Alternatives considered and not used as the primary path: asking the
user to paste page HTML (clunky, and easy to leak session content),
and relying on an AI's own browsing (unreliable against datacenter-IP
blocks and login walls). Both remain manual fallbacks; the summary +
preview + feedback loop is the supported route.

### Same problem in Ask AI (post questions)

Ask AI (the sparkles button in the post view) had the identical flaw:
it sent only the question, post title, and URL, so a blocked or
non-browsing AI had nothing to answer from. It now applies the same
principle — the app already rendered the post, so it extracts the
visible text from the live web view (logged-in session and SPA
content included; reader-mode-hidden chrome is already excluded from
rendered text) and sends it with the question, telling the AI to
answer from the provided body because it may not be able to open the
URL. Visible images contribute alt text + URL, so image-only posts
are not empty. The body is capped at 12,000 characters (truncation is
marked), the sheet shows how many characters were extracted, and a
"글 본문 포함" (Include post body) toggle — on by default, remembered
— drops it back to title + URL only. If extraction yields no usable
text, the sheet says so and sends title + URL.

Many posts are a series of video captures with almost no text, so
Ask AI also extracts the visible body images (large, non-hidden
images only, up to 10): share-sheet providers (Muse, ChatGPT,
Claude apps) receive them as attachments with the question, and
on-device OCR text (Vision, Korean + English) rides along in the
prompt for web providers whose composer only takes text. A
"본문 이미지 포함" toggle controls this; the sheet shows thumbnails
and the attached count.

Limits: extraction is rendered text, not a semantic parse — ad text,
reaction counts, and (with reader mode off) site navigation can ride
along; comments are included only as far as they are loaded on the
page; images below the size floor or behind lazy-load placeholders
can be missed, and OCR is only as good as the capture.

## Providers

| Provider | How | Notes |
|---|---|---|
| Muse | Share sheet sends summary + schema | v1: `사이트명.commuse.json` file attachment if possible, else one plain `commuse://import` link line. v2 script config: file attachment only (or pasted JSON), never a link |
| Subscription apps (ChatGPT, Claude, Gemini…) | Share sheet, copy-and-open for a detected app, or web links | Subscriptions grant no third-party API, so this is not automatic: share the reply file back to Commuse or tap the reply link (v1 only; script configs arrive as a file) |
| Apple Intelligence | On-device FoundationModels, structured generation | v1 regex configs only (long scripts are weak on-device). Needs iOS/macOS 26+ and device support; availability checked at runtime |
| Anthropic / OpenAI API key | Direct call with your own key | v1 or v2 JSON, parsed into the same preview gate. Key stored only in the Keychain, model editable |

## Schema

A JSON object. Omitted fields take defaults; unknown keys are ignored.
Regexes match hrefs or post-row HTML; field patterns capture the value in
group 1. A field the page does not show stays blank — never invented.

```json
{
  "version": 1,
  "name": "사이트 이름",
  "baseURL": "https://example.com/",
  "menuURL": "https://example.com/boards",
  "boardLinkPattern": "/board/[a-z0-9_]+$",
  "groupHeadingPattern": null,
  "postLinkPattern": "/board/[a-z0-9_]+/\\d+$",
  "authorPattern": null,
  "datePattern": null,
  "viewsPattern": null,
  "likesPattern": null,
  "commentCountPattern": null,
  "paginationParam": "page",
  "readerHideSelectors": [".site-header", "#sidebar"]
}
```

| Field | Description |
|---|---|
| `version` | Schema version: 1 = regex only, 2 = `script` present (see below) |
| `name` | Community display name |
| `baseURL` | Site root URL (required) |
| `menuURL` | Board menu/index page; null = `baseURL` |
| `boardLinkPattern` | Regex an href must match to count as a board link (required) |
| `groupHeadingPattern` | Group-heading regex (group 1 = title); null = h2/h3/h4 headings |
| `postLinkPattern` | Regex an href must match to count as a post link (required) |
| `authorPattern` | Author regex (group 1 = value) or null |
| `datePattern` | Date regex or null |
| `viewsPattern` | View-count regex or null |
| `likesPattern` | Like-count regex or null |
| `commentCountPattern` | Comment-count regex or null |
| `paginationParam` | Query parameter for page N; default `page` |
| `readerHideSelectors` | Extra CSS selectors hidden in reader mode |
| `generatedBy` | Name/model of the AI that generated the config, self-reported (optional; shown in preview/edit, included in AI feedback) |

Board groups follow document order of headings and board links on the menu
page. Post titles come from the anchor text; metadata comes from the field
patterns applied to the row HTML, with the generic classifier filling the
rest.

## Limits (v1)

- **Static HTML only.** No JS-rendered SPA content or JSON APIs. Sites like
  다모앙 (SPA router, embedded data, memo API) stay hand-coded.
- **One menu page.** Boards from a single `menuURL`, grouped by heading
  order. No paginated board index or curated board list.
- **Posts = anchor + row regexes.** No per-board overrides or
  notice/aggregate special-casing.
- **Pagination is one query parameter** (`?page=N`). No path-style, cursor,
  or API pagination.
- **Reader mode is hide-selectors only.** No restyling or content rules.
- **No behavior rules.** Post-view link routing, login/session, custom
  headers/UA, and search are not configurable.
- Deep-link payloads are capped at **32 KB** decoded.

Classic server-rendered boards (뽐뿌, 오늘의유머, most phpBB/XenForo-style
sites) are covered well by v1; SPA/API-driven sites use the v2 script
config below.

## Script configs (v2)

Status: **implemented (stages 1–5)** — engine, schema/plumbing,
preview UI, a 다모앙 script config
([examples/다모앙.commuse.json](examples/다모앙.commuse.json)) as the
acceptance test, and the AI prompt v2 mode. Remaining: sharing polish
(stage 6). This section is the spec of record for sites v1 cannot
express — SPA/API-driven sites like 다모앙 (embedded `menus:[...]` JS
literal, `postsData`, JSON board API).

### Why a script field

V1 patterns match hrefs and row HTML. That breaks when boards/posts are not
in static HTML at all: menu data embedded as a JS literal, posts behind a
JSON API, pagination by API page instead of `?page=`. A small script that
transforms fetched text into rows covers all of these without hand-coding
each site in Swift, and an AI can generate the script the same way it
generates v1 patterns today.

### JavaScript, not Lua

| | JavaScript | Lua |
|---|---|---|
| Runtime | JavaScriptCore is built into iOS/macOS — no dependency | Interpreter must be bundled and maintained |
| AI generation | Models write JS reliably; JSON is native | Less common; JSON needs a library |
| Sandbox | `JSContext` with no host objects exposed is transform-only by construction | Sandboxable, but the embedding work is ours |
| Site fit | Sites already speak JS/JSON; embedded literals parse directly | No advantage for web data |

Decision: **JavaScript via JavaScriptCore.** Lua was considered and
rejected — bundling an interpreter to get a language AIs write worse, for
data that is already JS-shaped, buys nothing.

### Schema v2 shape

V2 adds one optional field. Everything else is v1 unchanged; a config
without `script` is a v1 config.

```json
{
  "version": 2,
  "name": "다모앙",
  "baseURL": "https://damoang.net/",
  "menuURL": "https://damoang.net/",
  "script": "function boards(html, url) { ... }\nfunction posts(html, url, page, board) { ... }\nfunction fetchURL(url, page, board) { ... }",
  "readerHideSelectors": []
}
```

- `version: 2` is required when `script` is present, so older builds
  reject the config cleanly instead of silently ignoring the script.
- Regex fields may still be present; if the script throws, returns
  nothing, or times out, extraction falls back to the v1 patterns, then to
  the built-in parsers — same degradation ladder as today.
- Script size cap: 64 KB in the config JSON. That exceeds the 32 KB
  deep-link cap, so script configs travel as `.commuse.json` files;
  deep links stay a v1-sized channel unless the cap is revisited.

### Script API

The app does **all** fetching — cookies/session, UA, encoding
(windows-949 etc.), canonical URL rewriting, redirects. The script only
transforms text the app already fetched. Three functions, all optional
except the one matching the list being built:

```js
// Menu page text -> board list. `html` is the fetched menuURL body
// (HTML or JSON, whatever the site serves). Return rows in display
// order; `group` is optional.
function boards(html, url) {
  return [{ name: "자유게시판", url: "https://…/free", group: "커뮤" }];
}

// Board page text -> post rows. `page` is 1-based. `board` is
// {name, url} of the board being listed (identity the URL alone
// may not carry, e.g. aggregate boards), or null. Fields the page
// does not show stay absent/blank — never invented (same rule as v1).
function posts(html, url, page, board) {
  return [{
    title: "…", url: "https://…/free/12345",
    author: "…", date: "…", views: "1.4k",
    likes: "12", comments: "3", notice: false
  }];
}

// Optional: where the app should fetch page N of a board, when that
// is not "board URL + paginationParam". Return null for "no more
// pages" / not applicable. The returned URL is fetched by the app
// with the usual session/UA handling, then handed to posts().
function fetchURL(url, page, board) {
  return page === 1 ? url : "https://…/api/boards/free/posts?page=" + page;
}
```

Host helper (contract revision 3): `extractLiteral(html, name)`
returns the parsed embedded JS/JSON literal (`name = [...]`,
`name: {...}`) using a balanced-bracket scan, or `null`. Use it
instead of regex-slicing nested literals:

```js
const menus = extractLiteral(html, "menus") || [];
const postsData = extractLiteral(html, "postsData");
```

Rules:

- Return values are plain JSON-shaped data (arrays/objects/strings/
  numbers/booleans). The app validates every row: `name`/`title` and a
  parseable `url` are required, everything else is optional text.
- Relative URLs in returned rows are resolved against the fetched page
  URL, then canonicalized by the same native rules as v1 rows.
- No async, no callbacks; the only host function is extractLiteral. If a site needs two
  fetches to build one list (e.g. menu JSON + board JSON), that is out
  of scope for v2 — `fetchURL` chooses the one URL, the script parses
  the one response.
- Deterministic and side-effect free: same input, same rows. The app
  may call a function more than once (preview, then apply).

### 다모앙 sketch

Illustrative, against the structure in [PARSING.md](PARSING.md) — not
tested code:

```js
function boards(html, url) {
  // Homepage embeds menus:[...] (unquoted keys, not JSON). It is a JS
  // literal, so a script can evaluate the slice natively — the thing
  // regex/Swift cannot do cleanly. 소모임 nests sub-boards two levels
  // down, so collection is recursive.
  const menus = extractLiteral(html, "menus") || [];
  const rows = [];
  const walk = (items, group) => items.forEach(it => {
    if (it.href) rows.push({ name: stripTags(it.title), url: it.href, group });
    if (it.children) walk(it.children, group);
  });
  menus.forEach(g => walk(g.children || [], stripTags(g.title)));
  return rows;
}

function fetchURL(url, page) {
  // HTML ignores ?page=; pages 2+ come from the JSON API.
  if (page === 1) return url;
  const board = new URL(url).pathname.split("/")[1];
  return "https://damoang.net/api/boards/" + board +
         "/posts?page=" + page + "&limit=30";
}

function posts(html, url, page) {
  if (page > 1) {  // API JSON: wr_id/wr_subject/wr_name/wr_hit/wr_datetime
    return JSON.parse(html).map(p => ({
      title: p.wr_subject,
      url: "/" + boardOf(url) + "/" + p.wr_id,
      author: p.wr_name, views: String(p.wr_hit),
      date: p.wr_datetime  // ISO UTC; app formats
    }));
  }
  // Page 1: parse the embedded postsData / anchor segments.
  ...
}
```

Note what the sketch cannot fix: aggregate boards (공감글/새글/모아보기)
carry no author anywhere in the page, and a script must leave it blank —
the "never fill a field from adjacent text" rule applies to scripts
exactly as to regexes.

### Sandbox and limits

- **No host objects.** The `JSContext` exposes nothing beyond standard
  JS: no network, no file system, no Keychain, no app state, no
  `console` bridge back into the app. Inputs are strings; outputs are
  data. A script cannot exfiltrate anything because it cannot reach
  anything.
- **Timeout.** Each call runs with a hard 500 ms budget.
  JavaScriptCore has no public interrupt API, so the call runs on a
  background queue and the context is abandoned on overrun — the
  result is discarded and extraction falls back. An abandoned
  `while (true) {}` keeps its thread until it returns on its own;
  it cannot hang a list, but repeated calls to a hostile script can
  accumulate spinning threads, hence the small budget and a fresh
  context per call.
- **Output caps.** 500 boards / 200 posts per page, 500 chars per
  field, ~256 KB total field text. Over-cap output is truncated,
  never trusted wholesale.
- **Result validation.** Same row validation as v1, plus: URLs must
  be http(s). Off-host row URLs are **allowed** (CDN-hosted boards
  exist); the import preview shows the host next to any off-host
  board/post row so deceptive links are visible before applying.
- **Preview gate.** Script configs go through the exact import flow v1
  does — live preview with real board/post rows, tappable into the post
  view, explicit apply. A script that produces zero boards or throws
  in preview cannot apply, and an existing config is left untouched.

### Security and sharing

A shared script config is **shared executable code**, and the design
treats it that way:

- The sandbox bounds the blast radius to *deception*, not compromise:
  a malicious script cannot read data or phone home, but it can return
  misleading rows — fake titles, links to look-alike posts, a board
  list that quietly points elsewhere. The preview gate is the
  mitigation: the recipient sees the actual rows and can open actual
  posts before applying. It is a real mitigation, not a proof.
- Import UI labels script configs ("스크립트 포함") in the preview,
  so applying one is a conscious choice, and the script source is
  viewable (disclosure) before applying.
- **App Store guideline 2.5.2** restricts apps downloading executable
  code. For personal/TestFlight distribution this is a non-issue. If
  Commuse ever goes public, the regex tier remains the shareable-safe
  format and script configs may need to be limited to configs the user
  generated themselves, or dropped from the public build. This is a
  distribution decision, deferred until it is real.
- Signing/provenance of shared configs is out of scope for v2; the
  preview is the trust mechanism, same as v1.

### Compatibility and migration

- V1 configs keep working unchanged; `version` absent or 1 means regex
  only.
- A v2 config in an older build: rejected with an error (version check),
  existing config untouched — never partially applied.
- Export/share of a script config uses the file channel
  (`사이트명.commuse.json`); see the deep-link size note above.
- Built-in hand-coded parsers (다모앙 included) stay as the fallback
  ladder's last rung even after scripts land. A script config for
  다모앙 would be an alternative, not a replacement, until it proves
  itself.

### AI prompt changes

Done (stage 5). The analysis prompt has two output modes:

- Structure summary stays as-is; the prompt prefers a v1 regex config
  for static HTML sites, and asks for a v2 script config instead when
  the summary shows SPA/JSON-API signals (few board/post anchors,
  JS-rendered lists, API-shaped URLs, embedded JSON/JS literals such
  as `postsData`/`menus:[...]`, API pagination). The prompt carries a
  compact script API contract (`boards`/`posts`/optional `fetchURL`,
  transform-only, no network/host objects, output caps and the 0.5 s
  budget, aggregate authors blank) and a minimal example shape in the
  다모앙 pattern (menus literal boards, `postsData` authors, JSON API
  pagination), with the same "blank, never invented" field rule —
  including never inventing API endpoints or field names the summary
  does not evidence.
- Delivery: a v1 answer comes back as a `사이트명.commuse.json` file
  attachment if possible, else a `commuse://import` link. A v2 script
  config comes back **only** as that file attachment (or raw JSON to
  paste when a file is impossible) — explicitly never as a deep link,
  which the app rejects. Anthropic/OpenAI answers are JSON parsed
  through the same preview gate (v2 accepted).
- Apple Intelligence (FoundationModels structured generation) stays
  v1-only: long script strings are weak on-device, so its prompt and
  the sheet guidance say so; script generation goes through
  Muse/subscription/API-key providers. Revisit if on-device quality
  allows.
- The preview-retry loop matters more for scripts: on preview failure,
  the error (threw / zero rows / timeout) is fed back to the AI for a
  corrected script, same as bad-regex rejection — see the feedback
  loop under "When the AI cannot access the site" above.

### Implementation plan (staged)

1. **Engine** — done: `SiteScriptEngine` (sandbox, 500 ms
   abandon-the-context watchdog, output caps, row validation).
2. **Schema + plumbing** — done: `script` field, version-2 handling,
   fallback ladder (script → v1 patterns → built-in), file
   import/export, deep-link rejection of scripts.
3. **Preview UI** — done: "스크립트 포함" label, viewable source,
   off-host row hosts shown; preview runs the script live.
4. **다모앙 proof** — script config written
   ([examples/다모앙.commuse.json](examples/다모앙.commuse.json)):
   menus-literal boards (recursive 소모임, 앙뮤직 routed in), page-1
   HTML posts with `postsData` authors (aggregate author blank),
   API pagination via `fetchURL`. Offline fixture-tested against
   the documented page shapes; live row-for-row comparison with the
   hand-coded parser is the remaining acceptance check.
5. **Prompt** — done: analysis prompt v2 mode (v1 preferred for
   static HTML, v2 script for SPA/JSON-API signals, file-not-link
   delivery) + provider gating (Apple Intelligence v1-only).
6. **Sharing polish** — not yet: export naming/labels.

### Decisions (formerly open questions)

- Timeout mechanism: abandon-the-context watchdog (above); private
  interrupt APIs rejected.
- Off-host row URLs: allowed, with the host shown in preview.
- `posts()`/`fetchURL()` get the board identity (`{name, url}`).
- Reader mode: hide-selectors only; no script hook (deferred —
  extraction only, different risk profile).
- Login/session-dependent lists stay native-only; scripts never
  see cookies or auth headers.

## Import formats

Every path is preview-then-confirm, never auto-apply. Malformed links, bad
regexes, and zero-board previews show an error and leave any existing config
untouched. Applying matches an existing community by host, or adds a new one.

### File

Sharing/opening a `사이트명.commuse.json` file (contents: the schema JSON
above) with Commuse opens the import preview. A file picker is also in the
analysis sheet. Analysis requests ask the AI to reply with this file
attachment when possible.

### Deep link

```
commuse://import?config=<base64url>
```

`<base64url>` is the config JSON encoded UTF-8, then base64url (`+`→`-`,
`/`→`_`, padding `=` stripped). Example for
`{"name":"테스트","baseURL":"https://example.com/","boardLinkPattern":"/board/[a-z]+$","postLinkPattern":"/board/[a-z]+/\\d+$"}`:

```
commuse://import?config=eyJuYW1lIjogIlx1ZDE0Y1x1YzJhNFx1ZDJiOCIsICJiYXNlVVJMIjogImh0dHBzOi8vZXhhbXBsZS5jb20vIiwgImJvYXJkTGlua1BhdHRlcm4iOiAiL2JvYXJkL1thLXpdKyQiLCAicG9zdExpbmtQYXR0ZXJuIjogIi9ib2FyZC9bYS16XSsvXFxkKyQifQ
```

The link must be one plain line, not wrapped in a code block or Markdown,
so it stays tappable. Script configs have no deep link: generating one
returns nothing, and a link payload containing a script is rejected —
they travel as `.commuse.json` files (or pasted JSON) through the same
preview gate.

### Clipboard / paste

Returning to the app with a link/config on the clipboard shows an import
suggestion banner. Pasting JSON/link text in the analysis sheet is the
last-resort fallback.

## Export / sharing

The edit sheet and analysis sheet can share the current config as a
`사이트명.commuse.json` file (for another person/device). The edit sheet
also shares the config as a `commuse://import` link. The recipient goes
through the same preview-then-apply flow.

## Security

- API keys live **only in the Keychain** — never in code, commits, or chat.
- The structure summary contains no post bodies or personal data — only
  link shapes, headings, and class names.
- Imported configs are **never applied without preview and explicit
  confirmation.**
- `readerHideSelectors` are sanitized to plain selector characters before
  injection.
- A v1 config is only regexes and selectors; it cannot execute code.
  (The v2 script design above changes this deliberately — see its
  sandbox and sharing rules.)

See [PARSING.md](PARSING.md) for developer notes.
