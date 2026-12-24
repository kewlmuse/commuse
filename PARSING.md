# Parsing notes — how each site differs

Commuse has no APIs to call: none of these communities offer one.
Everything is HTML scraping in `CommunityApp/Services/ForumService.swift`
(~1,900 lines). This document records what each site actually serves,
which parser handles it, and the traps that cost debugging time.
Verified live in the macOS app (and installed on iPhone) unless noted.

## The pipeline

1. **Fetch** — `fetchHTML` uses URLSession with a fixed **iPhone
   User-Agent on both platforms** (`iPhone; CPU iPhone OS 17_0 …
   Mobile/15E148 Safari/604.1`), `Accept-Language: ko-KR`. Several
   sites redirect that UA to a mobile variant with completely
   different markup (Clien → `m.clien.net`, FMKorea →
   `m.fmkorea.com`, Ruliweb → `m.ruliweb.com`, Inven →
   `m.inven.co.kr`). The parsers below describe the **mobile** HTML,
   because that is what the app receives. The web app fetches
   server-side with a desktop UA and gets desktop HTML — the same
   site can list correctly there and break here (Clien, 2026-12-12).
2. **Forums** — `extractForumGroups` tries, in order: Damoang's
   `menus:` blob, then the per-site menu parsers (Clien, Theqoo,
   Inven, Ruliweb, FMKorea, Arca), each host-gated and returned
   **as-is with no flat leftovers** when it yields ≥3 boards. If none
   applies, flat anchor extraction (`extractForumsResult`) runs; if
   that finds <3 boards, a curated fallback list is shown with a
   notice. Results are cached per community (`forums.cache.v2`);
   user edits (hidden/order/names/favorites) live in separate keys
   and are re-applied after every fetch, so a refresh cannot
   resurrect a hidden forum or lose a rename.
3. **Posts** — `extractPosts` first tries whole-page row parsers
   (Theqoo, FMKorea), then anchor-based extraction: `parseRichLinks`
   collects anchors with their inner HTML, segments, and following
   text; `isPostLike` filters to post URLs; `makeRichPost` classifies
   segments into title/author/date/views/likes/comments, with
   class-based row parsers (Clien mobile, Arca) tried before the
   generic classifier. A second, looser pass runs only if the first
   finds nothing.
4. **Pagination** — generic `?page=N`, except Clien (`po=N-1`) and
   Damoang (JSON API, below). Appended pages are deduped by URL, so a
   wrong page parameter degrades to "no more posts" instead of
   duplicates.

## Generic machinery and its traps

- **`normalizedURL`** strips fragments and all query items except
  `bo_table`, `mid`, `id`, `table`, **`come_idx`** (Inven board id —
  without it every Inven board collapses to one URL). It is the
  dedupe key everywhere, so a query parameter that identifies a
  board/post must be in the keep set, and one that doesn't must not
  be (FMKorea popular-row hrefs carry `document_srl=`; those are
  rewritten to the canonical `/{srl}` path instead).
- **`isPostLike`** tests the URL **path**, never the full URL: Clien
  post hrefs carry a query string (`/service/board/park/19306815?od=…`)
  and an end-anchored regex on the full URL filtered out every
  regular post (only query-less notices survived). Host exceptions:
  Ruliweb requires `/read/\d+$` (its board links also end in
  digits); Inven excludes the board-root shape `/board/webzine/\d+$`.
- **`hostMatches`** — board URLs sit on mobile hosts
  (`m.ruliweb.com`, `m.inven.co.kr`) after redirects. An equality
  check against the bare domain silently never fires there; that
  exact bug shipped once (filters present but dead). Menu parsers
  gate on the community URL (www), post parsers on the board URL
  (possibly m.) — use the subdomain-aware check for the latter.
- **`isBoardLink`** (flat extraction) accepts known board URL
  patterns (`/service/board/`, `mid=`, `/b/`, …) or a clean
  single-segment path not in `nonBoardSlugs`. It is a blunt
  instrument: on Arca, `/b/` matches post URLs too, so flat
  extraction listed ~150 posts as forums. Prefer a menu parser.
