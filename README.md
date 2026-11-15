# LaTeXSnip

화면에 있는 수식을 **단축키 → 2번 클릭 → LaTeX 클립보드 복사**로 옮기는 macOS 메뉴 막대 앱입니다.
Developer ID 서명, 공증(notarization), DMG 없이도 설치·실행됩니다.

    ⌃⌥⌘L  →  화면이 얼어붙음  →  첫 클릭(시작점) + 둘째 클릭(끝점)  →  LaTeX가 클립보드에

## 동작 방식

1. **단축키**: Carbon `RegisterEventHotKey`. 접근성(Accessibility) 권한이 필요 없습니다.
2. **캡처**: ScreenCaptureKit `SCScreenshotManager` 로 모든 디스플레이를 네이티브 해상도로 캡처합니다.
   캡처가 먼저 끝난 뒤 그 스크린샷을 배경으로 선택 오버레이를 띄우므로, 선택 중에 화면이 바뀌어도 결과가 어긋나지 않습니다.
3. **선택**: 첫 클릭이 한쪽 모서리, 두 번째 클릭이 반대쪽 모서리입니다(드래그 선택도 동작). `Esc` 로 취소.
   클릭 좌표(포인트) → 캡처 픽셀 좌표 변환은 `CropGeometry` 가 담당하고 단위 테스트로 고정되어 있습니다.
4. **인식**: 크롭한 PNG에서 LaTeX 한 줄을 뽑습니다. 기본값은 **Apple Vision(온디바이스)** — 네트워크로 아무것도 보내지 않습니다. 정확도가 필요할 때만 설정에서 온디바이스 모델/외부 AI를 직접 고릅니다.
5. **복사**: `LatexSanitizer` 가 코드펜스·`$$`·`\documentclass` 같은 포장을 벗겨내고 `NSPasteboard` 에 넣습니다.

## 설치

### A. 이 저장소에서 직접 빌드 (가장 확실)

    ./scripts/build-app.sh          # dist/LaTeXSnip.app + dist/LaTeXSnip-0.1.0.zip + cask
    ./scripts/install.sh            # /Applications 설치 + quarantine 제거 + 실행

`build-app.sh` 는 ad-hoc 서명(`codesign -s -`)까지만 합니다. 공증은 하지 않습니다.

### B. zip 배포

`dist/LaTeXSnip-0.1.0.zip` 을 받은 사람은:

    unzip LaTeXSnip-0.1.0.zip -d /Applications
    xattr -dr com.apple.quarantine /Applications/LaTeXSnip.app
    open /Applications/LaTeXSnip.app

### C. Homebrew cask (권장: 지인 배포)

`./scripts/build-app.sh` 가 만든 `dist/latexsnip.rb` 를 tap 저장소의 `Casks/` 에 넣고 릴리스 zip을 올리면:

    brew install --cask suho-han/tap/latexsnip

Homebrew는 `curl` 로 받아서 설치하므로 **quarantine 속성이 붙지 않습니다**. Gatekeeper는 quarantine이 붙은 앱만 검사하므로, 이 경로로 설치하면 서명이 없어도 그냥 실행됩니다.

## 서명 없이 동작하는 이유 (중요)

| 요소 | 상태 |
| --- | --- |
| 코드 서명 | ad-hoc(`Signature=adhoc`). Developer ID 없음 |
| 공증 | 없음 (`spctl` 은 당연히 거부) |
| quarantine | 번들에 없음 → Gatekeeper 검사 대상 아님 |
| 설치 경로 | `/Applications/LaTeXSnip.app` |

다만 **화면 기록 권한(TCC)** 은 별개입니다. macOS는 권한을 앱의 코드 요구사항(cdhash)에 묶어 기억하므로:

- 최초 1회: 시스템 설정 > 개인정보 보호 및 보안 > 화면 기록 에서 LaTeXSnip을 켜고 **앱을 재실행**해야 합니다.
- `scripts/build-app.sh` 로 다시 빌드하면 바이너리가 바뀌어 권한이 풀립니다. 그때는 다시 켜면 됩니다.
- 권한을 초기화하려면: `tccutil reset ScreenCapture dev.suhohan.LaTeXSnip`

## AI 없는 빌드 (선택)

AI 백엔드를 **바이너리에서 완전히 제외**한 변형을 만들 수 있습니다. 네트워크로 나가는 코드 경로가 아예 없습니다.

    LATEXSNIP_NO_AI=1 ./scripts/build-app.sh
    # → dist/LaTeXSnip-0.1.0-noai.zip, Info.plist LaTeXSnipAIFree=true

- 사용 가능한 엔진: `vision` 하나뿐 (`--backends`로 확인). `--backend codex` 같은 요청은 조용히 `vision`으로 떨어집니다.
- 설정 창의 AI 항목도 함께 사라집니다.
- 컴파일 플래그는 `-DLATEXSNIP_NO_AI` 하나이고, `codex`/`openai`/`applemodel` 구현과 `FoundationModels` import가 모두 `#if`로 빠집니다.

정확도는 정직하게 낮습니다. Apple Vision은 텍스트 OCR이라 `∫`, `∂`, 분수선, 행렬 괄호를 거의 읽지 못합니다.
실측: 복잡한 수식 3종 → **0/3**, 단순한 `E = mc^2`·`x^2 + y^2 = r^2`·`α + β = γ` → 지수 누락·오독으로 **0/3**.
즉 AI 없는 빌드는 **"네트워크를 절대 쓰지 않는다"는 보장**을 위한 것이고, 정확도를 위한 선택지가 아닙니다.
오프라인 정확도가 필요하면 `applemodel`(기기 내 Apple Intelligence 모델, 전송 없음)이 현실적인 답입니다.

