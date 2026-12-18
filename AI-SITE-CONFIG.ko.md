# AI 사이트 설정 (SiteConfig)

[English](AI-SITE-CONFIG.md)

Commuse는 커뮤니티마다 추출 메타데이터(`SiteConfig`)를 가질 수 있습니다.
AI가 사이트 구조를 분석해 이 설정을 만들면, 코드 수정 없이 새 커뮤니티를
추가하거나 기존 커뮤니티의 게시판/글 목록 추출을 고칠 수 있습니다.

## 사용 흐름

1. 커뮤니티 편집 시트에서 **"AI로 분석 / 설정 가져오기"**를 엽니다.
2. 앱이 홈페이지와 샘플 게시판 하나를 불러와 **구조 요약**을 만듭니다:
   경로 패턴별 링크 수와 샘플, 제목 태그, 자주 나오는 class 이름.
   글 본문이나 개인정보는 포함하지 않습니다.
3. 아래 제공자 중 하나로 설정을 생성합니다.
4. **미리보기**: 실제 페이지에서 게시판 수/목록과 샘플 글을 확인합니다.
   게시판이 0개이거나 패턴이 잘못됐으면 적용할 수 없습니다.
5. 확인 후 **적용**합니다. 설정이 있으면 범용 파서가 먼저 동작하고,
   맞지 않으면 기존 내장 파서로 폴백합니다.

## 제공자

| 제공자 | 방식 | 비고 |
|---|---|---|
| Muse | 공유 시트로 구조 요약+스키마 전송 | v1: `사이트명.commuse.json` 파일 첨부 우선, 안 되면 `commuse://import` 링크 평문 한 줄. v2 스크립트 설정: 파일 첨부만(또는 붙여넣을 JSON), 링크 절대 불가 |
| 구독 앱 (ChatGPT, Claude, Gemini…) | 공유 시트, 또는 설치 감지 시 "요청 복사하고 앱 열기", 웹 링크 | 구독은 제3자 앱 API를 제공하지 않아 자동 분석은 안 됩니다. 답 파일을 Commuse로 공유하거나 링크를 탭해야 합니다(링크는 v1만, 스크립트 설정은 파일로) |
| Apple Intelligence | 온디바이스 FoundationModels, 구조화 생성 | v1 정규식 설정만 생성(긴 스크립트는 온디바이스에서 약함). iOS/macOS 26+ 및 기기 지원 필요, 가용성은 런타임 체크 |
| Anthropic / OpenAI API 키 | 사용자 본인 키로 직접 호출 | v1/v2 JSON을 같은 미리보기 게이트로 파싱. 키는 Keychain에만 저장, 모델 편집 가능 |

## 스키마

JSON 객체입니다. 생략한 필드는 기본값을 쓰고, 모르는 키는 무시합니다.
정규식은 href 또는 글 행 HTML에 매칭하며, 필드 패턴은 캡처 그룹 1이 값입니다.
페이지에 없는 필드는 비워 둡니다 — 지어내지 않습니다.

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

| 필드 | 설명 |
|---|---|
| `version` | 스키마 버전: 1 = 정규식만, 2 = `script` 포함(아래 참고) |
| `name` | 커뮤니티 표시 이름 |
| `baseURL` | 사이트 루트 URL (필수) |
| `menuURL` | 게시판 메뉴/인덱스 페이지. null이면 `baseURL` |
| `boardLinkPattern` | 게시판 링크로 볼 href 정규식 (필수) |
| `groupHeadingPattern` | 그룹 제목 정규식(그룹 1=제목). null이면 h2/h3/h4 |
| `postLinkPattern` | 글 링크로 볼 href 정규식 (필수) |
| `authorPattern` | 작성자 정규식(그룹 1=값) 또는 null |
| `datePattern` | 날짜 정규식 또는 null |
| `viewsPattern` | 조회수 정규식 또는 null |
| `likesPattern` | 추천수 정규식 또는 null |
| `commentCountPattern` | 댓글수 정규식 또는 null |
| `paginationParam` | 페이지 N 쿼리 파라미터 이름. 기본 `page` |
| `readerHideSelectors` | 리더 모드에서 추가로 숨길 CSS 셀렉터 |
| `generatedBy` | 설정을 생성한 AI의 이름/모델, 자기 신고 (선택; 미리보기/편집에 표시, AI 피드백에 포함) |