- **Segment classifier** (`makeRichPost`) splits anchor HTML on
  `</span>/</div>/</td>/</li>/<br>` and classifies the pieces
  (likes = first bare integer, `[n]` = comments, date shapes,
  board-label prefixes, promo `홍보` rows dropped, bare `N`
  new-post markers skipped). It works when the anchor contains the
  fields as separable segments (Damoang). It misreads rows where
  fields are class-hooked bare numbers (Clien mobile), whole-row
  anchors (Arca), empty overlay anchors (Theqoo), or title-only
  anchors with meta in siblings (FMKorea) — each of those has a
  dedicated parser.
- **Offline simulation must cover the full path** — filters,
  dedupe, normalization — not just row parsing. The Clien miss came
  from simulating the row parse while `isPostLike` discarded the
  rows upstream.

## Per site

### 다모앙 (damoang.net) — grouped, API pagination

- Modern rewrite, not classic Gnuboard: clean board paths (`/free`,
  `/qa`, `/new`, …), post URLs `/{board}/{digits}`, no `bo_table`.
  Board HTML is Cloudflare-challenged to datacenter IPs but loads
  in-app.
- **Forums**: the homepage embeds a `menus:[...]` JS literal
  (unquoted keys — **not JSON**, never `JSONDecoder`). Groups in
  site order (바로가기/커뮤/정보/소모임/안내/기타); 소모임 nests ~91
  sub-boards two levels down, so board collection is recursive.
  앙뮤직 (`/music`) is absent from the blob (footer only) and is
  deliberately routed into 소모임. ~116 boards. Menu titles contain
  `<kbd>` shortcut keys, stripped before use.
