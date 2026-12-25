# 목록 커스터마이징과 테마

커뮤즈는 목록의 모습 — 행에 무엇을 보여줄지, 목록·행 스타일, 행 안
텍스트 위젯 — 을 바꿀 수 있습니다. 그 자리에서 편집하는 전역 설정으로
바꿀 수도 있고, 전환·저장·내보내기·가져오기·공유가 되는 테마로 바꿀
수도 있습니다. 이 문서는 둘 다 다룹니다. 앞부분은 사용자용, 뒷부분은
코드나 테마 파일을 다루는 개발자용입니다.

English: [CUSTOMIZATION.md](CUSTOMIZATION.md) · AI 테마 생성 계약
(테마 v6): [AI-THEME.ko.md](AI-THEME.ko.md)

## 사용자용

### 커스터마이징 하프 시트

모든 목록 화면에는 실제 목록 위에 슬라이드업되는 커스터마이징 하프
시트가 있어, 바꾼 내용이 뒤의 실제 행에 바로 보입니다. 시트는 절반
높이로 고정되고, 안에서 드래그하면 시트 자체 설정이 스크롤됩니다.

- **커뮤니티 목록**: ••• 메뉴 → **목록 커스터마이징**, 또는 설정 →
  커뮤니티 목록 → **미리보기로 조정**.
- **게시판 목록 / 글 목록**: 툴바의 슬라이더 버튼.
- **즐겨찾기 / 기록**: 툴바의 슬라이더 버튼, 또는 설정 →
  **미리보기로 조정**.
- **글 보기**: 더 보기(•••) → **글 보기 커스터마이징** — Reader 모드,
  리더 글꼴, 글자 크기(최소), 줄간격, 사용자 지정 CSS. (글 본문은 웹
  콘텐츠라 텍스트 위젯이 없고, 리더 설정이 그 역할을 합니다.)

목록 시트는 상단 세그먼트 컨트롤로 바꾸는 세 탭으로 되어 있습니다.

#### 👁 표시 (눈 아이콘)

그 화면의 표시/숨김 토글입니다.

| 화면 | 토글 |
| --- | --- |
| 커뮤니티 목록 | 편집 버튼, 추가 버튼 (+), 검색, 즐겨찾기 아닌 목록, 설명 |
| 게시판 목록 | 아이콘(표시/숨김과 아이콘 종류 — 목록 모양/폴더/말풍선/해시/점, 설정 → 게시판 목록에서도; 게시판별 아이콘은 행 길게 누르기 → 아이콘 선택 또는 게시판 편집에서, 기본/숨김 포함), 즐겨찾기 별, 목록 꺾쇠 |
| 글 목록 | 공지 숨기기, 아바타, 작성자, 날짜, 조회수, 공감수, 댓글수, 목록 꺾쇠 |
| 즐겨찾기 | 즐겨찾기 별, 커뮤니티 아이콘, 검색, 목록 꺾쇠 |
| 기록 | 아이콘, 커뮤니티 · 게시판 · 날짜, 검색, 목록 꺾쇠 |

#### 🎨 스타일 (팔레트 아이콘)

모든 목록에 적용되는 전역 목록 스타일 설정입니다. 목록 스타일(자동 /
일반 / 그룹 / 인셋 그룹), 행 스타일(일반 / 카드), 구분선과 그 색상,
행 배경 색상, 섹션 제목 스타일, 행 여백, 위젯 간격, 행 정렬.
**기본**은 "여기서 지정하지 않음"이라 앱 기본값이 적용됩니다.
**목록 스타일 기본값으로**를 누르면 탭 전체가 초기화됩니다.

#### Aa 텍스트 (텍스트 아이콘)

그 화면의 텍스트 위젯을 그룹으로 보여줍니다(예: 글 목록 = 행[글 제목]
+ 메타[메타 일반/작성자/날짜/숫자]). 위젯마다:

- **순서 변경**: ↑/↓ 버튼이나 드래그로 그룹 안에서 순서를 바꿉니다.
  시트 뒤 행 순서가 실시간으로 바뀝니다(커뮤니티 이름↔설명, 글 메타
  항목, 기록 제목↔메타).