게시판 그룹은 메뉴 페이지에서 제목과 게시판 링크가 나오는 문서 순서를
따릅니다. 글 제목은 링크 텍스트에서, 메타데이터는 행 HTML에 필드 패턴을
적용해 가져오며, 나머지는 범용 분류기가 채웁니다.

## 한계 (v1)

- **정적 HTML만.** JS로 렌더링되는 SPA나 JSON API는 표현할 수 없습니다.
  다모앙처럼 SPA 라우터·내장 데이터·메모 API를 쓰는 사이트는 내장 파서가
  계속 담당합니다.
- **메뉴 페이지 하나.** 게시판은 단일 `menuURL`에서, 그룹은 제목 순서로만.
  페이지네이션되는 게시판 인덱스나 큐레이션 목록은 담을 수 없습니다.
- **글 = 앵커 + 행 정규식.** 게시판별 변형, 공지/집계 게시판 특례 없음.
- **페이지네이션은 쿼리 파라미터 하나** (`?page=N`). 경로 방식(`/page/2`),
  커서, API 페이지네이션 불가.
- **리더 모드는 숨김 셀렉터만.** 재스타일링이나 본문 추출 규칙 없음.
- **동작 규칙 없음.** 글 보기 링크 라우팅, 로그인/세션, 커스텀 헤더/UA,
  검색은 설정할 수 없습니다.
- 딥링크 페이로드는 디코딩 후 **32KB** 상한.

클래식한 서버 렌더링 게시판(뽐뿌, 오늘의유머, 대부분의 phpBB/XenForo류)은
v1으로 잘 커버하고, SPA/API 기반 사이트는 아래 v2 스크립트 설정을 씁니다.

## 스크립트 설정 (v2)

상태: **구현됨 (1–5단계)** — 엔진, 스키마/배관, 미리보기 UI, 인수
테스트인 다모앙 스크립트 설정
([examples/다모앙.commuse.json](examples/다모앙.commuse.json)), AI
프롬프트 v2 모드까지 완료. 남은 것은 6단계 공유 다듬기입니다. 이
섹션은 v1으로 표현할 수 없는 사이트 — 다모앙처럼 내장 `menus:[...]`
JS 리터럴, `postsData`, JSON 게시판 API를 쓰는 SPA/API 사이트 — 의
스펙입니다.

### 왜 스크립트 필드인가

v1 패턴은 href와 행 HTML에 매칭합니다. 게시판/글이 정적 HTML에 아예
없으면 깨집니다. 메뉴 데이터가 JS 리터럴로 내장되거나, 글이 JSON API
뒤에 있거나, 페이지네이션이 `?page=`가 아닌 API 페이지인 경우입니다.
fetch한 텍스트를 행으로 변환하는 작은 스크립트는 이 모두를 사이트별
Swift 코드 없이 커버하고, AI는 지금 v1 패턴을 생성하듯 스크립트도
생성할 수 있습니다.

### Lua가 아니라 JavaScript

| | JavaScript | Lua |
|---|---|---|
| 런타임 | JavaScriptCore가 iOS/macOS 내장 — 의존성 없음 | 인터프리터를 번들하고 유지해야 함 |
| AI 생성 | 모델이 JS를 안정적으로 작성, JSON 기본 내장 | 덜 흔함, JSON은 라이브러리 필요 |
| 샌드박스 | 호스트 객체를 노출하지 않은 `JSContext`는 구조적으로 변환 전용 | 샌드박스 가능하지만 임베딩 작업이 우리 몫 |
| 사이트 적합성 | 사이트가 이미 JS/JSON을 씀, 내장 리터럴을 바로 파싱 | 웹 데이터에 이점이 없음 |

결정: **JavaScriptCore 기반 JavaScript.** Lua는 검토 후 기각했습니다.
AI가 더 못 쓰는 언어를 얻으려고 인터프리터를 번들하는 것은, 이미
JS 형태인 데이터에 아무 이득이 없습니다.

### 스키마 v2 형태

v2는 선택적 필드 하나를 추가합니다. 나머지는 v1 그대로이며,
`script`가 없는 설정은 v1 설정입니다.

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

- `script`가 있으면 `version: 2`가 필수입니다. 구버전 빌드가 스크립트를
  조용히 무시하지 않고 설정을 깔끔히 거부하게 하기 위해서입니다.
- 정규식 필드가 함께 있어도 됩니다. 스크립트가 예외를 던지거나, 빈
  결과를 내거나, 타임아웃하면 v1 패턴으로, 그다음 내장 파서로
  폴백합니다 — 지금과 같은 단계적 저하입니다.