- **Posts**: anchor segments (likes, board label, title, bare `N`,
  author, date, compact views like `1.4k`, standalone `[n]`
  comments). Cross-board widget rows leak into board pages; they
  are filtered by board-label vocabulary in segments **and**
  following text, plus a URL-board check (`/{board}/{digits}` must
  match the open board; aggregate boards 새글/모아보기/공감글 exempt).
  `isViewsLike` must reject date-shaped strings (`12.10` was once
  rendered as views); page-1 rows missing views/date/author are
  enriched from the API by `wr_id`. Aggregate rows (공감글/새글/
  모아보기) carry no author at all — no author segment and no
  `postsData` (verified live on /empathy 2026-12-15; the site's own
  list shows likes/board/title/comments/views/time only) — and the
  aggregate slugs 404 on the boards API. Their author is left
  blank — not fetched from each post's own board (user direction
  2026-12-15). On board pages, the embedded `postsData`
  `author` now overwrites the segment-parsed author. The
  following-text author fallback is disabled for
  Damoang: rows are whole-row anchors, so following text is the
  next row — it showed the next title's first word as the author
  (큐리스's post under "김어준과", 2026-12-15). Title selection must
  never take a count/date segment (`[n]`, views like `1.5k`, pure
  numbers, date tokens): the board-label title scan stops at the
  first meta segment, and date detection for titles is anchored to
  the whole segment (`isDateSegment`) — a title containing a date
  word (`어제 "오늘이 제일 싸다"면서요.`) was skipped as "date-like"
  and the views segment `1.5k` became the title (공감글,
  2026-12-15). Short (<4 chars) or repeated titles are recovered by
  the longest-non-meta-segment fallback.
- **Pagination**: HTML ignores `?page=` (returns widget HTML).
  Pages 2+ use `GET https://damoang.net/api/boards/{board}/posts?page=N&limit=30`
  (host without www; no auth; fields `wr_id/wr_subject/wr_datetime`
  ISO UTC/`wr_name/wr_hit` only — no likes/comments/avatar, so API
  rows show author · KST date · views). The API counter starts at
  page 1 on first load-more to fill the gap left by the shorter
  HTML page. The API sends no CORS header, so browsers can't call
  it directly.

- **Official repo (checked 2026-12-25)**: 다모앙 release notices
  (e.g. v25.1.4-1) link PRs in `github.com/damoang/dmg-gnu`, and
  the old `damoang/theme` README referenced `damoang/docker` —
  that is the official org/repo line. All three now return 404
  to unauthenticated GitHub API/search (private or removed), so
  no upstream source is readable from here; do not treat
  similarly named third-party repos as official. The public
  `damoang-users` org is community plugins, not the site core:
  `g5-da_member_memo` (member memo — the feature behind the
  `/api/v1/members/batch/memo` lookup above) and
  `g5-da_reaction` (emoji reactions on posts/comments, used in
  the web post view). Ground 다모앙 changes in live HTML/API
  evidence and these plugin contracts, not in guessed upstream
  internals.

### 클리앙 (clien.net) — grouped, mobile redirect

- iPhone UA → 302 to `m.clien.net`. Desktop anchors contain the
  title only; **mobile rows put every field inside the anchor** as
  class-hooked elements with bare numbers.
- **Forums**: mobile nav menu — `menu-group` anchors are group
  headings (커뮤니티/모두의광장/정보와자료/강좌·사용기/사고팔고/소모임),
  `menu-list` anchors are boards, the `title` attribute is the clean
  name (visible text has an icon letter: "F 모두의공원"). 소모임
  items use a **single-quoted** class attribute. 커뮤니티전체 is
  class `none` with its header's href; 보험상담실 is
  `menu-insurance`; 임시소모임 is both a menu-list board and a
  trailing group header (deduped). 6 groups / 143 boards.
- **Posts**: class parse (`clienMobilePost`): `data-role="list-title-text"`
  title, `list_symph` likes, `list_reply` comments (duplicated in
  markup, first copy wins), `list_hit` views, `list_time` date,
  `nickname` author. Notice rows (`/annonce/`, no title hook) parse
  separately: title in `list_subject`, author from `nickimg` alt.
  Post hrefs carry query strings — see `isPostLike` above.
  Pagination `po=N-1`.

### 더쿠 (theqoo.net) — grouped, empty overlay anchors

- Rhymix. The mobile homepage **is** the category index: one
  `<blockquote>` per group, `<p class="header">` the name, plain
  anchors the boards. Groups repeat once per layout column
  (케이스타 ×6, 게임 ×2, …) and merge by name. A board belongs to
  the **last** group listing it — the leading 더쿠 메인 게시판
  highlight repeats the main boards, and last-wins dissolves it
  into the categories instead of gutting them (first-wins would
  empty 유머/이슈/정보). 신규카테 names carry a `𝘯𝘦𝘸` badge prefix
  (U+1D62F/1D626/1D638), stripped; `▷`/`-` hierarchy markers are
  the site's own and stay. 22 groups / 737 boards (케이스타 361).
  Desktop homepage has different markup and falls back to flat.
- **Posts**: each row is an **empty overlay anchor**
  (`<a class="list-link"></a>`) with fields in siblings — notices in
  `notice-el` (+ `reply_count`), regular rows in `list-element`
  (`title_span`, `date el`, `hit el` "조회 N", reply anchor with the
  comment count). `theqooPosts` reads fields from the markup
  between one list-link and the next so nothing bleeds across rows.
  No author/likes in the list. Pagination `?page=N`.

### 인벤 (inven.co.kr) — grouped, come_idx boards

- iPhone UA → `m.inven.co.kr`. Boards are
  `powerbbs.php?come_idx=N` (see `normalizedURL` keep set).
- **Forums**: side menu `menuSideCommunity` blocks — `<h3>` group
  name (게이머 존/공통 커뮤니티/인기 팟벤), list anchors boards.
  The 최근 방문한 게시판 history block has a different container id
  and is excluded by the `communityMenu_N` id in the pattern;
  `javascript:` links skipped; 오늘의 팟벤/팟벤 바로가기 share one
  URL and dedupe. 35 boards.
- **Posts**: generic extraction mostly works (post URLs
  `/board/webzine/{board}/{post}`); the board-root shape is
  excluded from `isPostLike` so the "오늘의 화제" head row drops.
  Titles keep their category prefix (이슈/계층/유머 …).

### 루리웹 (ruliweb.com) — sections + family, /read/ posts

- iPhone UA → `m.ruliweb.com`. **No grouped board index exists** on
  the homepage, desktop or mobile; sections are the top level and
  each section page carries its own post list.
- **Forums**: quick menu (`quickmenu2_a` + `quickmenu2_caption`,
  24 sections: BEST, 커뮤니티🐳, 게임게시판, PS5, …) as one 메뉴
  group, plus the side nav's 패밀리사이트 group (52 family boards,
  ~47 after dedupe against quick-menu family boards, first
  occurrence wins). Flat extraction doubled names ("커뮤니티🐳
  커뮤니티🐳" — heading + span) and mixed in junk.
- **Posts**: section pages mix board links (`/family/249`,
  `/community/board/300143`) with posts; only `/read/\d+$` counts
  as a post. Titles sometimes carry a trailing `[n]` comment count,
  handled by the generic classifier.

### 에펨코리아 (fmkorea.com) — flat menu, sibling meta

- iPhone UA → `m.fmkorea.com`. Blocks datacenter IPs (Cloudflare
  turnstile); markup verified from a Safari capture on the user's
  Mac with an iPhone UA. **No grouping**: a flat board strip
  (`fmkorea_navi` list, 29 boards incl. 포텐터짐 → `/`, kept as the
  main board). Flat extraction added 12 junk rows (footer/policy
  links, 최신/화제 duplicates, a post title as a board).
- **Posts**: title-only anchor; meta in a sibling `info` div of
  icon spans (`fa-clock-o` "1 분 전"/"12.12", `fa-bars` category,
  `fa-user` author, `fa-eye` 조회 views, `fa-star` 추천 likes).
  `fmkoreaPosts` parses `rt_area` row blocks; notices carry a
  `pop list notice` badge, popular rows a `pop list` 인기 badge and
  `index.php?…document_srl=` hrefs (rewritten to `/{srl}`).
  Comment counts are a `comment_count` "[n]" span in the anchor.
  Before this parser, every author rendered as "분".

### 아카라이브 (arca.live) — flat menu, whole-row anchors

- Blocks datacenter IPs (connection refused); markup verified from
  a Safari capture (logged-in English UI — structure only; in-app
  fetch is logged-out Korean). **No grouping**: one channel
  dropdown (`dropdown-item` → `/b/{slug}`, 47 channels) as a
  메인 채널 group. Only exact `/b/{slug}` hrefs count, excluding
  the support subdomain and account menu. Flat extraction was far
  worse: `/b/` post URLs match the board pattern, so ~150 posts
  were listed as forums (200 cap).
- **Posts**: the anchor wraps the whole row (`vrow-inner`,
  `col-id/col-title/col-author/col-time/col-view/col-rate`);
  `arcaPost` extracts by class. Notices have `<b>Notice</b>` /
  `<b>공지</b>` in col-id and the title in a `<b>`; regular titles
  are `span.title` (may contain an icon span — the capture is
  anchored on the following `span.info`); comments are
  `comment-count` "[n]"; likes (`col-rate`) may be negative or
  `&nbsp;`. Author is the `data-filter` nickname.

### 디시인사이드 (dcinside.com) — gallery index + curated groups

- Galleries are `gall.dcinside.com/board/lists/?id={galleryID}`
  (minor: `/mgallery/board/lists/?id=…`, mobile:
  `m.dcinside.com/board/{id}` and `/board/{id}/{no}`). The portal
  main carries no index; **the category index
  ("카테고리별 갤러리 리스트") is `gall.dcinside.com/`**, so the
  forum fetch goes there (`forumListFetchURL`). Categories are
  fine-grained (연예 550, 게임 179, 국내방송 843, 스포츠 46, …,
  counts in the headings) and paginate per category — one fetch
  carries the popular first page of each. `parseDCInsideMenuGroups`
  walks headings + gallery anchors in document order; sidebar
  headings (실시간 베스트 widget, 디시미디어) close the current
  group so their links don't leak in. Runtime parsing matters:
  gallery ids carry reset suffixes that change over time
  (국내야구 `baseball_new11` → `baseball_new13`), so hardcoded
  ids rot.
- When the index fetch is stubbed (datacenter fetches return a
  61-byte stub; in-app extraction failed the same way, leaving a
  single "갤러리" fallback row), a **curated grouped list**
  stands in (`curatedDCInsideGroups`, ids verified against live
  list URLs 2026-12-17): 집계 (실시간 베스트 `dcbest`), 스포츠,
  게임, 연예/방송, 취미/생활, 경제/기타 — 20 galleries. The same
  curated list is used when the fetch throws, instead of an
  error. 실시간 베스트 is the cross-gallery aggregate and is
  pinned first in both paths; 개념글 is only a per-gallery
  filter (`&exception_mode=recommend`), not a board; HIT
  갤러리 (`hit`) is discontinued (2023-10) and not listed.
- **Posts**: table rows 번호 | (말머리) | 제목 [댓글수] | 글쓴이 |
  작성일 | 조회 | 추천 (`dcInsidePosts`); some galleries insert
  a 말머리 column. Pinned 설문/AD rows are dropped, 공지 kept as
  a notice. Anonymous authors carry a partial IP
  (`ㅇㅇ (118.235)`), stripped to the nick. Post URLs are
  `/board/view/?id={gallery}&no={post}` — `no` is in
  `normalizedURL`'s keep set, or every post collapses to the
  board URL. Pagination `?page=N`. Markup verified from live
  list pages via search/fetch (2026-12-17); in-app fetch and
  iPhone-UA redirect behavior still need the Mac/phone check.

### Not working
- **뽐뿌 (ppomppu.co.kr)** — declares `charset=euc-kr` but serves
  windows-949 bytes; strict EUC-KR decode fails on syllables
  outside KS X 1001 and used to fall through to Latin-1 mojibake
  (AI summary/preview). `decodeHTML` now decodes Korean charsets
  as windows-949 first, then EUC-KR, then a lossy windows-949
  scan. iPhone UA redirects to m.ppomppu.co.kr, whose boards are
  `/new/bbs_list.php?id=` / posts `/new/bbs_view.php?id=&no=`
  (root `/bbs_list.php` and `/bbs_view.php` 404). The list is
  fetched from desktop zboard, so its relative `view.php` post
  links resolved against the mobile board URL to
  `www.ppomppu.co.kr/new/view.php` — post 404 on the phone.
  `ForumService.canonicalURLString` rewrites extracted/opened
  뽐뿌 board/post URLs to the mobile `/new/` forms.
- **오늘의유머 (todayhumor.co.kr)** — www with an iPhone UA
  302-redirects to plain `http://m.todayhumor.co.kr`, and ATS
  blocks the downgrade (`NSURLErrorDomain -1022`). No ATS
  exception needed: `https://m.todayhumor.co.kr/` serves the same
  pages directly (verified 200, `list.php?table=` board links), so
  the default URL is the mobile https host and `fetchHTML` /
  `forumListFetchURL` rewrite any stored www/http todayhumor URL
  to it. Mobile boards are `/list.php?table=`, posts
  `/view.php?table=&no=`; the desktop `/board/` prefix 404s on
  the mobile host and a stored www board URL made post links
  resolve to www (http downgrade) — post 404 on the phone.
  `canonicalURLString` rewrites extracted/opened 오늘의유머
  board/post URLs to the mobile https root forms.

## Adding or fixing a site

1. Fetch the homepage and one board page **the way the app does**
   (iPhone UA). If the site blocks datacenter IPs, capture via
   Safari on the user's Mac with an iPhone UA (Develop > User
   Agent), save Page Source, and note any logged-in/language
   artifacts in the capture.