## 사용

메뉴 막대의 `∫` 아이콘에서:

- **수식 캡처** — 단축키와 같은 동작
- **최근 변환** — 지난 결과 다시 복사
- **설정…** — 인식 엔진 / codex 경로 / 모델 / API 키 / **단축키 다시 지정** / 프롬프트
- **화면 기록 권한 요청…**, **로그 열기**

첫 클릭 뒤에는 노란 십자 안내선이, 영역이 잡히면 크기 배지가 표시됩니다. 에러는 화면 하단 HUD와 `~/Library/Logs/LaTeXSnip.log` 에 남습니다.

## 인식 엔진

| 백엔드 | 준비물 | 실측 지연 | 네트워크 | 실측 정확도(수식 3종) |
| --- | --- | --- | --- | --- |
| `vision` (**기본**) | 없음 | 0.1초 | 없음 | **0/3** — 분수·적분·행렬을 못 읽습니다 |
| `applemodel` | Apple Intelligence 켜짐 (macOS 27) | 1.3~3.0초 | 없음 | **3/3** |
| `openai` | API 키 | 2~4초 | 있음 | 미측정 (키 없음) |
| `codex` | `codex` CLI 로그인 | 6~8초 | 있음 | **3/3** |

기본값은 온디바이스 `vision`입니다. 외부 AI(`openai`, `codex`)는 **설정에서 직접 선택할 때만** 호출되고, `applemodel`은 기기 안에서만 도는 Apple Intelligence 모델입니다.

`codex` 백엔드는 `codex exec --skip-git-repo-check --ephemeral -C <tmp> -s read-only -i <png> -o <out> -` 를 호출합니다(에이전트 도구 실행 없이 이미지→텍스트만).

## CLI

앱 번들 안의 실행 파일이 그대로 CLI로 동작합니다(테스트·자동화용):

    LaTeXSnip --recognize formula.png --copy        # 파일 → LaTeX → 클립보드
    LaTeXSnip --simulate-snip screen.png --rect 300,190,900,280 --scale 2 --copy
    LaTeXSnip --compose-screen formula.png out.png --canvas 2880x1800 --place 640,420
    LaTeXSnip --capture screen.png [--display <id>]
    LaTeXSnip --demo-overlay formula.png --timeout 3
    LaTeXSnip --permission | --selftest | --version | --help
    LaTeXSnip --backend vision|applemodel|openai|codex --prompt "..."
    LaTeXSnip --backends                            # 이 빌드가 제공하는 엔진 목록

`--simulate-snip` 은 앱과 **같은** `SnipPipeline` (크롭 → 인식 → 정리)을 타므로, 화면 기록 권한 없이도 파이프라인 전체를 검증할 수 있습니다.

## 구조

    Sources/LaTeXSnip/
      main.swift              CLI 진입점 + 앱 부트스트랩
      AppBootstrap.swift      메뉴 막대 아이콘, 메뉴, 권한 안내
      SelectionOverlay.swift  화면별 오버레이 창 + 2-click 러버밴드
      Geometry.swift          포인트↔픽셀 변환 (순수 함수, 테스트 대상)
      Capture.swift           ScreenCaptureKit 캡처, PNG 인코딩/크롭
      SnipPipeline.swift      크롭→인식 공용 경로
      SnipController.swift    상태 오케스트레이션 + HUD
      Recognizer.swift        vision / applemodel / openai / codex 백엔드
      TextFormula.swift       OCR 단어 + 글자 위치 → LaTeX (AI 없는 경로)
      LatexSanitizer.swift    모델 출력 정리 + 유니코드 폴백 (순수 함수)
      Settings.swift          UserDefaults 설정
      HotKey.swift            Carbon 전역 단축키
      HUD.swift               상태 버블
      SettingsWindow.swift    설정 창 + 단축키 레코더
      SelfTest.swift          --selftest
    Tests/LaTeXSnipTests/     30개 단위 테스트 (기하/정리/클립보드/설정/오버레이 렌더/텍스트 수식)
    scripts/                  build-app.sh, install.sh, make-icon.sh
    packaging/                cask 템플릿

## 개발

    /usr/bin/xcrun swift build -c release
    /usr/bin/xcrun swift test
    ./scripts/build-app.sh
    ./scripts/install.sh

## 한계

- macOS 14+ (ScreenCaptureKit `SCScreenshotManager` 요구). macOS 26/27에서 개발·검증했습니다.
- 화면 기록 권한은 사용자가 직접 켜야 합니다. 앱이 대신 켤 수 없습니다.
- 기본 `vision` 백엔드는 실제 논문 수식을 거의 옮기지 못합니다(측정 0/3). 오프라인 정확도는 `applemodel`, 최고 정확도는 `codex`.
- 수식 이미지·프롬프트는 선택한 백엔드(OpenAI/Codex)로 전송됩니다. 오프라인만 쓰려면 `vision` (정확도 낮음).
- Developer ID가 없으므로 `spctl --assess` 는 실패합니다. 이는 정상이며 quarantine이 없는 설치 경로(Homebrew/스크립트)에서는 실행에 영향이 없습니다.

## 라이선스

MIT.