- 스크립트 크기 상한: 설정 JSON 안에서 64KB. 딥링크 32KB 상한을
  넘으므로 스크립트 설정은 `.commuse.json` 파일로 주고받습니다.
  상한을 재검토하지 않는 한 딥링크는 v1 크기 채널로 남습니다.

### 스크립트 API

fetch는 전부 **앱이** 합니다 — 쿠키/세션, UA, 인코딩(windows-949 등),
canonical URL 재작성, 리다이렉트. 스크립트는 앱이 이미 fetch한
텍스트를 변환만 합니다. 함수 세 개, 만드는 목록에 해당하는 것만
필수이고 나머지는 선택입니다.

```js
// 메뉴 페이지 텍스트 -> 게시판 목록. `html`은 fetch한 menuURL 본문
// (사이트가 주는 대로 HTML 또는 JSON). 표시 순서대로 반환하고,
// `group`은 선택입니다.
function boards(html, url) {
  return [{ name: "자유게시판", url: "https://…/free", group: "커뮤" }];
}

// 게시판 페이지 텍스트 -> 글 행. `page`는 1부터. `board`는
// 목록을 만드는 게시판의 {name, url}(집계 게시판처럼 URL만으로
// 정체성을 알 수 없는 경우용) 또는 null. 페이지에 없는 필드는
// 비워 둡니다 — 지어내지 않습니다(v1과 같은 규칙).
function posts(html, url, page, board) {
  return [{
    title: "…", url: "https://…/free/12345",
    author: "…", date: "…", views: "1.4k",
    likes: "12", comments: "3", notice: false
  }];
}

// 선택: 게시판 N페이지를 어디서 fetch할지. "게시판 URL +
// paginationParam"이 아닐 때 씁니다. null이면 "더 없음/해당 없음".
// 반환된 URL은 앱이 평소 세션/UA 처리로 fetch해 posts()에 넘깁니다.
function fetchURL(url, page, board) {
  return page === 1 ? url : "https://…/api/boards/free/posts?page=" + page;
}
```

호스트 헬퍼(계약 개정판 3): `extractLiteral(html, name)`은
내장 JS/JSON 리터럴(`name = [...]`, `name: {...}`)을 괄호 균형
스캔으로 추출해 파싱된 값을 반환하고, 없으면 `null`입니다.
중첩 리터럴을 정규식으로 자르지 말고 이 헬퍼를 쓰세요:

```js
const menus = extractLiteral(html, "menus") || [];
const postsData = extractLiteral(html, "postsData");
```

규칙:

- 반환값은 평범한 JSON 형태 데이터(배열/객체/문자열/숫자/불리언)입니다.
  앱이 모든 행을 검증합니다. `name`/`title`과 파싱 가능한 `url`이
  필수이고, 나머지는 선택적 텍스트입니다.
- 반환된 행의 상대 URL은 fetch한 페이지 URL 기준으로 풀고, v1 행과
  같은 네이티브 규칙으로 canonical화합니다.
- 비동기, 콜백 없음. 호스트 함수는 extractLiteral뿐입니다. 목록 하나에 fetch가 두 번 필요한
  사이트(예: 메뉴 JSON + 게시판 JSON)는 v2 범위 밖입니다.
  `fetchURL`이 URL 하나를 고르고, 스크립트는 응답 하나를 파싱합니다.
- 결정적이고 부작용이 없어야 합니다. 같은 입력에 같은 행. 앱이
  한 함수를 여러 번 부를 수 있습니다(미리보기, 그다음 적용).

### 다모앙 스케치

[PARSING.md](PARSING.md)의 구조를 기준으로 한 예시입니다. 실제
설정은 [examples/다모앙.commuse.json](examples/다모앙.commuse.json)에
있고 오프라인 픽스처 테스트를 거쳤습니다(라이브 행 단위 비교는 남음).

```js
function boards(html, url) {
  // 홈페이지에 menus:[...]가 내장돼 있습니다(키에 따옴표 없음,
  // JSON 아님). JS 리터럴이라 스크립트는 해당 구간을 그대로
  // 평가할 수 있습니다 — 정규식/Swift가 깔끔히 못 하는 부분입니다.
  // 소모임은 하위 게시판이 두 단계 아래로 중첩되므로 재귀 수집합니다.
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
  // HTML은 ?page=를 무시합니다. 2페이지부터는 JSON API에서 옵니다.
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
      date: p.wr_datetime  // ISO UTC, 앱이 포맷
    }));
  }
  // 1페이지: 내장 postsData / 앵커 세그먼트 파싱.
  ...
}
```