2. Look for the site's own menu/index first; parse that as-is
   rather than flat-extracting the homepage. Host-gate the parser,
   return groups only when ≥3 boards parse, and let flat/fallback
   handle the rest.
3. Simulate the **full** extraction path offline against the real
   HTML — filters, dedupe, normalization included — then live-test
   in the macOS app (same UA, same mobile HTML) before installing
   on the phone. Hold the phone install if the live test fails.
4. Check the post list, not just the forum list: grouped forums
   with empty/garbage post lists are a hollow fix. Watch for
   empty overlay anchors, whole-row anchors, sibling meta, and
   class-hooked bare numbers.
5. Mind the mobile host (`m.…`) in every host check, and the query
   parameters that identify boards/posts in `normalizedURL`.

## AI site metadata (SiteConfig)

User-facing documentation: [AI-SITE-CONFIG.md](AI-SITE-CONFIG.md) (English) /
[AI-SITE-CONFIG.ko.md](AI-SITE-CONFIG.ko.md) (한국어).

A community can carry AI-generated extraction metadata
(`SiteConfig` in `Models/Community.swift`, stored on the
community, edited/imported in-app). When present, the generic
config parser (`configForumGroups` / `configPosts` in
`ForumService.swift`) runs first; if it stops matching,
extraction falls back to the built-in parsers. A config is only
saved after an in-app preview (board count/list + sample posts
from live pages) and explicit user confirmation.