- **숨김/표시**: 눈 버튼으로 숨깁니다. 숨긴 위젯은 구분자와 함께
  사라집니다.
- **커스터마이징**: 행을 펼치면 글꼴 디자인, 크기 오프셋(−4…+8pt),
  굵기, 색상(텍스트/보조/흐리게/강조/사용자 지정)을 조정할 수
  있습니다.

텍스트 설정은 전역입니다. 글 목록에서 꾸민 작성자는 작성자가 나오는
모든 화면에서 같은 모습입니다.

### 테마

설정 → **테마**. 기본 제공 샘플 6개(기본, 한지, 다크 잉크, 파스텔,
고대비, 숲)가 있고, 직접 만들기·복제·편집·삭제할 수 있습니다. 테마에
담을 수 있는 것:

- 색상(강조/배경/텍스트), 글꼴 디자인, 밀도, 모서리 둥글기, 화면
  모드(시스템/라이트/다크).
- 커스텀 폰트: 전체 테마, 텍스트 요소별, 화면/컴포넌트별, 리더
  모드에 시스템/가져온 폰트 이름 지정(`fontName`/`readerFontName`).
  설정 → 테마 → 커스텀 폰트에서 TTF/OTF/TTC 파일을 가져오면 기기에
  보관되고 글꼴 디자인을 고르는 곳마다 선택할 수 있습니다. 테마
  파일 내보내기는 참조하는 가져온 폰트를 포함하고(최대 4개, 개당
  2MB), 링크 공유는 이름만 남기며, 없는 폰트는 글꼴 디자인으로
  대체되고 가져오기 요약에 경고가 표시됩니다. 공유 권한이 있는
  폰트만 내보내세요. 리더 모드에서는 가져온 폰트나 테마에 내장된
  폰트의 바이트를 FontFace API로 페이지에 직접 전달해 적용합니다
  (웹뷰는 별도 프로세스라 앱에 등록된 폰트를 이름만으로 볼 수
  없습니다). 시스템 폰트는 패밀리 이름으로 참조합니다. 굵게/기울임은
  내장된 한 가지 얼굴에서 합성되고, TTC는 첫 얼굴이 렌더링됩니다.
  리더 커스텀 폰트는 글 보기 커스터마이징 시트에서도 고를 수
  있습니다.
- 게시판/글 목록 표시(아이콘, 별, 목록 꺾쇠, 아바타, 메타 항목, 공지
  숨기기)와 리더 타이포그래피(글꼴, 크기, 줄간격, 사용자 지정 CSS).
- 심화 목록/행 커스터마이징: 목록·행 스타일, 구분선, 여백, 간격, 정렬,
  섹션 제목, 제목/메타 크기와 줄 수, 글 행 레이아웃(기본/한 줄/메타
  위/메타 오른쪽), 메타 순서·구분자·아이콘 스타일, 아바타
  위치·크기·모양, 공지 배지 위치·모양·색상, 별·아이콘 위치, 커뮤니티
  행 레이아웃.
- 텍스트 위젯별 스타일과 텍스트 위젯 순서 — 하프 시트 텍스트 탭과 같은
  위젯에 더해 (v6) 내비게이션/탭/툴바/버튼/설정/빈 화면/검색/시트/
  링크/배지/푸터/캡션 텍스트와 요소별 자간, 줄간격, 이탤릭,
  밑줄/취소선, 대소문자, 불투명도, 최소 축소율, 줄 수 제한.
- (v6) 다른 필드가 참조할 수 있는 이름 있는 색상 팔레트(`"$ink"`),
  타입 있는 커스텀 값, 최상위 크롬 색상/스타일(바, 시트, 버튼,
  링크, 의미 색상, 그림자/테두리, 심볼·컨트롤 스타일), 화면별·
  컴포넌트별 스타일, 고정 화이트리스트의 선언형 modifier — 데이터만,
  코드 없음. 전체 스키마는 [AI-THEME.ko.md](AI-THEME.ko.md) 참고.