스케치가 고칠 수 없는 것: 집계 게시판(공감글/새글/모아보기)은 페이지
어디에도 작성자가 없고, 스크립트도 비워 둬야 합니다. "인접 텍스트로
필드를 채우지 않는다"는 규칙은 정규식과 똑같이 스크립트에도
적용됩니다.

### 샌드박스와 상한

- **호스트 객체 없음.** `JSContext`는 표준 JS 외에 아무것도 노출하지
  않습니다. 네트워크, 파일 시스템, Keychain, 앱 상태, 앱으로 돌아오는
  `console` 브리지 모두 없습니다. 입력은 문자열, 출력은 데이터입니다.
  닿을 수 있는 것이 없으니 유출할 수도 없습니다.
- **타임아웃.** 호출마다 하드 예산 500ms. JavaScriptCore에는 공개
  인터럽트 API가 없어, 백그라운드 큐에서 실행하고 초과 시
  컨텍스트를 버립니다(결과 폐기, 추출 폴백). 버려진
  `while (true) {}`는 스스로 끝날 때까지 스레드를 점유하지만
  목록을 멈추게 하지는 못합니다. 악성 스크립트를 반복 호출하면
  스레드가 쌓일 수 있어 예산을 작게 잡고 호출마다 새 컨텍스트를
  씁니다.
- **출력 상한.** 게시판 500 / 페이지당 글 200, 필드 500자, 필드
  텍스트 총량 약 256KB. 상한을 넘는 출력은 잘라내며, 통째로
  신뢰하지 않습니다.
- **결과 검증.** v1과 같은 행 검증에 더해 URL은 http(s)여야 합니다.
  타 호스트 행 URL은 **허용**합니다(CDN 호스팅 게시판 존재).
  가져오기 미리보기가 타 호스트 게시판/글 행 옆에 호스트를
  표시해 기만 링크가 적용 전에 보이게 합니다.
- **미리보기 게이트.** 스크립트 설정도 v1과 똑같은 가져오기 흐름을
  거칩니다 — 실제 게시판/글 행 라이브 미리보기, 글 보기로 탭 이동,
  명시적 적용. 게시판 0개거나 미리보기에서 예외를 던지는 스크립트는
  적용할 수 없고, 기존 설정은 건드리지 않습니다.

### 보안과 공유

공유되는 스크립트 설정은 **공유되는 실행 코드**이며, 설계는 그렇게
취급합니다.

- 샌드박스는 피해 범위를 *침해*가 아닌 *기만*으로 제한합니다. 악성
  스크립트는 데이터를 읽거나 외부로 연락할 수 없지만, 오해를 부르는
  행은 반환할 수 있습니다 — 가짜 제목, 닮은꼴 글로의 링크, 조용히
  다른 곳을 가리키는 게시판 목록. 완화책은 미리보기 게이트입니다.
  받는 사람이 실제 행을 보고 실제 글을 열어본 뒤 적용합니다. 실효성
  있는 완화책이지만 증명은 아닙니다.