Schema (JSON; omitted fields take defaults, unknown keys are
ignored; regexes match hrefs / post-row HTML, field patterns
capture the value in group 1; a field the page does not show
stays blank):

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

- `menuURL`: page carrying the board menu/index (default
  `baseURL`). Group headings default to h2/h3/h4; anchors whose
  href matches `boardLinkPattern` join the current group.
- `postLinkPattern`: anchors matching it are posts; title from
  the anchor, meta from the field patterns applied to the row
  HTML around the link, generic classifier filling the rest.
- `paginationParam`: query parameter for page N.
- `readerHideSelectors`: extra CSS selectors hidden in reader
  mode (sanitized to plain selector characters in `WebView`).

### Generating a config

In the community edit sheet, "AI로 분석" fetches the homepage
(+ one sample board) and builds a structure summary — link
counts by path shape with samples, headings, frequent class
names; no post bodies. Providers:

- **Muse** (share sheet): the shared request contains the
  summary + both schemas (prompt v2 mode, stage 5) and asks for
  a v1 answer as a `사이트명.commuse.json` file attachment when
  possible, else a deep link (below) as one plain line; a v2
  script config only as that file (or pasted JSON), never a
  link. Sharing/opening the file with Commuse, or tapping the
  link, opens the import preview.
- **Subscription apps** (ChatGPT Plus / Claude Pro / Gemini
  Advanced …): subscriptions give third-party apps no API, so
  the same request goes to the user's own app — share sheet,
  or copy-and-open when the app is detected installed
  (`chatgpt://`, `claude://`, `googlegemini://` via
  `LSApplicationQueriesSchemes`; detection/open only, the
  request is pasted by the user — no documented prefill is
  relied on). Web links (chatgpt.com, claude.ai,
  gemini.google.com) just open the browser; no logged-in
  web-view automation. Not automatic: the user sends the
  request and shares/opens the returned `사이트명.commuse.json`
  file with Commuse, or taps (or copies) the `commuse://import`
  link in the reply (v1 only — script configs arrive as a
  file); copying it and returning triggers the clipboard
  import banner.