테마 편집에서 **기본**은 테마가 그 항목을 지정하지 않는다는 뜻이라,
전역 하프 시트 설정이 적용됩니다. 테마가 항목을 지정하면 하프 시트에서
그 항목이 **테마 지정** 배지와 함께 비활성화됩니다 — 테마 편집에서
조정하세요. 필드 단위라서, 테마가 위젯 크기만 고정해도 디자인·굵기·
색상은 시트에서 바꿀 수 있습니다.

AI에게 테마 설계를 맡길 수도 있습니다. 설정 → 테마 → **AI로 테마
만들기**는 짧은 요청과 테마 v6 계약을 Muse, 구독 앱, Apple
Intelligence, 내 API 키 중 하나로 보내고, 돌아온
`.commuse-theme.json` 파일/링크는 같은 가져오기 미리보기로 열립니다.
검증에서 버려지거나 클램프된 항목이 있으면 같은 AI에게 보낼 피드백을
복사할 수 있습니다. 계약·프롬프트·스키마·제한:
[AI-THEME.ko.md](AI-THEME.ko.md), 완성 예제:
`examples/AI-테마-예제.commuse-theme.json`.

그 밖의 테마 동작:

- **현재 커스터마이징을 테마로 저장**: 선택된 테마와 전역 하프 시트
  값을 새 테마로 스냅샷해 바로 적용합니다. 이후 전역 설정을 바꿔도
  저장된 테마는 그대로 재현됩니다.
- **사이트별 테마**: 커뮤니티 하나에만 전용 테마를 지정해 그 게시판
  목록·글 목록·글 보기에 적용합니다. 전체 테마는 그대로 유지되고,
  같은 사이트의 www/m 호스트는 오버라이드를 공유합니다.
- **내보내기/공유**: 테마 행을 길게 눌러 `.commuse-theme.json` 파일로
  내보내거나 `commuse://theme` 링크를 공유합니다.
- **가져오기**: 설정 → 테마에서 파일로 가져오거나, 공유받은 링크/파일을
  엽니다. 가져오기는 별도 미리보기 계층 없이 현재 앱(탭·이동 상태
  그대로)에 가져온 테마를 입히는 테마 미리보기 모드로 전환되고,
  떠 있는 미리보기 종료 버튼을 누르면 요약(포함된 사용자 지정 CSS
  포함)과
  가져오기 동작이 나옵니다. 거기서 확인하기 전에는 저장되지
  않습니다. 구버전 테마 파일도 지정되지 않은 항목은 기본으로
  가져와집니다.
- **사이트 팩**: 사이트 설정 패키지입니다. 설정 → 팩 · 번들 →
  사이트 팩 내보내기에서 설정을 골라 `.commuse-sitepack.json`
  파일이나 `commuse://sitepack` 링크로 공유합니다(스크립트
  설정 포함 시 파일만).
- **스킨 팩**: 스킨(테마) 패키지입니다. 설정 → 팩 · 번들 →
  스킨 팩 내보내기(설정 → 테마에도 있음)에서 테마를 골라
  `.commuse-skinpack.json` 파일이나 `commuse://skinpack`
  링크로 공유합니다.
- **프리셋**: 사이트 집합에 마스터 스킨과 사이트별 스킨을 묶은
  것입니다. 설정 → 프리셋에서 저장된 프리셋을 적용/미리보기/
  편집/삭제하고, 현재 커뮤니티 목록+마스터 테마+사이트별
  테마를 새 프리셋으로 저장할 수 있습니다. 적용하면 마스터·
  사이트별 스킨이 바뀌고, 없는 사이트는 건너뛰어 안내합니다.
  미리보기는 실제 앱에서 커뮤니티 목록을 프리셋 사이트만으로
  (프리셋 순서대로) 필터해 스킨과 함께 보여주며, 떠 있는
  미리보기 종료 버튼으로 저장 없이 끝납니다.
