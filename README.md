# LaTeXSnip

<https://github.com/suho-han/latex-snip> · [English](README.en.md)

화면에 있는 수식을 **단축키 → 두 번 클릭 → LaTeX 클립보드**로 옮기는 macOS 메뉴 막대 앱입니다.
Developer ID 서명·공증(notarization)·DMG 없이 설치·실행됩니다.

    ⌘⇧X  →  화면이 얼어붙음  →  첫 클릭(시작점) + 둘째 클릭(끝점)  →  LaTeX가 클립보드에

## 화면

<img src="docs/images/menu.png" width="220" alt="메뉴 막대 패널"> <img src="docs/images/preview.png" width="330" alt="복사 후 미리보기"> <img src="docs/images/action-bar.png" width="330" alt="선택 후 액션 바">

메뉴 막대 패널 · 복사 직후 미리보기(배지가 실제 클립보드 상태를 알려 줍니다) · 선택 후 `변환 ⏎ / 다시 선택 R / 취소 Esc` 바

<details>
<summary>설정 창 · 고급의 예시 카드 · 첫 실행 안내</summary>

<img src="docs/images/settings.png" width="520" alt="설정 창">

기본 화면은 세 묶음: 인식 엔진 · 단축키 · 업데이트.

<img src="docs/images/settings-advanced.png" width="520" alt="설정 창 고급 ▸ 인식 동작">

**고급 ▸ 인식 동작** — 동작마다 입력(실제 논문 크롭)/출력(모델이 돌려준 결과) 카드가 붙어 있고, 2.6초마다 `지금`(그 동작으로 읽은 결과)과 `빼면`(그 동작 없이 읽은 결과)을 오갑니다.

<img src="docs/images/first-run.png" width="420" alt="첫 실행 안내">

첫 실행 안내(비모달).

</details>

이미지는 **앱 자신의 데모 모드**(`--demo-menu` · `--demo-settings` · `--demo-ui` · `--demo-first-run` 의 `--snapshot`)로 저장한 것으로, 화면 기록 권한 없이 앱이 그리는 그대로 찍힙니다. 설정 창 푸터의 빨간 `화면 기록 꺼짐` 은 스냅샷 프로세스에 권한이 없어서이고, 설치본에서 권한을 켜면 초록 `화면 기록 허용됨` 으로 바뀝니다.

## 동작 방식

1. **단축키** — Carbon `RegisterEventHotKey`. 접근성 권한이 필요 없습니다.
2. **캡처** — ScreenCaptureKit `SCScreenshotManager` 로 모든 디스플레이를 네이티브 해상도로 캡처합니다. 캡처가 끝난 뒤 그 스크린샷 위에 선택 오버레이를 띄우므로 선택 중에 화면이 바뀌어도 어긋나지 않습니다.
3. **선택** — 화면 위쪽 한 줄이 무엇을 하면 되는지 안내합니다. 첫 클릭이 한쪽 모서리, 둘째 클릭이 반대쪽(드래그도 동작). `Esc` 취소.
4. **인식** — 기본은 **Apple 온디바이스 모델**(FoundationModels, 기기 안에서만 실행) — 네트워크로 아무것도 나가지 않습니다. `codex`/`openai` 는 설정에서 직접 고를 때만 호출됩니다.
5. **확인/재촬영** — `✅ 변환 ⏎` / `🔄 다시 선택 R` / `❌ 취소 Esc` 바가 뜹니다.
6. **복사·검증** — `LatexSanitizer` 가 코드펜스·`$`·`\documentclass` 포장을 벗겨 `NSPasteboard` 에 넣고, 결과를 미니 LaTeX 렌더러로 그린 미리보기에 실제 클립보드 상태 배지를 붙입니다(`다시 복사` = ⌘C).

정리·보정은 모델 출력을 그대로 믿지 않습니다: 빈 크롭 게이트 → 2배 확대 → 교차 확인 → 중첩 분수 재조립 → 위첨자/꼬리 재읽기 → 악센트·굵기·직립·세로막대·스타일 보정 → 근호 범위 교정. 각 단계의 원리·안전장치·실측은 **[docs/reference.md](docs/reference.md)** 에 있습니다.

## 설치