- 가져오기 UI는 미리보기에 스크립트 포함 설정임을 표시("스크립트
  포함")해 적용이 의식적인 선택이 되게 하고, 적용 전에 스크립트
  텍스트를 볼 수 있어야 합니다.
- **App Store 가이드라인 2.5.2**는 다운로드한 실행 코드를 제한합니다.
  개인/TestFlight 배포에서는 문제가 없습니다. Commuse가 공개 배포로
  가면 정규식 티어가 공유에 안전한 형식으로 남고, 스크립트 설정은
  사용자가 직접 생성한 것으로 제한하거나 공개 빌드에서 빼야 할 수
  있습니다. 배포 결정이며, 실제로 닥칠 때까지 미룹니다.
- 공유 설정의 서명/출처 검증은 v2 범위 밖입니다. v1과 마찬가지로
  미리보기가 신뢰 메커니즘입니다.

### 호환과 마이그레이션

- v1 설정은 그대로 동작합니다. `version`이 없거나 1이면 정규식만
  씁니다.
- 구버전 빌드에서 v2 설정을 열면 오류로 거부하고 기존 설정을
  건드리지 않습니다 — 부분 적용은 없습니다.
- 스크립트 설정의 내보내기/공유는 파일 채널(`사이트명.commuse.json`)을
  씁니다. 위 딥링크 크기 참고.
- 내장 파서(다모앙 포함)는 스크립트가 들어와도 폴백 사다리의 마지막
  칸으로 남습니다. 다모앙 스크립트 설정은 검증되기 전까지 대체재가
  아니라 대안입니다.

### AI 프롬프트 변경점

완료 (5단계). 분석 프롬프트에 두 가지 출력 모드가 있습니다.

- 구조 요약은 그대로입니다. 프롬프트는 정적 HTML 사이트에는 v1
  정규식 설정을 우선하고, 요약에 SPA/JSON-API 신호(게시판/글 앵커가
  거의 없음, JS 렌더링 목록, API 형태 URL, `postsData`/`menus:[...]`
  같은 내장 JSON/JS 리터럴, API 페이지네이션)가 보이면 v2 스크립트
  설정을 요청합니다. 프롬프트에는 간결한 스크립트 API 계약
  (`boards`/`posts`/선택적 `fetchURL`, 변환 전용, 네트워크/호스트
  객체 없음, 출력 상한과 0.5초 예산, 집계 작성자 빈칸)과 다모앙
  패턴(menus 리터럴 게시판, `postsData` 작성자, JSON API
  페이지네이션)의 최소 형태 예시가 들어 있으며, "비워 두되 지어내지
  않는다"는 필드 규칙은 동일합니다 — 요약에서 확인되지 않은 API
  엔드포인트나 필드명을 지어내지 않는 것까지 포함합니다.
- 전달 방식: v1 답은 가능하면 `사이트명.commuse.json` 파일 첨부,
  안 되면 `commuse://import` 링크입니다. v2 스크립트 설정은 그 파일
  첨부로만(파일이 불가능하면 붙여넣을 JSON 원문으로) 받으며, 딥링크
  로는 절대 받지 않습니다 — 앱이 거부합니다. Anthropic/OpenAI 답은
  JSON으로 같은 미리보기 게이트를 거칩니다(v2 허용).
- Apple Intelligence(FoundationModels 구조화 생성)는 v1만
  생성합니다. 긴 스크립트 문자열은 온디바이스에서 약하므로
  프롬프트와 시트 안내에 명시했고, 스크립트 생성은 Muse/구독
  앱/API 키 제공자로 갑니다. 온디바이스 품질이 허용하면 재검토합니다.
- 미리보기-재시도 루프가 스크립트에서 더 중요해집니다. 미리보기
  실패 시 오류(예외/행 0개/타임아웃)를 AI에 되돌려 수정된 스크립트를
  받을 수 있어야 합니다. 지금의 잘못된 정규식 거부와 같은 방식입니다.
  (아직 미구현; 공유 다듬기는 6단계입니다.)

### 단계별 구현 계획

1. **엔진**: 샌드박스, 타임아웃 워치독, 출력 상한, 행 검증을 갖춘
   `JSContext` 러너. UI 없이 픽스처 HTML/JSON으로 단위 테스트 가능하게.
2. **스키마 + 배관**: `script` 필드, version 2 처리, 폴백 사다리
   (스크립트 → v1 패턴 → 내장), 파일 가져오기/내보내기.
3. **미리보기 UI**: 가져오기 미리보기에 스크립트 표시 + 소스 열람.
   미리보기는 v1처럼 스크립트를 라이브로 실행합니다.
4. **다모앙 검증**: 실제 다모앙 스크립트 설정을 라이브 게시판/글로
   미리보기 검증하고, 내장 파서와 행 단위로 비교합니다. 이 설계
   전체의 인수 테스트입니다.
5. **프롬프트** — 완료: 분석 프롬프트 v2 모드(정적 HTML은 v1 우선,
   SPA/JSON-API 신호면 v2 스크립트, 파일로만 전달) + 제공자 게이팅
   (Apple Intelligence는 v1만).
6. **공유 다듬기**: 내보내기 이름/표시, 문서 갱신(이 섹션이 구현 후
   공식 스펙이 됩니다).

### 결정 사항 (구 미결정)

- 타임아웃 메커니즘: 컨텍스트 폐기 워치독(호출당 500ms, 백그라운드
  큐 실행 후 초과 시 결과 버리고 폴백). 비공개 인터럽트 API 기각.
- 타 호스트 행 URL: 허용하되, 가져오기 미리보기에 호스트를 표시해
  기만 링크가 적용 전에 보이게 합니다.
- `posts()`/`fetchURL()`에 게시판 정체성(`{name, url}`) 인자 추가.
- 리더 모드: 숨김 셀렉터만, 스크립트 훅 보류(추출 전용).
- 로그인/세션 의존 목록은 네이티브 전용; 스크립트는 쿠키/인증
  헤더를 보지 못합니다.
- 구현 상태: 1단계 엔진, 2단계 스키마/배관(폴백 사다리, 파일
  가져오기/내보내기, 딥링크 스크립트 거부), 3단계 미리보기 UI
  ("스크립트 포함" 표시, 소스 열람, 타 호스트 표시), 4단계 다모앙
  스크립트 설정(examples/다모앙.commuse.json, 오프라인 픽스처
  테스트 완료, 라이브 행 단위 비교는 남은 인수 확인), 5단계
  프롬프트(v2 모드 + 제공자 게이팅)까지 완료. 6단계 공유 다듬기는
  남음.

## 가져오기 형식

모든 경로는 미리보기 후 확인을 거치며, 자동 적용되지 않습니다.
잘못된 링크/정규식/게시판 0개는 오류를 표시하고 기존 설정을 건드리지
않습니다. 적용 시 호스트로 기존 커뮤니티와 매칭하고, 없으면 새로 추가합니다.

### 파일

`사이트명.commuse.json` 파일(내용은 위 스키마 JSON)을 Commuse로 공유/열면
가져오기 미리보기가 열립니다. 분석 시트에서 파일 선택도 됩니다.
AI에게 분석을 요청할 때는 파일 첨부로 답해 달라고 요청합니다.

### 딥링크

```
commuse://import?config=<base64url>
```

`<base64url>`은 설정 JSON을 UTF-8로 인코딩한 뒤 base64url(`+`→`-`,
`/`→`_`, 패딩 `=` 제거)로 바꾼 것입니다. 예시
`{"name":"테스트","baseURL":"https://example.com/","boardLinkPattern":"/board/[a-z]+$","postLinkPattern":"/board/[a-z]+/\\d+$"}`:

```
commuse://import?config=eyJuYW1lIjogIlx1ZDE0Y1x1YzJhNFx1ZDJiOCIsICJiYXNlVVJMIjogImh0dHBzOi8vZXhhbXBsZS5jb20vIiwgImJvYXJkTGlua1BhdHRlcm4iOiAiL2JvYXJkL1thLXpdKyQiLCAicG9zdExpbmtQYXR0ZXJuIjogIi9ib2FyZC9bYS16XSsvXFxkKyQifQ
```

링크는 코드 블록이나 마크다운으로 감싸지 말고 평문 한 줄로 적어야
탭할 수 있습니다. 스크립트 설정에는 딥링크가 없습니다: 생성하면 아무것도
나오지 않고, 스크립트가 든 링크 페이로드는 거부됩니다 —
`.commuse.json` 파일(또는 붙여넣은 JSON)로 같은 미리보기 게이트를
거칩니다.

### 클립보드 / 붙여넣기

링크나 설정 JSON을 복사한 채 앱으로 돌아오면 가져오기 제안 배너가 뜹니다.
분석 시트에 JSON/링크를 붙여넣는 것은 최후 폴백입니다.

## 내보내기 / 공유

편집 시트와 분석 시트에서 현재 설정을 `사이트명.commuse.json` 파일로
공유할 수 있습니다(다른 사람/기기 공유용). 설정 링크(`commuse://import`)
공유도 편집 시트에 있습니다. 받는 쪽은 같은 미리보기→적용 흐름을 거칩니다.

## 보안

- API 키는 **Keychain에만** 저장합니다. 코드, 커밋, 채팅에 넣지 않습니다.
- 구조 요약에는 글 본문이나 개인정보가 없습니다(링크 패턴, 제목 태그,
  class 이름뿐).
- 가져온 설정은 **미리보기와 명시적 확인 없이 적용되지 않습니다.**
- `readerHideSelectors`는 일반 셀렉터 문자로 sanitize한 뒤 주입합니다.
- v1 설정은 정규식과 셀렉터뿐이라 코드를 실행하지 않습니다.
  (위 v2 스크립트 설계는 이를 의도적으로 바꿉니다 — 샌드박스와 공유
  규칙을 보세요.)

개발자 메모는 [PARSING.md](PARSING.md)를 보세요.