- **번들**: 사이트 팩 + 스킨 팩 + 프리셋의 임의 조합입니다.
  설정 → 팩 · 번들 → 번들 에디터에서 이름, 사이트 팩 포함 여부와
  설정 개별 선택, 스킨 팩 포함 여부와 테마 개별 선택(프리셋이
  참조하는 스킨은 자동 포함), 저장된 프리셋 선택 또는 새 프리셋
  작성(이름, 사이트 다중 선택, 마스터 스킨 피커, 사이트별 스킨
  피커)으로 구성해 `.commuse-bundle.json` 파일이나
  `commuse://bundle` 링크로 공유합니다(스크립트 설정 포함 시
  파일만, 링크 불가 사유 표시). 고른 사이트 팩/스킨 팩만 따로
  공유할 수도 있습니다.
- **팩·번들 가져오기**: 공유받은 링크/파일 열기, Commuse로
  공유, 글 속 링크 탭, 복사 후 클립보드 배너, 또는 설정 →
  팩 · 번들 → 팩·번들 파일에서 가져오기. 가져오기는 실제 앱을
  미리보기 모드로 전환합니다. 프리셋이 있으면 첫 프리셋의
  스킨이 적용되고 커뮤니티 목록이 그 사이트만으로 필터되며
  (여러 개면 떠 있는 메뉴에서 전환), 스킨만 있으면 첫 스킨이
  적용됩니다. 미리보기 종료 후 요약에서 사이트 설정/스킨/
  프리셋을 항목별로 켜고 끄고, 지금 적용할 프리셋을 고르고,
  미리보기로 다시 들어갈 수 있습니다. 사이트 설정은 실제
  사이트 미리보기에서 게시판을 찾은 것만 적용되고, 저장/적용
  프리셋이 참조하는 스킨은 id를 재매핑해 함께 저장됩니다.
  번들 v1 파일/링크도 그대로 가져와집니다(아래 참고).

## 개발자용

구현은 `CommunityApp/Views/Theme.swift`(모델, 해결, 편집기,
가져오기/내보내기)와 화면별 작은 시트 구조체
(`CommunityListCustomizationSheet`, `ForumListCustomizationSheet`,
`PostListCustomizationSheet`, `FavoritesCustomizationSheet`,
`HistoryCustomizationSheet`, `PostViewCustomizationSheet`)에 있습니다.

### 레이어 모델

모든 커스터마이징 필드는 **필드 단위**로 레이어를 따라 해결됩니다.
위쪽이 우선합니다.

1. **테마** — 유효 테마(사이트별 오버라이드가 있으면 그것, 없으면
   선택된 테마). 테마가 지정한 필드가 이기고, 하프 시트에서 그 필드는
   비활성화됩니다.
2. **전역** — 하프 시트에서 편집한 값. UserDefaults에 JSON으로 저장:
   - `listStyle.globalJSON` — `GlobalListStyleSettings`
   - `textStyles.globalJSON` — 요소별 `[String: ThemeTextStyle]`
   - `textStyles.orderJSON` — 전역 텍스트 위젯 순서
   - 표시 탭 토글은 일반 `@AppStorage` Bool.
3. **앱 기본값** — 내장 동작.

`ThemeStore.attachingGlobals(...)`가 표시용으로 전역 레이어를 해결된
테마에 붙입니다. 붙인 값(`globalTextStyles`,
`globalTextElementOrder`, `themeSpecifiedListStyleFields`)은
`CodingKeys`에서 제외되어 저장·내보내기 테마에 들어가지 않습니다.
하프 시트 편집기는 전역 키를 `@AppStorage`로 관찰해야 시트 뒤 화면이
실시간으로 다시 그려집니다.

### 텍스트 위젯

요소 키: `title`, `meta`, `author`, `date`, `count`,
`communityName`, `communityDescription`, `forumName`,
`sectionHeader`, 그리고 (v6) `navigationTitle`, `tabLabel`,
`toolbarLabel`, `buttonLabel`, `settingsLabel`, `emptyStateTitle`,
`emptyStateMessage`, `searchPrompt`, `sheetTitle`, `linkText`,
`badgeText`, `footer`, `caption` (`AppTheme.textElements`).
요소/필드가 지정되지 않았을 때의 폴백:
author/date/count/communityDescription/emptyStateMessage/
searchPrompt/footer/caption/badgeText → meta,
communityName/forumName/navigationTitle/settingsLabel/
emptyStateTitle/sheetTitle → title,
tabLabel/toolbarLabel/buttonLabel/linkText → meta
(`AppTheme.fallbackElement(for:)`).