**공개 릴리스**

    curl -L -o /tmp/LaTeXSnip-0.1.0.zip https://github.com/suho-han/latex-snip/releases/latest/download/LaTeXSnip-0.1.0.zip
    unzip /tmp/LaTeXSnip-0.1.0.zip -d /Applications
    xattr -dr com.apple.quarantine /Applications/LaTeXSnip.app && open /Applications/LaTeXSnip.app

**직접 빌드**

    ./scripts/build-app.sh          # dist/LaTeXSnip.app + zip + cask
    ./scripts/install.sh            # /Applications 설치 + quarantine 제거 + 실행

`build-app.sh` 는 키체인의 Apple Development 인증서로 서명하고, 없으면 ad-hoc 으로 떨어집니다(공증은 하지 않습니다).

**Homebrew cask** — `dist/latexsnip.rb` 를 tap 의 `Casks/` 에 넣고 릴리스 zip 을 올리면:

    brew install --cask suho-han/tap/latexsnip

Homebrew 는 `curl` 로 받으므로 quarantine 이 붙지 않고, Gatekeeper 는 quarantine 이 붙은 앱만 검사합니다.

**다른 Mac에서** — 저장소를 클론해 그 기기에서 빌드합니다. 필요한 것: macOS 14+, Swift 툴체인(`xcode-select --install`), 기본 엔진을 쓰려면 Apple Intelligence. 인증서가 없는 기기는 ad-hoc 서명이 되고, 그 경우 **리빌드할 때마다 화면 기록 권한을 다시 켜야 합니다**.

## 사용

- 메뉴 막대 `∫` 를 누르면 앱이 직접 그린 패널이 열립니다: 수식 캡처 · 마지막 결과 복사/미리보기(⌘P) · 최근 변환 · 업데이트 확인 · 설정(⌘,) · 종료(⌘Q).
- **설정**의 기본 화면은 인식 엔진 · 단축키 · 업데이트 세 묶음이고, 개발자 항목은 **고급** 을 눌렀을 때만 펼쳐집니다.
- **인식 동작은 모두 기본 켜짐이고 스위치가 없습니다.** 측정으로 이득이 확인된 기본값이라 끌 이유가 없고, 그 실행에서만 끄려면 CLI 플래그(`--no-verify` · `--scale 1` · `--no-bold-fix` · `--no-style-fix` · `--no-warmup` …)를 씁니다. 플래그는 저장값을 덮어쓰지 않습니다.
- 인식 프롬프트는 기본값을 권장합니다(온디바이스 모델은 프롬프트를 바꿔도 출력이 통계적으로 달라지지 않았습니다).
- 로그: `~/Library/Logs/LaTeXSnip.log` — 결과는 **앞 60자만** 남기고 1MB 에서 `.1.log` 로 넘깁니다.

## 업데이트

앱은 **릴리스만** 따라갑니다(개발 체크아웃 빌드는 스스로를 교체하지 않습니다).

    LaTeXSnip --update-check [--json]   # 지금 확인 / 기계용
    LaTeXSnip --update-apply            # 내려받기 → 서명·버전·체크섬 검증 → 교체 → 재실행

| state | 뜻 | 자동 설치 |
|---|---|---|
| `up-to-date` | 설치본이 최신 릴리스 | – |
| `available` | 더 새 릴리스가 있고 zip 자산이 있음 | 한다 |
| `development` | 릴리스 태그 없이 체크아웃에서 빌드함 | 하지 않는다 |
| `blocked` | 새 릴리스지만 zip 자산이 없음 | 하지 않는다 |
| `failed` | 피드를 읽지 못함(비공개·없음·네트워크) | 하지 않는다 |

- 확인은 기본 켜짐·6시간 간격, `releases/latest` 를 **익명으로 1회** 읽습니다(토큰 미저장 → 저장소가 공개여야 함). API 가 막으면(시간당 60회/IP) `releases.atom` 으로 한 번 더 묻고, 체크섬은 함께 올린 `…zip.sha256` 자산으로 검증합니다.
- 적용 전 ① 번들 ID ② 버전 ③ 릴리스가 밝힌 sha256 ④ `codesign --verify --deep --strict` ⑤ 서명 팀(`XFC9GKL27H`)을 확인하고, 하나라도 어긋나면 아무것도 바꾸지 않습니다. 같은 번호의 새 빌드도 자산 체크섬(또는 빌드 시각)으로 알아봅니다.
- 릴리스 발행: `./scripts/release.sh 0.1.0` — 아직 0.1.0 이라 **버전을 올리지 않고 같은 번호로 태그·릴리스·자산을 교체**합니다(`REPLACE=1`). 릴리스 뒤 커밋이 쌓이면 체크아웃 빌드는 개발 빌드가 되므로, 다시 발행해야 설치본과 같아집니다.

