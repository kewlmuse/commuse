# AI 테마 생성 (테마 v6)

[English](AI-THEME.md) · 사용자/개발자 커스터마이징 가이드:
[CUSTOMIZATION.ko.md](CUSTOMIZATION.ko.md) · 완성 예제:
[examples/AI-테마-예제.commuse-theme.json](examples/AI-테마-예제.commuse-theme.json)

AI — Muse, 구독 앱(ChatGPT / Claude / Gemini), Apple Intelligence,
API 모델 — 가 짧은 요청("한지 위에 먹색 다크", "파스텔, 둥글게,
여유 있게")만으로 커뮤즈 테마 전체를 설계해 JSON 파일 하나로 돌려줄
수 있습니다. 테마는 **데이터만**입니다. 색상, 글꼴, 레이아웃 선택,
화면별/컴포넌트별 스타일, 고정 화이트리스트의 선언형 modifier가
전부입니다. 테마 안에 코드는 없습니다 — JavaScript도, 식(expression)도,
가져올 URL도 없습니다. (Reader 모드 사용자 지정 CSS 하나만 기존
예외입니다. 보안 절 참고.)

이 문서는 그 계약입니다. 앱이 보내는 프롬프트, 정확한 스키마,
가져오기 검증 방식, 미리보기/피드백 흐름을 정합니다.
[AI-SITE-CONFIG.ko.md](AI-SITE-CONFIG.ko.md)의 사이트 설정 계약과
같은 구조이되, 한 가지가 다릅니다. 테마는 사이트 증거가 필요
없습니다. AI는 요청으로 설계하고, 앱은 실제 화면에서 검증하고
미리보기합니다.

## 동작 방식

1. 설정 → **테마** → **AI로 테마 만들기**, 또는 기존 테마를 길게
   눌러 **AI로 변형**(그 테마에서 출발).
2. 테마를 한두 줄로 설명합니다. 베이스를 고를 수도 있습니다:
   없음, 기본 제공 샘플, 내 테마 중 하나(그 JSON이 함께 가서 AI가
   처음부터 만들지 않고 편집합니다).
3. 아래 제공자 중 하나로 생성합니다. 앱은 요청과 함께 v6 계약
   전체(이 문서의 스키마·프롬프트·제한)를 인라인으로 보내므로,
   브라우징이 안 되는 AI도 필요한 것을 다 갖습니다.
4. 답은 `테마명.commuse-theme.json` 파일 첨부,
   `commuse://theme?data=…` 링크, 또는 붙여넣은 JSON으로
   돌아옵니다.
5. **미리보기**: 가져오기는 별도 미리보기 계층 없이 현재 앱(탭·이동
   상태 그대로)에 새 테마를 입히는 테마 미리보기 모드로 전환됩니다.
   커뮤니티·게시판·글·즐겨찾기·기록·설정·시트를 돌아다녀 보고, 떠
   있는 미리보기 종료 버튼을 누르면 요약(`generatedBy`, 설명,
   팔레트, 포함된 사용자 지정 CSS, 검증에서 버려지거나 클램프된
   항목)과 **가져오기** / **버리기**가 나옵니다. 확인하기 전에는
   저장되지 않습니다.
6. 검증에서 거부되거나 미리보기가 마음에 안 들면 요약의 **AI에게
   피드백 복사**를 씁니다. 검증 문제, 버려지거나 클램프된 항목,
   실패한 JSON, 계약 버전이 들어가며, 같은 AI 대화에 붙여넣으면
   수정본이 같은 미리보기 게이트를 다시 거칩니다.

## 제공자

AI 사이트 설정과 같은 제공자 집합입니다. 보내는 것은 구조 요약이
아니라 요청이고, 받는 것은 사이트 설정이 아니라 테마 파일입니다.

| 제공자 | 방식 | 비고 |
|---|---|---|
| Muse | 공유 시트로 요청+계약 전송 | 가능하면 `.commuse-theme.json` 파일 첨부, 아니면 `commuse://theme` 링크 한 줄 |
| 구독 앱 (ChatGPT, Claude, Gemini…) | 공유 시트, 감지된 앱으로 복사해 열기, 웹 링크 | 구독은 서드파티 API를 주지 않아 자동이 아닙니다. 답 파일을 커뮤즈로 공유하거나, 답 링크를 탭하거나, JSON을 붙여넣으세요. ChatGPT/Gemini 웹 제공자는 입력창을 채우기만 하고 자동 전송하지 않습니다 |
| Apple Intelligence | 온디바이스 FoundationModels, 구조화 생성 | iOS/macOS 26+와 기기 지원 필요(iPhone 15 non-Pro 불가), 실행 시점에 가용성 확인. 온디바이스 모델은 필드가 적을수록 잘하므로 간결한 테마를 권장합니다 |
| Anthropic / OpenAI API 키 | 내 키로 직접 호출 | JSON은 같은 미리보기 게이트로 파싱됩니다. 키는 Keychain에만 저장, 모델 편집 가능 |

파일 우선, 딥링크 다음, JSON 붙여넣기 마지막 — 사이트 설정과 같은
순서입니다. 스크립트 사이트 설정과 달리 테마에는 코드가 없어 링크
채널이 항상 허용됩니다(디코드 상한 32KB, 가져오기 형식 절 참고).

## 프롬프트 (AI에게 보내는 계약)

앱은 요청, 선택적 베이스 테마 JSON, 그리고 다음에 준하는
프롬프트를 보냅니다. 외부 AI와 스킬도 같은 계약을 따라야 하며,
아래 스키마 표가 규범입니다.

> 당신은 한국 커뮤니티 앱 커뮤즈(커뮤니티 → 게시판 → 글 → 글 보기,
> 즐겨찾기·기록·설정·검색·시트)의 테마를 설계합니다. **JSON 객체
> 하나만** 반환하세요. 산문 없이, 파일 첨부가 가능하면 마크다운
> 펜스 없이, 아니면 `commuse://theme?data=…` 링크 하나나 펜스로
> 감싼 JSON 블록 하나만. 파일이 되는 표면에서는
> `테마명.commuse-theme.json`으로 저장/첨부하세요.
>
> 형태: `{ "kind": "commuse-theme", "version": 6, "theme": { … } }`.
> `name` 말고는 전부 선택적입니다. 바꾸려는 게 아니면 생략하세요 —
> 생략한 필드는 사용자의 전역 설정이나 앱 기본값을 따르며, 대개
> 추측보다 낫습니다. 모든 키를 채우기보다 일관된 작은 테마(팔레트 +
> 크롬 + 화면/컴포넌트 몇 개 + 텍스트 스타일)를 선호하세요.
>
> 규칙:
> - 색상은 `#RRGGBB` hex이거나 자기 `palette`를 참조하는 `"$name"`.
>   팔레트를 먼저 정의하고 참조하세요. 글자는 읽을 수 있게(본문
>   글자 대 배경 대비 4.5:1 이상, 큰 글자/강조 3:1 이상). 팔레트가
>   한쪽으로 정해지면 `colorScheme`를 `light`나 `dark`로 지정하세요.
> - 문서에 있는 키, enum 값, 화면/컴포넌트 키, 텍스트 요소 키,
>   modifier 이름만 존재합니다. 나머지는 가져올 때 버려집니다.
>   코드는 없습니다: JavaScript 금지, `readerCSS` 외 CSS 금지,
>   URL 금지, 이미지 참조 금지.
> - `modifiers` 항목은 화이트리스트의 `{ "name": …, "number"|
>   "string"|"bool"|"colorHex": … }`이며 배열 순서대로 적용됩니다.
>   아껴 쓰세요(컴포넌트당 몇 개). 이름 있는
>   `ThemeComponentStyle` 필드가 있으면 그쪽을 선호하세요.
> - `customValues`는 타입 있는 주석(`string` / `number` / `bool` /
>   `color`)입니다. 테마와 함께 왕복하지만 모르는 키는 시각 효과가
>   보장되지 않으니 디자인 근거로 삼지 마세요.
> - `generatedBy`에 자기 이름/모델을, `themeDescription`에 사용자
>   언어로 테마 설명 한 문장을 넣으세요.
> - 작게 유지하세요: 이름 60자 이하, 팔레트 32색 이하,
>   화면/컴포넌트당 modifier 24개 이하, 파일 전체가 공유 링크에도
>   들어가게 32KB보다 훨씬 작게.
> - 베이스 테마가 포함되면 그것을 편집하세요: `id`는 빼고(가져올 때
>   앱이 새 id를 부여합니다), 요청이 말한 것만 바꾸고, 지정되지
>   않은 필드는 그대로 두세요.

## 스키마

```json
{
  "kind": "commuse-theme",
  "version": 6,
  "theme": { "name": "청자", "generatedBy": "…", "themeDescription": "…",
             "palette": { "ink": "#22302A" }, "accentHex": "$ink", … }
}
```

`kind`는 `commuse-theme`여야 하고, `version`은 이 스키마에서
6입니다(구버전도 가져와집니다 — 호환성 절 참고). `theme` 안의
커스터마이징 필드는 전부 선택적이고 모르는 키는 무시됩니다.
래퍼 없는 맨 테마 객체(`accentHex`/`fontDesign` 포함)도
가져와지지만, 생성기는 래퍼를 내야 합니다.

### 식별과 메타데이터 (v6 신규)

| 필드 | 타입 | 비고 |
|---|---|---|
| `id` | string | 선택적. 가져올 때 새 id 부여. 생성기는 생략하거나 슬러그 사용 |
| `name` | string | 필수, trim 후 비어 있지 않아야 하고 60자 이하 |
| `generatedBy` | string? | 생성한 AI의 이름/모델(자기 신고). 가져오기 요약에 표시되고 AI 피드백에 포함. 60자 이하 |
| `themeDescription` | string? | 테마 설명 한 문장("description" 필드이며 JSON 키는 `themeDescription`). 가져오기 요약에 표시. 500자 이하 |
| `isBuiltIn` | bool | 가져올 때 무시(`false` 강제). 생성기는 생략하거나 `false` 전송 |

### 팔레트와 커스텀 값 (v6 신규)

| 필드 | 타입 | 비고 |
|---|---|---|
| `palette` | `{ name: "#RRGGBB" }`? | 이름 있는 색상. 모든 `*Hex` 필드(`textStyles.*.colorHex`, modifier `colorHex`, `color` 커스텀 값 포함)는 리터럴 hex 대신 `"$name"`을 쓸 수 있습니다. 이름은 `[A-Za-z0-9_-]{1,32}`, 최대 32개. 정의되지 않은 이름 참조는 그 필드만 버립니다(테마 거부 아님) |
| `customValues` | `{ name: ThemeCustomValue }`? | 테마 수준 타입 주석. 화면/컴포넌트별(아래)도 같은 형태. 범위당 최대 64개, 이름 규칙은 팔레트와 동일 |

`ThemeCustomValue`: `{ "kind": "string"|"number"|"bool"|"color",
"stringValue"?: string, "numberValue"?: number, "boolValue"?: bool }`.
`kind`에 맞는 값 필드 하나만 읽고(`color`는 `stringValue`에 hex나
`"$palette"` 참조), 나머지는 버립니다. 문자열 값은 200자 이하.
커스텀 값은 데이터일 뿐입니다 — 왕복과 향후 알려진 키를 위해
보관되며, 실행되지 않고, 모르는 키는 시각 효과가 보장되지
않습니다.

### 핵심 필드 (기존 AppTheme)

| 필드 | 값 / 범위 | 생략 시 기본 |
|---|---|---|
| `accentHex`, `backgroundHex`, `textHex` | `#RRGGBB`, `"$palette"`, 또는 `""` | `""` = 시스템 기본. 여기 리터럴 hex가 잘못되면 테마를 **거부**합니다 |
| `fontDesign` | `default` / `serif` / `rounded` / `monospaced` | `default` |
| `fontName` | string? | 전체 테마의 커스텀/시스템 폰트 PostScript 또는 패밀리 이름. 사용 가능하면 `fontDesign`보다 우선하고, 없으면 `fontDesign`으로 대체되며 가져오기 요약에 경고가 표시됩니다. 100자 이내, 따옴표/괄호/세미콜론 불가 |
| `density` | `compact` / `regular` / `roomy` | `regular` |
| `cornerRadius` | 숫자, 0…20 클램프 | 8 |
| `colorScheme` | `system` / `light` / `dark` | `system` |

### 표시 토글과 리더 (기존)

전부 선택적 Bool입니다. 생략하면 사용자의 전역 하프 시트 설정이
적용되고, 지정하면 테마가 이기며 하프 시트 필드에 테마 지정 배지가
붙습니다.

| 필드 | 의미 |
|---|---|
| `showForumIcon`, `showFavoriteStar`, `showListChevron` | 게시판 목록 아이콘 / 즐겨찾기 별 / 목록 꺾쇠 |
| `showPostAvatar`, `showPostAuthor`, `showPostDate`, `showPostViews`, `showPostLikes`, `showPostComments`, `hideNotices` | 글 행 아바타와 메타 항목. `hideNotices`는 공지 행 제거 |
| `showCommunityDescription` | 커뮤니티 행 설명 |
| `readerFont` | `site` / `system` / `serif` / `sans` |
| `readerFontName` | 리더 모드 커스텀/시스템 폰트 이름. `readerFont`보다 우선합니다 |
| `readerFontSize` | px 12…60, 음수 Dynamic Type 단계(−1…−12), 또는 −100 = 시스템 따르기. 0 = 사이트 기본 |
| `readerLineHeight` | 0…2.4 (0 = 사이트 기본) |
| `readerCSS` | 전역 CSS 뒤에 붙어 이기는 사용자 지정 CSS. 20,000자 상한, 가져오기 요약에 표시. 타이포그래피 필드를 선호하고, 요청이 있을 때만 CSS 사용 |

### 심화 목록/행 필드 (기존)

| 필드 | 값 / 클램프 |
|---|---|
| `listStyle` | `automatic` / `plain` / `grouped` / `insetGrouped` |
| `rowStyle` | `plain` / `card` |
| `rowSeparator` | `automatic` / `visible` / `hidden` |
| `separatorHex`, `rowBackgroundHex`, `badgeHex` | hex 또는 `"$palette"`. 잘못되면 필드만 버림 |
| `rowVerticalPadding` | 0…32 |
| `rowHorizontalPadding` | 0…40 |
| `rowSpacing` | 0…32 (행 안 위젯 간격) |
| `rowAlignment` | `top` / `center` |
| `sectionHeaderStyle` | `automatic` / `accent` / `uppercase` / `small` |
| `titleTextStyle` | `caption` / `subheadline` / `body` / `headline` |
| `metaTextStyle` | `caption2` / `caption` / `footnote` / `subheadline` |
| `titleLineLimit` | 정수 1…4 |
| `postLayout` | `standard` / `oneLine` / `metaAbove` / `metaTrailing` |
| `metaSeparator` | `none` / `dot` / `bar` (메타 위젯 사이) |
| `metaIconStyle` | `icon` / `text` / `none` (숫자 위젯) |
| `postMetaOrder` | `author`, `memo`, `date`, `views`, `likes`, `comments`의 부분집합/순서. 빠진 종류는 기본 순서로 뒤에 |
| `avatarPosition` | `leading` / `trailing` |
| `avatarSize` | 16…64 |
| `avatarShape` | `circle` / `rounded` / `square` |
| `noticeBadgePosition` | `beforeTitle` / `afterTitle` / `trailing` / `hidden` |
| `badgeStyle` | `capsule` / `rounded` / `plain` |
| `forumStarPosition`, `forumIconPosition`, `communityIconPosition` | `leading` / `trailing` |
| `communityIconSize` | 14…64 |
| `communityLayout` | `standard` (설명 아래) / `oneLine` (오른쪽) |


### 최상위 크롬 (v6 신규)

앱 전체 크롬 색상과 스타일입니다. 아래 화면/컴포넌트 스타일이
필드 단위로 덮어씁니다.

| 필드 | 값 / 클램프 |
|---|---|
| `secondaryBackgroundHex`, `surfaceHex` | 그룹/보조 배경, 카드·시트 표면 |
| `navigationBarHex`, `tabBarHex`, `toolbarHex`, `sheetHex` | 바와 시트 배경 |
| `buttonHex`, `buttonTextHex` | 주요(채움) 버튼 배경 / 라벨. 라벨을 생략하거나 배경 위에서 읽을 수 없으면(대비 3:1 미만) 검정/흰색으로 자동 교정 |
| `linkHex`, `destructiveHex`, `successHex`, `warningHex` | 의미 색상 |
| `shadowHex`, `borderHex` | 기본 그림자 / 테두리 색상 |
| `borderWidth` | 0…8 |
| `shadowRadius` | 0…40 |
| `shadowOpacity` | 0…1 |
| `navigationTitleDisplayMode` | `automatic` / `inline` / `large` |
| `tabBarVisibility`, `toolbarVisibility` | `automatic` / `visible` / `hidden` |
| `buttonStyle` | `automatic` / `plain` / `bordered` / `borderedProminent` / `borderless` |
| `controlSize` | `mini` / `small` / `regular` / `large` / `extraLarge` |
| `symbolVariant` | `none` / `fill` / `circle` / `square` / `slash` |
| `symbolRenderingMode` | `monochrome` / `hierarchical` / `palette` / `multicolor` |
| `imageScale` | `small` / `medium` / `large` |
| `dynamicTypeSize` | `xSmall` / `small` / `medium` / `large` / `xLarge` / `xxLarge` / `xxxLarge` / `accessibility1`…`accessibility5`. 생략 = 시스템. 테마가 요청하는 상한/하한일 뿐, 사용자 설정보다 글자를 줄이는 수단이 아닙니다 — 접근성 크기가 이깁니다 |
| `scrollIndicators` | `automatic` / `visible` / `hidden` |
| `globalTracking` | −2…10 (자간, pt) |
| `globalLineSpacing` | 0…20 (pt) |

모든 `*Hex` 크롬 필드는 `"$palette"` 참조를 받습니다. 잘못된 hex나
정의되지 않은 참조는 그 필드만 버립니다.

### 화면과 컴포넌트 (v6 신규)

`screens`와 `components`는 고정 키를 `ThemeComponentStyle`에
매핑합니다. 모르는 키는 버립니다.

화면 키(9): `community`, `forum`, `postList`, `postView`,
`favorites`, `history`, `settings`, `search`, `sheets`.

컴포넌트 키(22): `navigationBar`, `tabBar`, `toolbar`,
`bottomBar`, `primaryButton`, `secondaryButton`, `toggle`,
`searchField`, `sheet`, `card`, `badge`, `avatar`, `divider`,
`emptyState`, `progress`, `link`, `menu`, `listRow`,
`sectionHeader`, `textField`, `picker`, `slider`.

`ThemeComponentStyle` — 전부 선택적:

| 필드 | 타입 / 클램프 |
|---|---|
| `backgroundHex`, `foregroundHex`, `accentHex`, `tintHex`, `borderHex` | hex 또는 `"$palette"` |
| `borderWidth` | 0…8 |
| `cornerRadius` | 0…40 (999식 알약 값은 40으로 클램프) |
| `opacity` | 0…1 |
| `fontDesign` | `default` / `serif` / `rounded` / `monospaced` |
| `fontSizeOffset` | −6…12pt (편집기 범위 −4…+8) |
| `fontWeight` | `light` / `regular` / `medium` / `semibold` / `bold` / `heavy` |
| `padding` | 0…40 |
| `horizontalPadding`, `verticalPadding` | 각 0…40. 축별로 `padding`을 덮어씀 |
| `shadowRadius` | 0…40 |
| `shadowOpacity` | 0…1 |
| `shadowOffsetY` | −20…20 |
| `hidden` | Bool. 숨김이 의미 있는 곳에서 컴포넌트를 숨김(화면을 떠나는 데 필요한 내비게이션 — 뒤로/닫기 — 은 숨기지 않음) |
| `modifiers` | `[ThemeModifierSpec]`, 최대 16, 아래 화이트리스트 |
| `customValues` | `{ name: ThemeCustomValue }`, 최대 32, 위와 동일 |

해결은 필드 단위, 위쪽 우선: **컴포넌트 스타일 > 화면 스타일 >
최상위 크롬/핵심 테마 필드 > 전역 하프 시트 설정 > 앱 기본값**.
그래서 `components.tabBar.tintHex`가 `tabBarHex`를 이기고, 그것이
시스템 탭 바를 이깁니다. 스타일이 지정하지 않은 필드는 아래로
흘러가고, 빈 스타일은 아무것도 바꾸지 않으며 가져올 때 버려집니다.

### 선언형 modifier (v6 신규)

modifier는 화이트리스트에 있는 SwiftUI식 조정 하나를 데이터로 쓴
것입니다: `{ "name": "cornerRadius", "number": 14 }`,
`{ "name": "textCase", "string": "uppercase" }`,
`{ "name": "underline", "bool": false }`,
`{ "name": "borderColor", "colorHex": "$line" }`. 표에 따라
파라미터 필드 하나만 읽고 나머지는 버립니다. modifier는 세 곳에
있고 이 순서로 적용됩니다: 화면 스타일의 `modifiers`, 컴포넌트
스타일의 `modifiers`, 최상위 `modifiers` 맵(`{ 화면또는컴포넌트키:
[ThemeModifierSpec] }`, 키는 위 화면/컴포넌트 목록) — 각 배열은
순서대로, 그 스타일의 이름 있는 필드 뒤에. 이름 있는 필드를
선호하세요. modifier는 이름 있는 필드로 말할 수 없는 것(스케일,
회전, 블러, 심볼 변형 등)을 위한 것입니다.

화이트리스트(35개 이름. 나머지는 버려지며 실행되지 않습니다):

| 이름 | 파라미터 | 범위 / 값 |
|---|---|---|
| `opacity` | number | 0…1 |
| `cornerRadius` | number | 0…40 |
| `borderWidth` | number | 0…8 |
| `borderColor` | colorHex | hex 또는 `"$palette"` |
| `shadowRadius` | number | 0…40 |
| `shadowOpacity` | number | 0…1 |
| `shadowOffsetY` | number | −20…20 |
| `padding` | number | 0…40 |
| `horizontalPadding` | number | 0…40 |
| `verticalPadding` | number | 0…40 |
| `scale` | number | 0.5…2 |
| `rotation` | number | −180…180 (도) |
| `blur` | number | 0…20 |
| `saturation` | number | 0…3 |
| `contrast` | number | 0…2 |
| `brightness` | number | −1…1 |
| `tracking` | number | −2…10 |
| `lineSpacing` | number | 0…20 |
| `textCase` | string | `automatic` / `uppercase` / `lowercase` |
| `underline` | bool | |
| `strikethrough` | bool | |
| `italic` | bool | |
| `fontWeight` | string | `light` / `regular` / `medium` / `semibold` / `bold` / `heavy` |
| `fontDesign` | string | `default` / `serif` / `rounded` / `monospaced` |
| `foregroundColor` | colorHex | hex 또는 `"$palette"` |
| `backgroundColor` | colorHex | hex 또는 `"$palette"` |
| `tint` | colorHex | hex 또는 `"$palette"` |
| `hidden` | bool | 스타일 `hidden`과 같은 가드 |
| `lineLimit` | number (정수) | 1…10 |
| `minimumScaleFactor` | number | 0.3…1 |
| `symbolVariant` | string | `none` / `fill` / `circle` / `square` / `slash` |
| `symbolRenderingMode` | string | `monochrome` / `hierarchical` / `palette` / `multicolor` |
| `imageScale` | string | `small` / `medium` / `large` |
| `controlSize` | string | `mini` / `small` / `regular` / `large` / `extraLarge` |
| `buttonStyle` | string | `automatic` / `plain` / `bordered` / `borderedProminent` / `borderless` |

상한: 스타일/최상위 키당 modifier 최대 24.
범위 밖 숫자는 거부하지 않고 클램프합니다(가져오기 요약에 표시).

### 텍스트 스타일 (v6 확장)

`textStyles`는 요소 키를 `ThemeTextStyle`에 매핑합니다. 전부
선택적이고 필드 단위로 병합됩니다(테마 요소 > 테마 폴백 > 전역
요소 > 전역 폴백 > 앱 기본값).

요소 키(22). 앞의 아홉은 기존 행 위젯, 나머지는 v6 신규:

`title`, `meta`, `author`, `date`, `count`, `communityName`,
`communityDescription`, `forumName`, `sectionHeader`,
`navigationTitle`, `tabLabel`, `toolbarLabel`, `buttonLabel`,
`settingsLabel`, `emptyStateTitle`, `emptyStateMessage`,
`searchPrompt`, `sheetTitle`, `linkText`, `badgeText`, `footer`,
`caption`.

요소/필드가 지정되지 않았을 때의 폴백: `author`, `date`, `count`,
`communityDescription`, `emptyStateMessage`, `searchPrompt`,
`footer`, `caption`, `badgeText` → `meta`. `communityName`,
`forumName`, `navigationTitle`, `settingsLabel`, `emptyStateTitle`,
`sheetTitle` → `title`. `tabLabel`, `toolbarLabel`, `buttonLabel`,
`linkText` → `meta`.

`ThemeTextStyle` 필드:

| 필드 | 값 / 클램프 |
|---|---|
| `design` | `default` / `serif` / `rounded` / `monospaced` |
| `sizeOffset` | 요소 기본 크기에서 −6…12pt (편집기 −4…+8) |
| `weight` | `light` / `regular` / `medium` / `semibold` / `bold` / `heavy` |
| `color` | `text` / `secondary` / `tertiary` / `accent` / `custom` |
| `colorHex` | hex 또는 `"$palette"`, `color`가 `custom`일 때 사용 |
| `hidden` | Bool. 위젯을 아예 뺌(구분자도 함께 사라짐) |
| `tracking` *(v6)* | −2…10 |
| `lineSpacing` *(v6)* | 0…20 |
| `italic` *(v6)* | bool |
| `underline` *(v6)* | bool |
| `strikethrough` *(v6)* | bool |
| `textCase` *(v6)* | `automatic` / `uppercase` / `lowercase` |
| `opacity` *(v6)* | 0…1 |
| `minimumScaleFactor` *(v6)* | 0.3…1 |
| `lineLimit` *(v6)* | 정수 1…10 |

`textElementOrder`(기존)는 행 위젯 순서를 정합니다. 요소 키
배열이며, 빠진 요소는 기본 순서로 채우고 모르는/중복 키는
버립니다. `postMetaOrder`(위)는 글 메타 그룹을 따로 고정합니다.


### 커스텀 폰트

`fontName`(테마, 텍스트 요소, 화면/컴포넌트 스타일, `fontName`
수정자)과 `readerFontName`은 폰트를 PostScript 또는 패밀리 이름으로
참조합니다 — 시스템 폰트(예: `AppleSDGothicNeo-Regular`,
`AppleSDGothicNeo-Regular`, `Georgia`, `Menlo`) 또는 설정 → 테마 →
커스텀 폰트에서 가져온 폰트(TTF/OTF/TTC, 기기에 등록되어 Application
Support에 보관)입니다. 우선순위는 요소/컴포넌트 `fontName` > 테마
`fontName` > `fontDesign`입니다. 기기에 없는 이름은 테마를 거부하지
않고 글꼴 디자인으로 대체되며, 가져오기 요약에 없는 폰트 이름이
표시됩니다. 생성 AI는 실제 시스템 폰트 이름만 쓰고, 한국어 텍스트에는
한국어 글리프가 있는 폰트만 지정하며, 확신이 없으면 생략해야 합니다.
**생성 AI는 폰트 파일을 절대 넣지 않습니다.**

내장 폰트는 AI 기능이 아니라 사용자 파일 기능입니다: 테마/스킨
팩/번들 **파일**을 내보내면 참조하는 가져온 폰트가
`fonts: [{name, familyName, displayName, fileName, dataBase64}]`로
포함됩니다(최대 4개, 개당 2MB, 전체 4MB, TTF/OTF/TTC 매직 검사).
가져오기 미리보기에서는 미리보기용으로 등록되고, 저장하면 기기 폰트
라이브러리에 설치되며 저장된 테마에서는 데이터가 제거됩니다. 딥
링크와 AI 프롬프트는 `dataBase64`를 제거하고 이름 참조만 남깁니다
(32KB 상한). 공유 권한이 있는 폰트만 내보내세요.

리더 모드는 `readerFontName`을 웹뷰 안에 적용합니다: 시스템 폰트는
CSS 패밀리 이름으로 풀리고, 가져온 폰트나 테마 내장 폰트의
바이트는 FontFace API로 페이지에 전달됩니다(WebContent
프로세스는 앱 프로세스에 등록된 폰트를 볼 수 없습니다). 보통 굵기/스타일 한
얼굴만 내장되므로 굵게/기울임은 합성되고 TTC는 첫 얼굴이
렌더링됩니다.

## 가져오기 검증

가져오기는 미리보기 전에 `ThemeStore.sanitized(_:)`를 거칩니다.
생성기 계약 — 무엇이 남고, 무엇이 조정되고, 무엇이 거부되는지:

- **테마 거부**: JSON 객체가 아니거나 `kind`가 다름. 이름이 비었거나
  60자 초과. `accentHex`/`backgroundHex`/`textHex`의 리터럴 hex가
  잘못됨(정의되지 않은 `"$palette"` 참조는 대신 그 필드만 버림).
- **조용히 버림**(요약에 표시): 모든 수준의 모르는 키. 모르는
  화면/컴포넌트/요소/modifier 이름. 모르는 enum 값(필드 폴백).
  핵심 세 필드 밖의 잘못된 hex나 정의되지 않은 팔레트 참조. 빈
  스타일. `kind`가 모르거나 맞는 값 필드가 없는 커스텀 값. 전역
  레이어(테마의 일부가 아님). `isBuiltIn`(`false` 강제).
- **클램프**(요약에 표시): 모든 숫자를 표 범위로. `readerCSS`
  20,000자, `generatedBy` 60자, `themeDescription` 500자, 커스텀
  값 문자열 200자.
- **개수 상한**: 팔레트 최대 32, 범위당 커스텀 값 최대 32,
  스타일/키당 modifier 최대 24. 초과분은 버립니다
  (딕셔너리 순서는 보장되지 않으니, 어느 항목이 남는지에 기대지
  말고 상한 아래로 유지하세요).
- 팔레트 참조는 검증 시점에 해결하되 저장 테마에는 참조로 남아,
  테마 편집에서 팔레트를 바꾸면 참조하는 모든 곳이 함께 바뀝니다.

쓸 만하게 sanitize된 테마는 항상 미리보기됩니다. 위 거부 목록만
미리보기를 막습니다. 의도된 설계입니다. 미리보기는 취향의
검증자이고, sanitize는 안전과 형태의 검증자입니다.

## 미리보기와 피드백 흐름

미리보기는 테마를 입은 실제 앱이라(동작 방식 참고) 모든
화면·컴포넌트를 제자리에서 확인할 수 있습니다. 다크/라이트, 시트,
글 보기의 리더 타이포그래피 포함. 미리보기 종료 후 요약에는 이름,
`generatedBy`, 설명, 팔레트 스와치, 스타일이 지정된
화면/컴포넌트/텍스트 요소, 있으면 사용자 지정 CSS, 검증의
버림/클램프 목록이 나옵니다.

피드백 텍스트(**AI에게 피드백 복사**)에는 계약 버전(테마 v6), 검증
문제와 버림/클램프 항목, `generatedBy`, 받은 그대로의 전체 JSON이
들어갑니다. 사용자 데이터는 없습니다 — 테마에는 샐 것이 없습니다.
같은 AI 대화에 붙여넣으면 수정본이 같은 미리보기 게이트를 다시
거칩니다. 앱 내 API/온디바이스 제공자는 피드백으로 바로 재생성할
수 있고, 웹 제공자는 입력창에 채워지기만 하며 자동 전송되지
않습니다.

피드백이 명시적으로 짚는 흔한 생성기 실수: 키나 modifier 이름
지어내기, 표 밖 enum 값, 팔레트 항목 없는 팔레트 참조, 모든 필드
채우기(사용자 전역 설정을 곳곳에서 덮어씁니다 — 생략하세요),
대비 낮은 글자/배경 쌍, 내비게이션 크롬의 `hidden`.

## 가져오기 형식

- **파일**: `테마명.commuse-theme.json` — 커뮤즈로 공유, 파일 열기,
  또는 설정 → 테마 → 파일에서 가져오기. 선호 채널.
- **딥링크**: `commuse://theme?data=…` — zlib 압축 JSON,
  base64url, `z.` 접두사(기존 비압축 base64url JSON도 그대로
  가져와지고, 외부 생성기의 wrapped zlib도 디코드됩니다). 디코드
  페이로드 상한 32KB. 테마에는 코드가 없어 링크가 항상
  허용됩니다 — 파일만 되는 스크립트 사이트 설정과 다릅니다.
- **클립보드/붙여넣기**: JSON(또는 링크)을 복사해 클립보드 배너를
  받거나, 설정 → 테마 → 가져오기에 붙여넣기.
- **팩과 번들**: v6 테마는 스킨 팩과 번들 안에 그대로 이동합니다
  (`skins: […AppTheme…]`, CUSTOMIZATION.ko.md 참고). 팩/번들
  링크는 자체 128KB 상한을 유지합니다.

v6 빌드의 내보내기는 항상 v6입니다. 테마 길게 누르기 → 파일
내보내기 또는 링크 공유. 내보낸 JSON에는 저장된 팔레트, 커스텀 값,
화면/컴포넌트, modifier가 포함됩니다.

## 호환성

- **구버전 테마를 v6 앱으로**: v1(색상/글꼴)부터 v5(텍스트
  순서/숨김)까지 그대로 가져와집니다. v6 필드는 전부 선택적이고
  지정되지 않은 항목은 기본(전역/기본값)으로 남습니다. 구버전
  테마를 담은 스킨 팩과 번들 v1/v2도 같은 규칙입니다.
- **v6 테마를 구버전 앱으로**: 관대한 디코더가 모르는 키를
  무시하므로 핵심 테마(색상, 글꼴, 목록/행, 리더, 기존 텍스트
  위젯)는 적용됩니다. 핵심 필드의 팔레트 참조는 거기서 해결되지
  않아 그 필드가 버려지고, 화면/컴포넌트/modifier/새 텍스트 요소는
  무시됩니다. 구버전을 겨냥한 생성기는
  `accentHex`/`backgroundHex`/`textHex`에 리터럴 hex를 넣고 v6
  필드는 점진적 향상으로 취급하세요.
- 내보내기 `version`은 가져오기 쪽에 정보용입니다(디코더는 필드
  선택적). 도구와 피드백이 계약 리비전을 이름으로 부를 수 있게
  존재합니다.

## 보안

- **코드 없음.** 테마는 색상, enum, 숫자, Bool, 짧은 문자열입니다.
  modifier는 스칼라 파라미터를 받는 35개 이름 화이트리스트입니다
  — 식도, 셀렉터도, URL도, 파일/네트워크 접근도, 쿠키·계정·사이트
  콘텐츠 접근도 없습니다.
- **화이트리스트 + 상한.** 모르는 이름/키는 버리고, 모든 숫자는
  클램프하고, 개수는 캡을 둡니다(팔레트, 커스텀 값, modifier,
  문자열 길이, 링크 페이로드 32KB). 악의적 테마가 할 수 있는
  최악은 미리보기에서 못생겨 보이는 것이고, 저장하려면 사용자의
  명시적 가져오기가 필요합니다.
- **Reader CSS**는 이어받은 유일한 예외입니다. `readerCSS`는 글
  본문 웹 콘텐츠만 꾸미고, 20,000자 상한이며, 확인 전에 가져오기
  요약에 그대로 표시됩니다. 생성기는 요청이 리더 재스타일링을
  말할 때만 넣으세요.
- **개인 데이터 없음.** 테마에는 계정·사이트·읽기 데이터가
  없습니다. `generatedBy`/`themeDescription`은 자기 신고
  라벨입니다. 피드백 텍스트에는 테마 JSON과 검증 결과만 들어갑니다.
- `hidden`은 나가는 길을 없앨 수 없습니다. 뒤로/닫기와 미리보기
  종료 어포던스는 테마 숨김을 무시합니다.

## 예제

[examples/AI-테마-예제.commuse-theme.json](examples/AI-테마-예제.commuse-theme.json)은
완성된 v6 테마("AI 예제 — 청자", 청자+먹+주홍)로, 팔레트와 참조,
커스텀 값, 최상위 크롬, 화면 9개 전부, 컴포넌트 22개 전부,
화이트리스트 modifier, 텍스트 요소 22개 전부와 v6 텍스트 필드를
사용합니다. 같은 미리보기 흐름으로 가져와집니다. 체크리스트가
아니라 형태 참고로 쓰세요 — 좋은 테마 대부분은 훨씬 적게
지정합니다.