`ThemeTextStyle` 필드는 전부 optional입니다(`design`, `sizeOffset`
편집기 −4…+8·가져오기 클램프 −6…+12, `weight`, `color`,
`colorHex` — hex 또는 `"$palette"` 참조 — `hidden`, 그리고 v6
`tracking`, `lineSpacing`, `italic`, `underline`, `strikethrough`,
`textCase`, `opacity`, `minimumScaleFactor`, `lineLimit`). nil이면
아래
레이어를 따릅니다. 해결은 필드 단위 병합입니다: 테마 요소 > 테마
폴백 > 전역 요소 > 전역 폴백 > 기본값
(`AppTheme.textStyle(for:)`, `themeSpecifiedFields(for:)`). 행은
`.themedText(_:base:)` / `ThemedTextModifier`로 렌더링하고, 숨긴
위젯은 보이지 않게만 하지 말고 행에서 아예 빼야 구분자도 함께
사라집니다.

순서는 하나의 전역 요소 순서입니다(`AppTheme.textOrder`: 테마
`textElementOrder` > 전역 순서 > 기본, 빠진 요소는 기본 순서로
채움). 시트는 그룹의 슬롯을 그 순서 안에서 다시 써서 그룹 내 순서를
바꿉니다. 테마 `postMetaOrder`가 있으면 글 메타 그룹 순서가 고정되어
시트에서 바꿀 수 없습니다.

### 하프 시트 스캐폴드

`ListCustomizationSheetScaffold`가 눈/스타일/텍스트 세그먼트 컨트롤을
제공하고, 각 화면은 표시 탭 토글과 `TextWidgetGroup`을 넘깁니다.
시트는 `.customizationHalfSheet()`를 씁니다 — medium detent만(커지면
안 됨), 배경 상호작용 허용. 테마 지정 필드는 테마 지정 배지와 함께
비활성으로, 전역으로 꾸민 위젯은 사용자 지정으로 표시합니다.

### 테마 파일

내보내기 형식(`ThemeExport`): `{ "kind": "commuse-theme",
"version": 6, "theme": { …AppTheme… } }`. `.commuse-theme.json`
파일이나 `commuse://theme?data=…` 딥링크로 공유합니다. 링크
페이로드는 JSON을 zlib 압축해 `z.` 접두사와 함께 base64url로
인코딩하며, 기존 비압축 링크(plain base64url JSON)도 그대로
가져와집니다. 앱은 raw deflate로 내보내고, 가져오기는 외부
생성기가 만드는 wrapped zlib(0x78 헤더)도 받아들입니다.
`AppTheme`의 커스터마이징 필드는 전부 optional이라 구버전(v1
색상/글꼴부터 v5 텍스트 순서/숨김까지)도 지정되지 않은 항목은
기본으로 가져와집니다. v6는 `generatedBy`, `themeDescription`,
`palette`, `customValues`, 최상위 크롬, `screens`/`components`,
`modifiers`를 추가합니다(다음 절). v6 파일을 구버전 앱에서 열어도
핵심 필드는 적용됩니다 — 모르는 키는 무시되고 해결되지 않는
`"$palette"` 참조는 버려집니다. 가져오기는
`ThemeStore.sanitized(_:)`를 거칩니다: 모르는 enum 값은 폴백,
숫자는 클램프, 핵심 색상의 잘못된 리터럴 hex는 테마 거부, CSS는
20,000자 제한, 전역 레이어는 제거. 필드를 추가할 때는 optional로
만들고, `CodingKeys`에 넣고, sanitize하고, `ThemeEditView`에
노출하세요. 내보내기 버전은 구버전 앱이 파일을 잘못 읽을 때만
올립니다. 생성기용 계약(프롬프트, 전체 필드 표, 상한)은
[AI-THEME.ko.md](AI-THEME.ko.md)입니다.