자세한 규칙(캐시·폴백·교체 확인)은 **[docs/reference.md](docs/reference.md#릴리스와-자동-업데이트)**.

## 인식 엔진

| 백엔드 | 준비물 | 실측 지연 | 네트워크 | 실측 정확도(수식 3종) |
| --- | --- | --- | --- | --- |
| `applemodel` (**기본**) | Apple Intelligence 켜짐 (macOS 27) | 1.3~3.0초 | 없음 | **3/3** |
| `openai` | API 키 | 2~4초 | 있음 | 미측정 (키 없음) |
| `codex` | `codex` CLI 로그인 | 6~8초 | 있음 | **3/3** |

기본값은 `applemodel`(기기 안에서만 도는 Apple Intelligence 모델)입니다. `openai`/`codex` 는 **설정에서 직접 선택할 때만** 호출되는 외부 AI 입니다.

## Apple Intelligence가 꺼져 있을 때

기본 엔진이 온디바이스 모델 하나라, 꺼져 있으면 앱이 인식하지 못합니다. 그때는 메뉴 막대에 `⚠️ Apple Intelligence를 켜야 인식됩니다 — 설정 열기` 항목이 뜨고 설정 창도 같은 안내로 바뀝니다(`SystemLanguageModel.default.isAvailable` 로 판단).

## CLI

앱 번들 안의 실행 파일이 그대로 CLI 로 동작합니다(테스트·자동화용). 전체 목록은 `--help`.

    LaTeXSnip --recognize formula.png --copy        # 파일 → LaTeX → 클립보드
    LaTeXSnip --simulate-snip screen.png --rect 300,190,900,280 --scale 2 --copy
    LaTeXSnip --render out.png --latex "\frac{1}{2}"   # 미리보기 렌더러로 PNG
    LaTeXSnip --update-check [--json] | --update-apply
    LaTeXSnip --permission | --selftest | --version | --help
    LaTeXSnip --backend applemodel|openai|codex --prompt "..."
    LaTeXSnip --recognize f.png --no-fix --no-verify --scale 1     # 이 실행에서만 보정/교차확인/배율 변경
    LaTeXSnip --ink-stats f.png | --bold-stats | --accent-stats | --upright-stats | --radical-stats | --style-stats
    LaTeXSnip --demo-menu --snapshot m.png | --demo-settings [--advanced] --snapshot s.png | --demo-ui

`--recognize` 는 `verify=same|diff|off`, `tail=flipped<n>|none`, `note=`, `raw=`, `prose=` 를 stderr 로 알려줍니다.

## 인식 동작 — 무엇을 얼마나 고치나

| 동작 | 하는 일 | 실측 (전 → 후) |
|---|---|---|
| 빈 크롭 게이트 | 잉크 0.1% 미만이면 모델 호출 안 함 | 빈 크롭 0.000~0.05% vs 수식 2.8~11.7% |
| 2배 확대 | 모델에 보내는 픽셀만 2배 | paper 67/80 → **75/80** |
| 교차 확인 | 뒤집은 이미지 2차 읽기와 비교 | 불일치 7/40, 그중 첫 읽기 오답 5/7, +0.24 s |
| 중첩 분수 재조립 | 막대 찾아 위/아래 재읽기 | 없는 등식 지어내던 실패 제거 |
| 위첨자 재읽기 | 본문 위 잉크 블록을 3·4·5배로 | 중첩 첨자 9/12 → **10/12** |
| 굵은 글씨 복구 | 획 두께 + 대소문자 판정 | 64/100 → **94/100** |
| 악센트 확인·복원 | 주장한 악센트를 그림과 대조 | bold-accent 2/10 → **8/10** |
| 직립 복구 | 글자 기울기로 미분 `d` 의 `\mathrm` | roman-diff 3/5 → **5/5** |
| 근호 범위 교정 | 막대 아래만 잘라 재인식 | 16/20 → **20/20** |
| 스타일 복구 | 글리프 격자 + 원형 260개로 `\mathcal`/`\mathbb` | `\mathcal{C}` 4/12 → **5/5** |
| 워밍업 | 시작할 때 모델 1회 예열 | 첫 캡처 2.4 s → **1.3 s** |

각 동작의 조건·안전장치·전체 표는 **[docs/reference.md](docs/reference.md)** 에 있습니다. 실패 유형 벤치(40케이스 × 4조건)는 **153/160**(paper 40 · small 40 · large 35 · dark 38).

## 서명 없이 동작하는 이유

| 요소 | 상태 |
| --- | --- |
| 코드 서명 | Apple Development 인증서 자동 사용, 없으면 ad-hoc |
| 공증 | 없음 (`spctl` 은 거부 — 정상) |
| quarantine | 번들에 없음 → Gatekeeper 검사 대상 아님 |
| 설치 경로 | `/Applications/LaTeXSnip.app` |

ad-hoc 서명은 designated requirement 가 `cdhash` 라 **리빌드마다 화면 기록 권한이 초기화**되고 설정에는 옛 항목이 켜진 채로 남습니다. 인증서 서명으로 바꾸면 requirement 가 고정됩니다. 한 번만 정리하면 됩니다:

1. 설정 ▸ **고급** ▸ **권한 초기화**
2. 시스템 설정 > 개인정보 보호 및 보안 > 화면 기록 에서 LaTeXSnip ON
3. 메뉴 ▸ **다시 시작** (권한은 실행 중인 프로세스에 즉시 반영되지 않습니다)

배경 설명과 `--permission` 진단은 **[docs/reference.md](docs/reference.md#서명-없이-동작하는-이유-중요)**.

## 구조

<details>
<summary>파일 목록 (Sources 49 · 테스트 25 · scripts 17)</summary>

    Sources/LaTeXSnip/        49개 파일
      main.swift              CLI 진입점 + 앱 부트스트랩 + --help
      AppBootstrap.swift      메뉴 막대 아이콘, 메뉴 상태 모델, 권한 안내
      Brand.swift             자체 UI 토큰(색·타이포·패널·아이콘) + 카드/구분선
      BrandControls.swift     커스텀 컨트롤(토글·세그먼트·필드·팝업·버튼·키캡)
      StatusMenu.swift        자체 드롭다운 패널(행·호버·키보드·서브패널)
      SelectionOverlay.swift  화면별 오버레이 창 + 2-click 러버밴드
      SelectionActionBar.swift ✅ 변환 / 🔄 다시 선택 / ❌ 취소 바
      PreviewPanel.swift      복사 후 렌더 미리보기 패널
      SnipController.swift    한 번의 캡처 오케스트레이션 + HUD
      SnipPipeline.swift      크롭→인식 공용 경로 (앱과 --simulate-snip 이 같은 코드)
      Geometry.swift          포인트↔픽셀 변환 (순수 함수, 테스트 대상)
      Capture.swift           ScreenCaptureKit 캡처, PNG 인코딩/크롭
      Clipboard.swift         일반 페이스트보드 쓰기를 한 곳에서 (되읽어 확인)
      HotKey.swift            Carbon 전역 단축키
      HUD.swift               상태 버블
      Recognizer.swift        applemodel / openai / codex 백엔드
      AppleModelStatus.swift  Apple Intelligence 가용성 판정 + 안내 문구
      AsyncDeadline.swift     모델 호출 데드라인
      Warmup.swift            시작할 때 모델 미리 데우기
      LatexSanitizer.swift    모델 출력 정리 + 유니코드 폴백 (순수 함수)
      Settings.swift          UserDefaults 설정 + CLI 오버라이드
      SettingsWindow.swift    설정 창(자체 크롬 + 카드 레이아웃) + 단축키 레코더
      RecognitionDemos.swift  설정 창 예시 카드의 실측값
      MorphFormulaView.swift  두 판독 사이를 제자리에서 바꾸는 모프 뷰
      FirstRunGuideWindow.swift 첫 실행 안내(비모달 창)
      PermissionDragPanel.swift 화면 기록 권한을 켤 때 시스템 설정 옆 도우미 창
      Diagnostics.swift       cdhash/designated requirement 진단
      Log.swift               ~/Library/Logs/LaTeXSnip.log 파일 로거
      SelfTest.swift          --selftest
      ImageInk.swift          잉크 비율·이진화 극성 (빈 크롭 게이트)
      BoldInk.swift           글리프별 획 두께 측정
      BoldWrap.swift          획 두께로 \mathbf 복구 + 대소문자 판정
      UprightInk.swift        글자 기울기로 미분 d 의 \mathrm 복구
      AccentInk.swift         읽기가 주장한 악센트를 그림과 대조
      AccentAdd.swift         그림에만 있는 악센트를 되살림
      DelimiterInk.swift      그림에 없는 세로 막대(\left|…\right|) 제거
      RadicalDetector.swift   근호 막대 탐지
      RadicalFixer.swift      두 인식을 경계 기준으로 비교해 근호 범위 교정
      FractionRemedy.swift    중첩 분수 재조립
      ScriptTail.swift        첨자 재읽기 (중첩 위첨자 복구 · 꼬리 방향 교정)
      ReadAgreement.swift     반전 이미지 2차 읽기 비교
      StyleRepair.swift       읽기에서 잃은 \mathcal · \mathbb 스타일 복원
      GlyphStyle.swift        글리프 잉크 격자 + 스타일 원형 260개(26KB)
      MiniLatex.swift         미니 LaTeX 파서 (frac/sqrt/script/matrix/기호)
      MiniLatexRenderer.swift 미니 LaTeX → CGImage 레이아웃/렌더
      Updater.swift           릴리스 피드 조회 + 다섯 state 판정 (Updater, UpdateMath)
      ReleaseFeed.swift       릴리스 버전 파싱 + API/Atom 피드
      ReleaseInstaller.swift  zip 내려받기 → 서명·버전·체크섬 검증 → 번들 교체
      UpdateScheduler.swift   주기 확인 타이머 + 자동 업데이트 정책
    Tests/LaTeXSnipTests/     25개 파일 · 223개 테스트 (2개는 로컬 코퍼스 PNG 가 있을 때만)
    scripts/                  build-app.sh, install.sh, release.sh, regress.sh + regress.py + regress-baseline.json,
                              cask-verify.sh, make-icon.sh, make-icon.swift, make-demo-gif.swift,
                              extract-equations.swift, formula-benchmark.py, frac-benchmark.py,
                              script-benchmark.py, style-benchmark.py, sqrt-benchmark.py, glyph-style-train.py
    packaging/                cask 템플릿
    docs/                     reference.md · reference.en.md (세부 문서), images/ (스크린샷)

</details>

## 개발

    /usr/bin/xcrun swift test       # 223개
    ./scripts/build-app.sh && ./scripts/install.sh
    ./scripts/release.sh 0.1.0      # 태그 + zip + gh release
    ./scripts/regress.sh [--update] # 회귀 게이트(설치본으로 고정 코퍼스 실행)
    LaTeXSnip --update-check        # 설치본 vs 최신 릴리스

## 한계

- 그림 보정으로도 다 안 됩니다: `\vec` 는 다크·18pt 에서 **0/5**(화살표가 글자와 붙음), 18pt 는 35/40(악센트가 둘 이상인 식), `c^2`→`C^2` 같은 대소문자 혼동은 모델 오독으로 남습니다.
- macOS 14+ (ScreenCaptureKit `SCScreenshotManager`). macOS 26/27 에서 개발·검증했습니다.
- 화면 기록 권한은 사용자가 직접 켜야 하고, 외부 AI 를 고르지 않는 한 수식 이미지는 기기 밖으로 나가지 않습니다.
- Developer ID 가 없어 `spctl --assess` 는 실패합니다(정상). 미리보기는 TeX 가 아니라 미니 LaTeX 렌더러라 정확한 조판이 아닙니다.

자세한 실패 유형과 측정 근거는 **[docs/reference.md](docs/reference.md#아직-안-되는-것-측정-근거)**.

## 라이선스

MIT — [LICENSE](LICENSE).