- **Apple Intelligence**: FoundationModels on-device
  (iOS/macOS 26+, `@Generable` structured generation,
  availability checked at runtime). V1 regex configs only; the
  compact prompt says so and the schema has no script field.
- **Anthropic / OpenAI**: user's own API key, stored in the
  Keychain (`AIKeychain`), model editable in the sheet. Keys
  never go in code, commits, or chat. The reply JSON (v1 or v2)
  is parsed by `SiteConfig.fromJSON` into the same preview
  gate; plain-JSON paste accepts script configs, only the
  deep-link payload rejects them.

### Deep-link import format

```
commuse://import?config=<base64url>
```

`<base64url>` is the config JSON encoded UTF-8, then base64url
(`+`→`-`, `/`→`_`, padding `=` stripped). Example payload for
`{"name":"테스트","baseURL":"https://example.com/","boardLinkPattern":"/board/[a-z]+$","postLinkPattern":"/board/[a-z]+/\\d+$"}`:

```
commuse://import?config=eyJuYW1lIjogIlx1ZDE0Y1x1YzJhNFx1ZDJiOCIsICJiYXNlVVJMIjogImh0dHBzOi8vZXhhbXBsZS5jb20vIiwgImJvYXJkTGlua1BhdHRlcm4iOiAiL2JvYXJkL1thLXpdKyQiLCAicG9zdExpbmtQYXR0ZXJuIjogIi9ib2FyZC9bYS16XSsvXFxkKyQifQ
```

The URL scheme and the `.json` document type are declared in
`CommunityApp/Info.plist` (merged into the generated plist via
`INFOPLIST_FILE`). Import paths, all preview-then-confirm,
never auto-apply: tapping the deep link; opening a `.json`
config file with Commuse; a clipboard suggestion banner when
returning to the app with a link/config on the clipboard;
pasting JSON/link text or picking a file in the analysis sheet
(last-resort fallback). Export is the reverse: the edit sheet
and analysis sheet share the current config as a
`사이트명.commuse.json` file (`SiteConfigFile`, Transferable),
so a config can move to another person/device as a file. Payloads are capped at 32 KB decoded;
malformed links, bad regexes, and zero-board previews show an
error and leave any existing config untouched. Applying matches
an existing community by host or adds a new one from the config.