### 화면·컴포넌트·modifier·팔레트 (v6)

`AppTheme` v6 필드, 전부 optional: `generatedBy` /
`themeDescription`(자기 신고 AI 이름과 설명 한 문장, 가져오기
요약에 표시). `palette`(`{name: "#RRGGBB"}`, 최대 32)는 모든
`*Hex` 필드, 텍스트 `colorHex`, modifier `colorHex`, `color`
커스텀 값에서 `"$name"`으로 참조합니다 — 참조는 참조로 저장되어
팔레트를 편집하면 참조하는 곳이 함께 바뀌고, 정의되지 않은 참조는
그 필드만 버립니다. `customValues`(`{name: ThemeCustomValue}`,
`kind`는 string/number/bool/color, 맞는
`stringValue`/`numberValue`/`boolValue`, 범위당 최대 32)는 왕복용
타입 주석으로 실행되지 않으며 모르는 키는 시각 효과가 보장되지
않습니다. 최상위 크롬 색상(`secondaryBackgroundHex`,
`surfaceHex`, `navigationBarHex`, `tabBarHex`, `toolbarHex`,
`sheetHex`, `buttonHex`, `buttonTextHex`, `linkHex`,
`destructiveHex`, `successHex`, `warningHex`, `shadowHex`,
`borderHex`)과 스타일(`borderWidth`, `shadowRadius`,
`shadowOpacity`, `navigationTitleDisplayMode`, `tabBarVisibility`,
`toolbarVisibility`, `buttonStyle`, `controlSize`,
`symbolVariant`, `symbolRenderingMode`, `imageScale`,
`dynamicTypeSize`, `scrollIndicators`, `globalTracking`,
`globalLineSpacing`).

`screens`(community, forum, postList, postView, favorites,
history, settings, search, sheets)와 `components`
(navigationBar, tabBar, toolbar, bottomBar, primaryButton,
secondaryButton, toggle, searchField, sheet, card, badge, avatar,
divider, emptyState, progress, link, menu, listRow, sectionHeader,
textField, picker, slider)는 키마다 `ThemeComponentStyle`을
매핑합니다 — optional `backgroundHex`/`foregroundHex`/
`accentHex`/`tintHex`/`borderHex`, `borderWidth`, `cornerRadius`,
`opacity`, `fontDesign`/`fontSizeOffset`/`fontWeight`, `padding`/
`horizontalPadding`/`verticalPadding`, `shadowRadius`/
`shadowOpacity`/`shadowOffsetY`, `hidden`, `modifiers`,
`customValues`. 해결은 필드 단위: 컴포넌트 스타일 > 화면 스타일 >
최상위 크롬/핵심 필드 > 전역 > 앱 기본값. `hidden`은 뒤로/닫기나
미리보기 종료 어포던스를 숨기지 않습니다.

`ThemeModifierSpec`(`{name, number?/string?/bool?/colorHex?}`)은
`ThemeModifierSpec.allowedNames`의 35개 이름 화이트리스트(opacity,
cornerRadius, borderWidth/Color, shadow*, padding*, scale,
rotation, blur, saturation, contrast, brightness, tracking,
lineSpacing, textCase, underline, strikethrough, italic,
fontWeight, fontDesign, foregroundColor, backgroundColor, tint,
hidden, lineLimit, minimumScaleFactor, symbolVariant,
symbolRenderingMode, imageScale, controlSize, buttonStyle)에서
고른 선언형 조정 하나입니다. 코드·식·URL 없음. 모르는 이름은
버리고, 숫자는 AI-THEME.ko.md 범위로 클램프하며, 스타일/키당 최대
24입니다. 순서: 화면 스타일 modifier, 컴포넌트
스타일 modifier, 최상위 `modifiers` 맵(화면/컴포넌트 키별) 순으로,
각 배열은 이름 있는 필드 뒤에 순서대로.

### 팩·프리셋·번들 파일

전부 `CommunityApp/Views/Bundle.swift`에 있습니다.

- 사이트 팩(`SitePack`): `{ "kind": "commuse-site-pack",
  "version": 1, "name": …, "configs": […SiteConfig…] }`,
  `.commuse-sitepack.json` / `commuse://sitepack?data=…`.
- 스킨 팩(`SkinPack`): `{ "kind": "commuse-skin-pack",
  "version": 1, "name": …, "skins": […AppTheme…] }`,
  `.commuse-skinpack.json` / `commuse://skinpack?data=…`.
- 프리셋(`Preset`): `{ "id": …, "name": …, "sites":
  […호스트 키, 순서 유지…], "masterSkinID": …?, "siteSkins":
  {호스트: 스킨 id} }`. 저장된 프리셋은 UserDefaults
  (`presets.v1` JSON)에 앱 테마 id를 참조해 저장되고, 번들
  안에서는 번들의 스킨 팩(또는 기본 제공 스킨)을 참조하며
  가져올 때 저장된 복사본 id로 재매핑됩니다.
- 번들 v2(`CommuseBundle`): `{ "kind": "commuse-bundle",
  "version": 2, "name": …, "sitePack": {"name": …,
  "configs": […]}?, "skinPack": {"name": …, "skins": […]}?,
  "presets": […Preset…] }` — 전부 선택적이고, 중첩 팩은 자체
  kind/version을 갖지 않습니다. `.commuse-bundle.json` /
  `commuse://bundle?data=…`.
- 번들 v1 가져오기 호환: `{ "version": 1, "themes": […],
  "masterThemeID": …, "siteThemes": {호스트: 테마 id},
  "siteConfigs": […] }`는 내부적으로 사이트 팩+스킨 팩+프리셋
  1개(마스터/사이트 스킨, 사이트=설정 호스트 뒤에 사이트 테마
  호스트)로 변환되어 같은 미리보기 → 요약 흐름을 탑니다.
  내보내기는 항상 v2입니다.

링크는 테마 링크와 같은 zlib `z.` 페이로드(상한 128KB,
wrapped zlib도 디코드)이며 스크립트 설정이 든 패키지는 링크가
거부됩니다 — 스크립트는 파일로만 이동합니다. 가져오기는 모든
패키지를 `ImportPackage`(번들+도착 종류)로 정규화하고
`ThemeStore.previewOverride`(마스터 스킨),
`previewSiteThemes`(호스트별), `previewSiteFilter`(커뮤니티
목록을 필터할 순서 있는 호스트, 배너용 `previewLabel`)로
미리보기합니다. sanitize는 개수 상한(설정/스킨 50, 프리셋 20,
사이트 100), 호스트 키 정규화, 팩에도 기본 제공에도 없는 스킨
참조 제거를 하고, 설정 검증 문제는 설정을 버리지 않고 요약에
보여줍니다.

### 커스터마이징 필드/위젯 추가하기

1. `AppTheme`에 optional 필드를 추가합니다(전역 설정이어야 하면
   `GlobalListStyleSettings`나 표시 탭 키에도).
2. `attachingGlobals` / 행 modifier(`ThemedListModifier`,
   `ThemedRowModifier`, `themedText`)에서 테마 > 전역 > 기본이
   되도록 해결하고, 비활성화용 테마 지정 필드를 기록합니다.
3. 편집기를 추가합니다: 테마 편집 섹션과, 전역이면 해당 하프 시트
   탭. 지정 안 함 옵션은 **기본**, 비활성 상태는 **테마 지정**으로
   표시하고, `Localizable.xcstrings`에 영어 번역을 추가합니다.
4. 현재 커스터마이징 저장 스냅샷(`ThemeStore.snapshotCurrent`)에
   포함해 저장된 테마가 화면을 재현하게 합니다.
5. 시뮬레이터에서 실제 목록 위에 시트를 열고 검증합니다: 배경이
   실시간으로 바뀌고, 테마 지정 필드는 비활성이며, 기본으로 되돌리면
   기본값이 복원되어야 합니다.
