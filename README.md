# LaTeXSnip

<https://github.com/suho-han/latex-snip> · [English README](README.en.md)

화면에 있는 수식을 **단축키 → 2번 클릭 → LaTeX 클립보드 복사**로 옮기는 macOS 메뉴 막대 앱입니다.
Developer ID 서명, 공증(notarization), DMG 없이도 설치·실행됩니다.

    ⌘⇧X  →  화면이 얼어붙음  →  첫 클릭(시작점) + 둘째 클릭(끝점)  →  LaTeX가 클립보드에

## 화면

이미지는 **앱 자신의 데모 모드**(`--demo-menu` · `--demo-settings` · `--demo-ui` · `--demo-first-run` 의 `--snapshot`)로 같은 뷰를 PNG 로 저장한 것입니다 — 화면 기록 권한 없이 찍히고, 앱이 실제로 그리는 그대로입니다. 설정 창 푸터의 빨간 `화면 기록 꺼짐` 은 스냅샷을 만든 프로세스에 권한이 없어서이고, 설치본에서 권한을 켜면 초록 `화면 기록 허용됨` 으로 바뀝니다.

<img src="docs/images/menu.png" width="240" alt="메뉴 막대 패널">

**메뉴 막대 패널**(`∫`) — 수식 캡처 · 마지막 결과 복사/미리보기 · 최근 변환 · 업데이트 확인 · 설정. NSMenu 가 아니라 앱이 직접 그린 패널입니다.

<img src="docs/images/action-bar.png" width="420" alt="선택 후 액션 바">

**선택 후 액션 바** — 두 번 클릭으로 영역을 잡으면 `✅ 변환 ⏎` · `🔄 다시 선택 R` · `❌ 취소 Esc` 가 뜹니다.

<img src="docs/images/preview.png" width="360" alt="복사 후 미리보기">

**복사 후 미리보기** — 결과를 미니 LaTeX 렌더러로 그려 보여 주고, 배지가 실제 클립보드 상태를 말해 줍니다(`다시 복사` = ⌘C).

<img src="docs/images/settings.png" width="520" alt="설정 창">

**설정 창** — 기본 화면은 세 묶음입니다: 인식 엔진 · 단축키 · 업데이트.

<img src="docs/images/settings-advanced.png" width="520" alt="설정 창 고급 ▸ 인식 동작">

**설정 ▸ 고급 ▸ 인식 동작** — 동작마다 입력(실제 논문 크롭)·출력(모델이 돌려준 결과) 예시 카드가 붙어 있고, 2.6초마다 `지금`(그 동작으로 읽은 결과)과 `빼면`(그 동작 없이 읽은 결과)을 오갑니다.

<img src="docs/images/first-run.png" width="420" alt="첫 실행 안내">

**첫 실행 안내** — 처음 한 번만 뜨는 비모달 창입니다(단축키 · 엔진 · 권한 상태).

## 동작 방식

1. **단축키**: Carbon `RegisterEventHotKey`. 접근성(Accessibility) 권한이 필요 없습니다.
2. **캡처**: ScreenCaptureKit `SCScreenshotManager` 로 모든 디스플레이를 네이티브 해상도로 캡처합니다.
   캡처가 먼저 끝난 뒤 그 스크린샷을 배경으로 선택 오버레이를 띄우므로, 선택 중에 화면이 바뀌어도 결과가 어긋나지 않습니다.
3. **선택**: 화면 위쪽에 지금 무엇을 하면 되는지 한 줄로 안내합니다("수식이 보이는 부분을 두 번 클릭해서 선택하세요 · Esc 취소"). 첫 클릭이 한쪽 모서리, 두 번째 클릭이 반대쪽 모서리입니다(드래그 선택도 동작). 첫 클릭 뒤에는 "한 번 더 클릭해 확정"으로 바뀝니다. `Esc` 로 취소.
   클릭 좌표(포인트) → 캡처 픽셀 좌표 변환은 `CropGeometry` 가 담당하고 단위 테스트로 고정되어 있습니다.
4. **인식**: 크롭한 PNG에서 LaTeX 한 줄을 뽑습니다. 기본값은 **Apple 온디바이스 모델**(FoundationModels, 기기 안에서만 실행) — 네트워크로 아무것도 보내지 않습니다. 최고 정확도가 필요할 때만 `codex`/`openai`를 직접 고르고, 그때만 이미지가 네트워크로 나갑니다.
5. **확인/재촬영**: 선택이 끝나면 그 아래에 `✅ 변환 ⏎` / `🔄 다시 선택 R` / `❌ 취소 Esc` 바가 뜹니다 (Enter / R / Esc). 버튼 글자는 어두운 HUD 배경 위에 흰색으로 그려지므로 어떤 배경화면에서도 읽힙니다.
6. **복사**: `LatexSanitizer` 가 코드펜스·`$`·`\documentclass` 같은 포장을 벗겨내고 `NSPasteboard` 에 넣습니다.
7. **확인**: 복사 직후 결과 LaTeX를 미니 LaTeX 렌더러로 그린 이미지를 띄웁니다. 배지가 실제 클립보드 상태를 말해 주고(`✅ 클립보드에 복사됨` / `⚠️ 복사하지 못했습니다`), **다시 복사** 버튼(또는 ⌘C)으로 같은 값을 다시 쓸 수 있습니다. 포인터를 올려 두면 읽는 동안 자동으로 닫히지 않습니다(기본 10초).

## 설치

### A. 이 저장소에서 직접 빌드 (가장 확실)

    ./scripts/build-app.sh          # dist/LaTeXSnip.app + dist/LaTeXSnip-0.1.0.zip + cask
    ./scripts/install.sh            # /Applications 설치 + quarantine 제거 + 실행

`build-app.sh` 는 키체인의 Apple Development 인증서로 서명하고, 없으면 ad-hoc(`codesign -s -`)으로 떨어집니다. 공증은 하지 않습니다.

### B. 공개 릴리스에서 받기

https://github.com/suho-han/latex-snip/releases/latest 에서 `LaTeXSnip-<버전>.zip` 을 받은 뒤:

    unzip LaTeXSnip-0.1.0.zip -d /Applications
    xattr -dr com.apple.quarantine /Applications/LaTeXSnip.app
    open /Applications/LaTeXSnip.app

릴리스에서 설치한 앱은 **자동으로 새 릴리스를 따라간다**(위 "릴리스와 자동 업데이트"). 체크아웃에서 직접 빌드한 앱은 릴리스 빌드가 아니므로 자동 업데이트 대신 `./scripts/install.sh` 로 직접 재설치한다.

### C. Homebrew cask (권장: 지인 배포)

`./scripts/build-app.sh` 가 만든 `dist/latexsnip.rb` 를 tap 저장소의 `Casks/` 에 넣고 릴리스 zip을 올리면:

    brew install --cask suho-han/tap/latexsnip

Homebrew는 `curl` 로 받아서 설치하므로 **quarantine 속성이 붙지 않습니다**. Gatekeeper는 quarantine이 붙은 앱만 검사하므로, 이 경로로 설치하면 서명이 없어도 그냥 실행됩니다.

### D. 다른 Mac 에서 테스트 (git 클론)

저장소는 공개되어 있다: <https://github.com/suho-han/latex-snip>. 다른 Mac 에서는 클론해서 **그 기기에서 빌드**한다.

    git clone https://github.com/suho-han/latex-snip.git ~/Projects/latex-snip
    cd ~/Projects/latex-snip
    ./scripts/build-app.sh
    ./scripts/install.sh

인터넷 없이 이 Mac 안에서만 돌리려면 로컬 bare 저장소를 원격으로 써도 된다.

    # 원본 체크아웃이 있는 Mac 에서
    git init --bare ~/git/latex-snip.git
    git remote add mirror ~/git/latex-snip.git
    git push -u mirror main

    # 다른 Mac 에서 (tailscale 주소는 tailscale status 로 확인)
    git clone ssh://<user>@<이 Mac 의 tailscale IP>/Users/<user>/git/latex-snip.git ~/Projects/latex-snip

그 기기에 필요한 것: macOS 14+ 와 Swift 툴체인(`xcode-select --install` 또는 Xcode), 그리고 기본 엔진(Apple 온디바이스 모델)을 쓰려면 Apple Intelligence 가 켜진 기기. 실측: MacBook Air(macOS 27.2, Apple Development 인증서)와 Mac mini M4(macOS 27.2, CommandLineTools 만) 둘 다 같은 클론으로 빌드·설치되고 앱이 실행된다(빌드 29초).

서명 인증서가 없는 기기에서는 ad-hoc 서명이 되고, 그 경우 **다시 빌드할 때마다 화면 기록 권한을 새로 켜야 한다**(위 "화면 기록 권한" 절). 인증서를 그 기기에도 넣으면 이 문제는 사라진다.

## 릴리스와 자동 업데이트

앱은 **릴리스만** 따라간다. 개발 체크아웃에서 빌드한 앱은 스스로를 갈아입지 않는다 — 개발 중에는 `./scripts/install.sh` 로 직접 재설치한다.

    LaTeXSnip --update-check                 # 지금 확인 (사람용)
    LaTeXSnip --update-check --json          # 기계용: state/latestTag/asset/assetDigest/feedSource …
    LaTeXSnip --update-apply                 # 내려받기 → 서명·버전·체크섬 검증 → /Applications 교체 → 재실행
    LaTeXSnip --update-check --release-feed http://127.0.0.1:28471/latest.json   # 피드 바꿔 보기(테스트)
    LaTeXSnip --update-check --release-feed https://github.com/suho-han/latex-snip/releases.atom   # Atom 경로만으로 확인

`--update-check` 는 다섯 가지로만 답한다.

| state | 뜻 | 자동 설치 |
|---|---|---|
| `up-to-date` | 설치본이 최신 릴리스 | – |
| `available` | 더 새 릴리스가 있고 설치 파일(zip)이 있음 | 한다 |
| `development` | 릴리스 태그 없이 체크아웃에서 빌드함 | 하지 않는다 |
| `blocked` | 새 릴리스지만 zip 자산이 없음 | 하지 않는다 |
| `failed` | 피드를 읽지 못함(비공개·없음·네트워크) | 하지 않는다 |

동작 규칙:

- **확인은 기본 켜짐, 6시간 간격**(앱을 켜고 20초 뒤 첫 확인). `https://api.github.com/repos/suho-han/latex-snip/releases/latest` 한 번을 **익명으로** 읽는다 — 앱은 GitHub 토큰을 저장하지 않는다. 그래서 저장소가 공개여야 하고, 비공개면 `failed`("릴리스가 없거나 저장소가 비공개입니다")로 정직하게 끝난다.
- **API 가 막으면 Atom 피드로 한 번 더 묻는다.** GitHub 의 익명 API 는 **시간당 60회/IP** 라, 확인이 잦거나 같은 주소를 쓰는 사람이 많으면 `403` 이 온다. 그때는 웹 프런트가 주는 `https://github.com/suho-han/latex-snip/releases.atom`(API 한도 밖)으로 다시 확인한다. Atom 은 파일 목록을 주지 않으므로 자산 경로는 릴리스 규칙(`releases/download/<태그>/LaTeXSnip-<버전>.zip`)으로 만들고, **체크섬은 함께 올리는 `…zip.sha256` 자산**으로 검증한다. `--update-check --json` 의 `feedSource` 가 `api`/`atom` 중 무엇이 답했는지 알려 준다.
- **적용은 기본 켜짐.** 새 릴리스가 있으면 zip 을 임시 폴더에 받아 ① `CFBundleIdentifier` ② `CFBundleShortVersionString` ③ 릴리스가 밝힌 `sha256` 체크섬 ④ `codesign --verify --deep --strict` ⑤ 서명 팀(`XFC9GKL27H`) 을 확인한 뒤에만 `/Applications/LaTeXSnip.app` 을 교체하고 다시 실행한다. 하나라도 어긋나면 아무것도 바꾸지 않고 로그에 이유를 남긴다. 설정 창에서 끌 수 있고, 캡처가 진행 중이면 미룬다.
- **받은 파일이 체크섬과 다르면 설치하지 않는다.** 같은 번호로 릴리스를 다시 올리면 GitHub 의 배포 캐시가 몇 분 동안 이전 zip 을 내려 주기도 한다. 그때는 "내려받은 파일이 릴리스 체크섬과 다릅니다"로 멈추고 다음 확인에서 다시 시도한다(이전 파일이 설치되는 일은 없다).
- **교체가 실제로 됐는지는 다음 실행에서 확인한다.** 교체 직전에 받은 자산의 체크섬을 `updatePendingDigest` 로 적어 두고, 다시 실행됐을 때 빌드 도장이 바뀌었으면 `updateInstalledDigest` 로 확정한다. 도장이 그대로면 교체가 실패한 것이므로 기록을 버리고 다음 확인에서 같은 릴리스를 다시 제안한다.
- **답을 못 받은 확인은 10분 뒤 다시 한다**(연속 실패마다 20·30…분, 최대 1시간). 릴리스 교체 중의 404, 저장소 일시 장애, GitHub 익명 API 한도(시간당 60회) 같은 일시 오류로 6시간을 그냥 기다리지 않는다.
- **같은 버전의 새 빌드도 알아본다.** 설치한 자산의 체크섬을 알고 있으면 그것으로, 모르면 설치본 빌드 시각(`CFBundleVersion`, `yyyyMMddHHmm`)과 릴리스 게시 시각을 비교한다(90초 여유). 그래서 같은 zip 을 다시 내려 주는 캐시 상태에서는 재설치를 반복하지 않는다.
- **개발 빌드는 절대 교체되지 않는다.** `scripts/build-app.sh` 는 HEAD 가 정확히 `v*` 태그 위에 있을 때만 `Info.plist` 의 `LaTeXSnipReleaseTag` 를 채운다. 태그가 없으면 `development` 로 보고하고 자동 설치는 물론 `--update-apply` 도 거부한다.
- 설치본은 자기를 빌드한 커밋(`LaTeXSnipSourceCommit`)과 릴리스 태그(`LaTeXSnipReleaseTag`)를 들고 있다. `--update-check` 가 둘 다 보여 준다.
- 로그: `~/Library/Logs/LaTeXSnip.log` 에 `update: check state=… current=… latest=… canApply=…` 한 줄과 교체 스크립트 경로가 남는다. 설정 ▸ **고급** ▸ **로그 열기** 로 연다.
- 메뉴 막대: 새 릴리스가 있으면 "업데이트 설치 — 새 버전 0.2.0 이 있습니다" 항목이 생긴다. 없으면 "업데이트 확인" 에 마지막 결과가 붙는다.

### 릴리스 만들기

    ./scripts/release.sh 0.2.0 --dry-run   # 무엇을 할지 먼저 확인
    ./scripts/release.sh 0.2.0             # 버전 커밋 → 빌드·서명 → zip → 태그 → gh release create

릴리스는 **① 버전이 올라간 커밋 ② 그 커밋에 붙은 `v<버전>` 태그 ③ `LaTeXSnip-<버전>.zip` 자산** 세 가지가 함께 있어야 성립한다. 스크립트가 셋을 한 번에 만든다(main 이 아니거나 커밋 안 한 수정이 있으면 시작하지 않는다). Homebrew cask 는 같은 zip 을 가리키므로 `packaging/latexsnip.rb.template` 의 `version`/`sha256` 만 갱신하면 된다.

### 같은 번호로 계속 갱신하기 (지금 쓰는 방식)

이 앱은 아직 0.1.0 이다. 버전을 올리지 않고 **같은 번호의 릴리스를 계속 다시 올려** 개발한다.

    ./scripts/release.sh 0.1.0      # 태그를 지금 HEAD 로 옮기고 릴리스·자산을 다시 올린다

- 이미 `v0.1.0` 릴리스가 있으면 스크립트가 **같은 번호로 다시 올린다** — 기존 릴리스와 태그를 지우고 지금 커밋에 태그를 다시 붙여 자산을 새로 만든다(`REPLACE=1`).
- 설치본은 버전이 같아도 자산 체크섬(또는 빌드 시각)이 다르면 "새 빌드"로 보고 스스로 갱신한다.
- **주의: 릴리스한 뒤에 커밋이 더 쌓이면 체크아웃 빌드는 개발 빌드가 된다.** HEAD 가 `v0.1.0` 태그 위에 있지 않으면 자동 업데이트 대상이 아니다(개발 빌드는 절대 교체하지 않는다). 다시 릴리스에 올리려면 `./scripts/release.sh 0.1.0` 로 태그를 옮기거나, 그 빌드를 릴리스 빌드로 만들고 싶으면 `LATEXSNIP_RELEASE_TAG=v0.1.0 ./scripts/build-app.sh` 처럼 태그를 직접 준다.

## 서명 없이 동작하는 이유 (중요)

| 요소 | 상태 |
| --- | --- |
| 코드 서명 | `build-app.sh`가 키체인의 **Apple Development 인증서를 자동 사용**, 없으면 ad-hoc |
| 공증 | 없음 (`spctl`은 거부 — 정상) |
| quarantine | 번들에 없음 → Gatekeeper 검사 대상 아님 |
| 설치 경로 | `/Applications/LaTeXSnip.app` |

### 화면 기록 권한이 "켰는데도 계속 물어보는" 문제

ad-hoc 서명은 designated requirement가 `cdhash H"<바이너리 해시>"`입니다. 즉 **리빌드할 때마다 권한이 무효화**되고,
시스템 설정에는 예전 바이너리의 항목이 켜진 채로 남아 "켜져 있는데도 계속 묻는" 상태가 됩니다.

그래서 `build-app.sh`는 이제 인증서 서명을 우선 사용합니다. designated requirement가 바이너리 해시와 무관해집니다:

    designated => identifier "dev.suhohan.LaTeXSnip" and anchor apple generic and certificate leaf[subject.CN] = "Apple Development: ..."

정리 순서(한 번만):

1. 설정 ▸ **고급** ▸ **권한 초기화** — 예전 cdhash 항목까지 지우고 앱이 다시 뜹니다
2. 시스템 설정 > 개인정보 보호 및 보안 > 화면 기록 에서 LaTeXSnip 토글 ON
3. 메뉴 ▸ **다시 시작** — 권한은 실행 중인 프로세스에 즉시 반영되지 않습니다(권한이 꺼져 있을 때만 이 항목이 보입니다)

- 다른 인증서를 쓰려면: `LATEXSNIP_SIGN_IDENTITY="..." ./scripts/build-app.sh`
- 앱 자신의 신원으로 권한/서명 점검: `open -na /Applications/LaTeXSnip.app --args --permission`
- 로그: `~/Library/Logs/LaTeXSnip.log` launch 줄에 `cdhash`, `requirement`, `adhoc-pinned` 값이 남습니다

## 사용

메뉴 막대의 `∫` 아이콘을 누르면 **앱이 직접 그린 드롭다운 패널**이 열립니다(NSMenu 가 아니라 네이비 글래스 패널 + 민트 강조, 마우스 호버·↑↓·Enter·Esc 지원):

- **수식 캡처** — 단축키와 같은 동작
- **마지막 결과 복사 / 미리보기(⌘P)** — 방금 결과를 다시 쓰거나 렌더해서 보기
- **최근 변환** — 지난 결과 다시 복사
- **업데이트 확인** — 새 빌드가 있으면 같은 자리가 **업데이트 적용**으로 바뀝니다
- **설정(⌘,)**, **종료(⌘Q)** — 화면 기록 권한이 꺼져 있을 때만 "화면 기록 권한 켜기 / 다시 시작"이 함께 나옵니다

메뉴에는 사용자가 바로 쓸 항목만 둡니다. 개발용 항목(프롬프트, codex 경로·모델·Base URL, 업데이트 저장소·원격, 자동 적용, 로그·권한 초기화)은 설정 창 아래 **고급** 버튼을 눌렀을 때만 펼쳐집니다.

설정 창의 기본 화면은 세 묶음입니다: **인식 엔진**(엔진 선택, OpenAI 를 고를 때만 API 키) · **단축키** · **업데이트**(주기 확인, 확인 주기, 지금 확인). **인식 동작**(교차 확인, 2배 확대, 첨자 재읽기, 중첩 분수 재조립, 굵은 글씨 복구, 악센트 확인, 워밍업)은 끄고 켜는 스위치 없이 늘 켜져 있고 무엇을 하는지만 설명하므로, 기본 화면을 길게 만들지 않도록 **고급** 안에 접어 두었습니다 — **고급** 을 열면 맨 위 「인식 동작」, 그 아래 「개발자 설정」이 나옵니다.

**인식 동작마다 측정 예시 카드가 한 장씩 붙어 있습니다** (설정 창 **고급** 안). 일곱 동작은 모두 늘 켜져 있으므로 스위치는 두지 않았고, 카드는 그 동작이 실제로 무엇을 바꾸는지만 보여 줍니다. 카드는 **반으로 갈라** 왼쪽에 입력(실제 논문 crop, 없으면 입력 수식 렌더)을, 오른쪽에 **모델이 실제로 돌려준 결과**를 앱 미리보기와 같은 렌더러로 보여 줍니다. 그림 안 오른쪽 위에 `입력` · `출력` 이 적혀 있고, 카드 위 칩이 지금 어느 판독인지 알려 줍니다 — **`지금` = 그 동작으로 읽은 결과(초록 ✓), `빼면` = 같은 그림을 그 동작 없이 읽었을 때(빨간 ✕)**. 둘을 2.6초마다 오가며 차이를 보여 주고, 카드를 클릭하면 즉시 다시 재생합니다. 상태가 바뀌면 결과 수식 전체가 미끄러지는 게 아니라 **두 판독에서 같은 부분은 그대로 있고, 달라진 글자만 제자리에서 바뀝니다** — 빠진 `\forall` 은 아래첨자 자리에 나타나고, 굵어야 할 `x` 는 그 x 자리에서 굵어지며, 뒤따르는 글자는 새 폭에 맞는 자리로 밀립니다(32ms × 11단계, 2.6초마다 자동·클릭 시 재생). 예시값은 이 문서 각 절의 실측값이며 반복 횟수도 카드에 적혀 있습니다. 미리 데우기처럼 바뀌는 것이 수식이 아니라 속도인 항목은 애니메이션 없이 `첫 캡처 2.4 s → 1.3 s` 한 줄로만 보여 줍니다.

| 동작 | 빼면 (그 동작 없이) | 지금 |
|---|---|---|
| 읽기 전에 2배 확대 | `\sum_{\mathbf{j}, \mathbf{j}}` (작은 ∀j 를 잃음) | `\sum_{\forall j}` |
| 굵은 글씨 복구 | `Ax = λx` | `\mathbf{A}\mathbf{x} = \lambda\mathbf{x}` |
| 그림에 없는 악센트 제거 | `\hat{\mathbf{\dot{y}}}` | `\hat{\mathbf{y}}` |
| 시작할 때 모델 미리 데우기 | 첫 캡처 2.4 s | 첫 캡처 1.3 s |

모든 예시는 이 문서의 각 절에 적힌 실측값에서 가져왔습니다(반복 횟수 포함).

인식 프롬프트 기본값은 그대로 두는 것을 권장합니다. 온디바이스 모델은 프롬프트를 바꿔도 출력이 통계적으로 달라지지 않았고(4가지 변형 × 수식 4종 반복 측정), 실패처럼 보이는 대부분의 경우는 모델 출력이 아니라 미리보기 렌더러의 미지원 명령이었습니다.

첫 클릭 뒤에는 노란 십자 안내선이, 영역이 잡히면 크기 배지가 표시됩니다.

- **변환**(Enter): 변환 → 클립보드 복사 → 렌더 미리보기
- **다시 선택**(R): 방금 선택을 버리고 화면을 다시 캡처해 재선택
- **취소**(Esc): 아무것도 하지 않고 종료
- 미리보기 ▸ **다시 복사**(⌘C): 방금 복사한 값을 클립보드에 다시 씀
- 메뉴 ▸ **마지막 결과 미리보기**(⌘P): 방금 결과를 다시 렌더해서 보기
- 에러는 화면 하단 HUD와 `~/Library/Logs/LaTeXSnip.log` 에 남습니다. 로그에는 인식 결과의 **앞 60자만** 남기고(수식 전문은 남기지 않음), 1MB를 넘으면 `.1.log` 로 넘깁니다.

붙은 굵은 글자 보정까지 포함한 **style bold 코퍼스 5회 반복**: 전 47/50 → **후 50/50**(10/10 케이스가 항상 정답).
채점 쪽에서도 두 가지를 정규화했습니다 — 스크립트 순서(`x^{t}_{i}` = `x_{i}^{t}`)와 겹친 굵기(`\mathbf{\boldsymbol{\beta}}` = `\boldsymbol{\beta}`). 둘 다 정답인 읽기를 오답으로 세던 것이라, 판정이 흔들리지 않습니다.

## 직립 판정 — 미분 `d` 의 `\mathrm` (기본 켜짐)

`\frac{dy}{dx}` 와 `\frac{\mathrm{d}y}{\mathrm{d}x}` 는 다른 수식입니다: 미분의 `d` 는 직립, 뒤따르는 변수는 이탤릭입니다.
모델은 이탤릭 쪽은 늘 맞히고 직립 `d` 는 절반쯤 잃습니다(측정: `\frac{\mathrm{d} y}{\mathrm{d} x} = f(x)` 를 5회 중 2회 누락).

그림에는 답이 있습니다. 수식 이탤릭은 오른쪽으로 기울고(중심선 기울기 **0.15–0.28**), 직립 글자는 서 있습니다(**0.01–0.09**).
`BoldInk` 가 글리프마다 중심선의 행별 이동량을 재고, 분수의 **분자·분모 맨 앞 글자**만 판정합니다(미분이 놓이는 자리).

바꾸는 조건(하나라도 어긋나면 그대로 둠):

1. 읽기의 첫 `\frac{…}{…}` 에서 **분자와 분모가 같은 소문자 한 글자로 시작**하고, 그 글자에 스타일이 아직 없음
2. 그림에서 그 분수의 막대를 찾아 나눈 분자·분모 영역의 **맨 앞 글자가 둘 다 기울기 0.12 이하**
3. 같은 영역의 **다른 글자 중 하나는 기울기 0.20 이상** — 수식이라서 이탤릭이 있다는 증거(직립 본문과 구분)

측정 (같은 조건, 각 5회 · 실패는 원본 그대로 통과):

| 케이스 | 전 | 후 |
|---|---|---|
| `\frac{\mathrm{d}y}{\mathrm{d}x}` (진짜 직립) | 4/5 | **5/5** |
| `\frac{\mathrm{d} y}{\mathrm{d} x} = f(x)` | 3/5 | **5/5** |
| `\frac{\mathrm{d}p}{\mathrm{d}t}` | 5/5 | 5/5 (모델이 이미 맞힘) |
| `\frac{d y}{d x}` (저자가 이탤릭으로 쓴 것) | 5/5 | **5/5 — 건드리지 않음** |

`--no-upright-fix` 로 그 실행에서만 끌 수 있고, `--upright-stats <png>` 가 분자·분모 글자의 기울기를 그대로 보여 줍니다.

## 근호 범위 자동 교정

온디바이스 모델은 근호의 범위를 체계적으로 틀립니다(`\sqrt{1-\beta_t}\,x_{t-1}` → `\sqrt{1-\beta_t x_{t-1}}`). 프롬프트·해상도·다중 샘플링으로는 해결되지 않아, **이미지에서 근호 막대를 직접 찾아** 교정합니다.

1. `RadicalDetector` 가 크롭 이미지에서 얇고 긴 가로선 중 ① 위에 잉크가 없고 ② 바로 아래에 평행선이 없고 ③ 왼쪽 끝 아래로 근호의 대각선이 있고 ④ 아래에 내용이 있는 것을 근호 막대로 판정합니다(분수선·등호·∑ 윗변은 제외).
2. 막대 바로 아래(좌우 2px 포함)만 잘라 **그 부분만 다시 인식**합니다 — 주변 항이 없으니 근호 범위 모호성이 사라집니다.
3. `RadicalFixer` 가 두 인식을 **경계 기준으로** 비교해 꼬리만 밖으로 빼냅니다. 두 인식을 글자 그대로 비교하지는 않습니다 — 두 번째 인식은 좁은 크롭이라 악센트가 `\ddot` 로 잘못 읽히거나, 몸통을 괄호로 감싸거나, 이웃 구두점이 붙기 때문입니다. 그래서 ① 악센트 명령(`\bar \overline \hat \tilde \ddot …`)·중괄호·공백은 무시하고 ② 크롭이 붙인 바깥 괄호 한 겹은 벗겨낸 뒤 ③ **원자(atom) 단위로 접두사가 일치하는 지점**을 경계로 잡고 ④ 교정 결과는 첫 인식의 표기를 그대로 유지합니다. 확신할 수 없으면(근호 여러 개, 접두사 불일치, 꼬리가 본문보다 김, 그룹 중간에서 잘리는 경우) 손대지 않고 미리보기에 "근호 범위를 확인하세요" 경고만 띄웁니다.

측정 (`scripts/sqrt-benchmark.py`, 실제 TeX 로 렌더한 20개 수식, 근호 범위만 원자 단위로 채점):

| | 근호 범위 정확 |
|---|---|
| 교정 없이 | 16/20 |
| 교정 후 | **20/20** |
| 교정으로 깨진 것 | 0 |
| 교정된 것 | `\sqrt{a+b}c`, `\sqrt{1-\beta_t}x_{t-1}`, `\sqrt{1-\bar{\alpha}_t}x_t`, 긴 다중항 근호 + `w` |

3회 반복 모두 동일. 실사용 예시 10개에서는 `diffusion-step` 만 바뀌고 나머지 9개는 무변경·경고 없음(근호 없는 8개는 탐지 자체가 없고, 이미 정답인 posterior는 같은 근호로 판정). 비용은 근호가 탐지된 경우에만 인식 1회 추가(약 0.4초, 전체 0.9→1.3초).

## 예시와 실측

`Examples/equations/` 에 **실제 논문 PDF(Zotero 라이브러리)에서 잘라낸 수식 10개**와, 온디바이스 모델의 인식 결과·정답 대조표가 있습니다(`Examples/equations/README.md`). 결과 요약: 9/10 완전 일치, 1개 토큰 누락(`\mathcal{C}`). 근호 범위 오류는 위 자동 교정으로 해결됐습니다.

- 수식 크롭 추출기: `xcrun swift scripts/extract-equations.swift <out-dir> <pdf>...`
  (200 DPI 래스터화 → Vision OCR 조각 검출 → 세로 병합 → 들여쓰기 기반 디스플레이 수식 판별. 앱 런타임이 아니라 예시 세트를 다시 만들 때만 쓰는 개발 스크립트입니다)
- 미리보기는 **직립/이탤릭을 구분해서** 그립니다: 수식 변수는 이탤릭(STIX Two Text Italic, 수식 폰트와 같은 패밀리), `\mathrm`·`\operatorname`·`\text` 는 직립, `\mathit` 는 이탤릭, `\boldsymbol` 은 굵은 이탤릭, `\mathbf` 은 굵은 직립. 예전에는 모든 글자가 직립이라 `dy` 와 `\mathrm{d}y` 가 같은 그림이었고, 인식이 직립 표시를 잃어도 눈으로 확인할 수 없었습니다.
- 미리보기 렌더러는 위 10개를 모두 `unknown` 경고 없이 그립니다(`\left...\right`는 내용 높이에 맞춰 확대). `\mathbb`(ℝ·ℕ·ℤ·ℂ)·`\ell`·`\prime`·`\varphi`·`\top`·`\circ`처럼 논문에서 흔한 기호도 지원하므로, 인식 결과가 빨간 오류 표시 없이 그려집니다.

## 인식 엔진

| 백엔드 | 준비물 | 실측 지연 | 네트워크 | 실측 정확도(수식 3종) |
| --- | --- | --- | --- | --- |
| `applemodel` (**기본**) | Apple Intelligence 켜짐 (macOS 27) | 1.3~3.0초 | 없음 | **3/3** |
| `openai` | API 키 | 2~4초 | 있음 | 미측정 (키 없음) |
| `codex` | `codex` CLI 로그인 | 6~8초 | 있음 | **3/3** |

기본값은 `applemodel`(기기 안에서만 도는 Apple Intelligence 모델)입니다. `openai`/`codex`는 **설정에서 직접 선택할 때만** 호출되는 외부 AI입니다.

`codex` 백엔드는 `codex exec --skip-git-repo-check --ephemeral -C <tmp> -s read-only -i <png> -o <out> -` 를 호출합니다(에이전트 도구 실행 없이 이미지→텍스트만).

## CLI

앱 번들 안의 실행 파일이 그대로 CLI로 동작합니다(테스트·자동화용):

    LaTeXSnip --recognize formula.png --copy        # 파일 → LaTeX → 클립보드
    LaTeXSnip --simulate-snip screen.png --rect 300,190,900,280 --scale 2 --copy
    LaTeXSnip --compose-screen formula.png out.png --canvas 2880x1800 --place 640,420
    LaTeXSnip --capture screen.png [--display <id>]
    LaTeXSnip --demo-overlay formula.png --timeout 3
    LaTeXSnip --render out.png --latex "\frac{1}{2}"   # 미리보기 렌더러로 PNG 생성
    LaTeXSnip --demo-ui                              # 액션바/미리보기 패널 스모크 테스트
    LaTeXSnip --demo-menu --snapshot menu.png        # 자체 메뉴 패널을 렌더해 PNG 로 저장
    LaTeXSnip --demo-settings --snapshot s.png       # 자체 설정 창을 렌더해 PNG 로 저장
    LaTeXSnip --demo-settings --scroll-bottom --snapshot s2.png   # 하단(업데이트) 구역까지
    LaTeXSnip --demo-settings --scroll-bottom
    LaTeXSnip --permission | --selftest | --version | --help
    LaTeXSnip --backend applemodel|openai|codex --prompt "..."
    LaTeXSnip --recognize f.png --no-fix             # 근호 교정 끄고 원본 인식 확인
    LaTeXSnip --recognize f.png --no-verify          # 두 번째 읽기(교차 확인) 끄기
    LaTeXSnip --recognize f.png --scale 1            # 확대 배율 바꾸기 (기본 2)
    LaTeXSnip --recognize f.png --tail-fix --nest-fix # 꼬리/위첨자 재읽기 (기본 켜짐)
    LaTeXSnip --recognize f.png --frac-fix            # 중첩 분수 재조립 (기본 켜짐)
    LaTeXSnip --warmup --deadline 15                 # 콜드/웜 측정, 모델 데드라인
    LaTeXSnip --no-warmup                            # 이 실행에서 미리 데우기 끄기
    LaTeXSnip --show-alt                             # 두 번째 읽기를 일치할 때도 출력 (진단)
    LaTeXSnip --ink-stats f.png                      # 글리프별 획 두께 진단
    LaTeXSnip --bold-stats f.png [--latex "..."]    # 밴드 글리프별 굵기 지표(bold 판정)
    LaTeXSnip --accent-stats f.png [--latex "..."]  # 잉크 성분과 악센트 표시 후보 진단
    LaTeXSnip --upright-stats f.png                  # 분자·분모 글자 기울기 진단 (\mathrm 판정)
    LaTeXSnip --radical-stats f.png                  # 근호 막대 후보와 길이 진단
    LaTeXSnip --style-stats f.png [--latex "..."]   # 글리프 스타일 판정 진단 (\mathcal/\mathbb)
    LaTeXSnip --bold-debug f.png                     # 굵기 복구 판정 과정 출력
    LaTeXSnip --sanitize "\\frac{1}{2}"              # 모델 출력 정리기만 따로 실행
    LaTeXSnip --no-bold-fix --recognize f.png        # 굵기 복구 끄기
    LaTeXSnip --no-upright-fix --recognize f.png     # \mathrm 복구 끄기
    LaTeXSnip --no-accent-fix --recognize f.png      # 악센트 확인·복원 끄기
    LaTeXSnip --no-delim-fix --recognize f.png       # 그림에 없는 세로 막대 제거 끄기
    LaTeXSnip --no-style-fix --recognize f.png       # \mathcal/\mathbb 스타일 복구 끄기
    LaTeXSnip --upscale f.png --scale 2 --out up.png # 모델에 보낼 확대본만 저장
    LaTeXSnip --backends                            # 이 빌드가 제공하는 엔진 목록
    LaTeXSnip --permission                          # 서명·화면 기록 권한 진단
    LaTeXSnip --selftest                            # 내장 셀프테스트
    LaTeXSnip --version | --help
    LaTeXSnip --update-check [--json]               # 공개 릴리스 피드에 새 버전이 있는지
    LaTeXSnip --update-apply                        # 릴리스 zip 검증 후 설치 + 재실행
    LaTeXSnip --release-feed <url>                  # 피드를 이 실행에서만 바꾸기 (파일 경로 가능)
    LaTeXSnip --install-dir <dir>                   # --update-apply 설치 위치 (기본 /Applications)
    LaTeXSnip --relaunch                            # 설치 후 다시 실행 (--install-dir 와 함께 쓸 때 기본 꺼짐)
    LaTeXSnip --demo-settings --advanced --focus bold --snapshot s.png  # 고급 구역의 특정 예시 카드까지
    LaTeXSnip --demo-first-run --snapshot guide.png      # 첫 실행 안내 창 스냅샷 (--trusted: 권한 켜진 상태)
    LaTeXSnip --demo-permission-help --snapshot help.png # 권한 도우미 창 스냅샷
    LaTeXSnip --demo-menu --submenu --snapshot sub.png   # 최근 변환 서브패널만 렌더

`--recognize` 는 `verify=same|diff|off`, `tail=flipped<n>|none`, `note=`, `raw=`, `prose=` 를 stderr로 알려줍니다.

`--simulate-snip` 은 앱과 **같은** `SnipPipeline` (크롭 → 인식 → 정리)을 타므로, 화면 기록 권한 없이도 파이프라인 전체를 검증할 수 있습니다. `--copy` 를 주면 앱과 같은 판단(항상 쓰기 + 되읽어 확인)으로 클립보드까지 채우고 `copy=true|false prose=…` 를 stderr로 알려줍니다.

## 구조

    Sources/LaTeXSnip/        49개 파일
      main.swift              CLI 진입점 + 앱 부트스트랩 + --help
      AppBootstrap.swift      메뉴 막대 아이콘, 메뉴 상태 모델, 권한 안내
      Brand.swift             자체 UI 토큰(색·타이포·패널·아이콘) + 카드/구분선
      BrandControls.swift     커스텀 컨트롤(토글·세그먼트·필드·팝업·버튼·키캡)
      StatusMenu.swift        자체 드롭다운 패널(행·호버·키보드·서브패널)
      SelectionOverlay.swift  화면별 오버레이 창 + 2-click 러버밴드
      SelectionActionBar.swift ✅ 변환 / 🔄 다시 선택 / ❌ 취소 바
      PreviewPanel.swift      복사 후 렌더 미리보기 패널
      SnipController.swift    한 번의 캡처 오케스트레이션(단축키→캡처→선택→인식→복사→미리보기) + HUD
      SnipPipeline.swift      크롭→인식 공용 경로 (앱과 --simulate-snip 이 같은 코드)
      Geometry.swift          포인트↔픽셀 변환 (순수 함수, 테스트 대상)
      Capture.swift           ScreenCaptureKit 캡처, PNG 인코딩/크롭
      Clipboard.swift         일반 페이스트보드 쓰기를 한 곳에서 (되읽어 확인)
      HotKey.swift            Carbon 전역 단축키
      HUD.swift               상태 버블
      Recognizer.swift        applemodel / openai / codex 백엔드
      AppleModelStatus.swift  Apple Intelligence 가용성 판정 + 안내 문구
      AsyncDeadline.swift     모델 호출 데드라인 (멈춘 호출이 HUD 를 붙잡지 않게)
      Warmup.swift            시작할 때 모델 미리 데우기
      LatexSanitizer.swift    모델 출력 정리 + 유니코드 폴백 (순수 함수)
      Settings.swift          UserDefaults 설정 + CLI 오버라이드
      SettingsWindow.swift    설정 창(자체 크롬 + 카드 레이아웃) + 단축키 레코더
      RecognitionDemos.swift  설정 창 「인식 동작」 예시 카드의 실측값
      MorphFormulaView.swift  두 판독 사이를 제자리에서 바꾸는 모프 뷰
      FirstRunGuideWindow.swift 첫 실행 안내(비모달 창)
      PermissionDragPanel.swift 화면 기록 권한을 켤 때 시스템 설정 옆 도우미 창
      Diagnostics.swift       cdhash/designated requirement 진단 (권한 문제 추적)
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
    Tests/LaTeXSnipTests/     25개 파일 · 223개 테스트 (2개는 로컬 코퍼스 PNG 가 있을 때만 도는 조건부)
    scripts/                  build-app.sh, install.sh, release.sh, regress.sh + regress.py + regress-baseline.json(회귀 게이트),
                              cask-verify.sh, make-icon.sh, make-icon.swift, make-demo-gif.swift,
                              extract-equations.swift(예시 크롭 추출),
                              formula-benchmark.py, frac-benchmark.py, script-benchmark.py,
                              style-benchmark.py, sqrt-benchmark.py, glyph-style-train.py
    packaging/                cask 템플릿
    docs/images/              README 스크린샷 (앱 데모 모드로 렌더)

## 개발

    /usr/bin/xcrun swift build -c release
    /usr/bin/xcrun swift test
    ./scripts/build-app.sh
    ./scripts/install.sh            # 개발 중에는 수동 재설치 (자동 업데이트는 릴리스만 따라간다)
    ./scripts/release.sh 0.2.0      # 릴리스 발행 (태그 + zip + gh release)
    LaTeXSnip --update-check        # 설치본과 최신 릴리스 비교

`swift test` 는 앱의 실제 로그(`~/Library/Logs/LaTeXSnip.log`)와 실제 설정(`LaTeXSnip.settings`)을 건드리지 않습니다 — 테스트는 별도 기본값 스위트(`LaTeXSnip.settings.tests`)를 쓰고 `Log.shared` 는 XCTest 아래에서 조용합니다(디버깅이 필요하면 `LATEXSNIP_LOG=1`). 다른 디렉터리를 준 `Log(directory:)` 는 테스트 픽스처라 그대로 씁니다.

## 빈 영역은 모델에 보내지 않는다

온디바이스 모델은 **아무것도 없는 흰 크롭에도 수식을 지어냅니다.** 실측:

| 입력 | 모델 응답 |
|---|---|
| 순백 700×150 | `\int_{0}^{\infty} e^{-x^{2}} \, dx` (3회 중 2회) |
| 검정 700×150 | `\int_{0}^{\infty} \frac{e^{-x}}{1+x^{2}} \, dx = \frac{\pi}{2}` |
| 흰 바탕 + 점 하나 | `\cdot` |

그래서 `ImageInk` 가 인식 전에 픽셀을 직접 세어 잉크 비율을 확인하고, 0.1% 미만이면 모델 호출 없이 "선택한 영역이 비어 있습니다"로 끝냅니다. 측정값: 빈 크롭 0.000~0.05%, 실제 수식 크롭 2.8~11.7% — 여유가 40배 이상이라 오탐 위험이 없습니다.

## 출력 다듬기 (공백 정리)

모델은 `\mathbf{P} _ { i } ^ { \{ p o s \} }` 처럼 모든 토큰 사이에 공백을 넣습니다. 수식 모드에서 이 공백은 조판에 영향이 없으므로 `LatexSanitizer.compactMathSpacing` 이 붙여 씁니다.

```
전: \mathbf{P} _ { i } ^ { \{ p o s \} } , \mathbf{B} _ { i } ^ { \{ p o s \} } = \mathcal{A} _ { i } ( \hat { \mathbf{P} } _ { i } , G ) ,
후: \mathbf{P}_{i}^{\{p o s\}}, \mathbf{B}_{i}^{\{p o s\}} = \mathcal{A}_{i}(\hat{\mathbf{P}}_{i}, G),
```

규칙: `_` `^` `{` `}` `(` `)` `[` `]` `,` `;` `.` 주변과 여는 괄호 안쪽의 공백을 제거하되, ① `\text{...}` `\mbox{...}` 안은 그대로 ② 연산자 사이 공백(`a + b`)은 그대로 ③ `\{ p o s \}` 처럼 글자 사이 공백도 그대로(수식에서 `pos` 와 `p o s` 는 다른 의미이므로 임의로 합치지 않습니다).

## 문장을 선택했을 때

문단을 잡으면 모델은 수식을 지어내지 않고 **읽은 문장을 그대로** 돌려줍니다(`\text{We propose a new architecture ...}` 또는 백슬래시 없는 맨 문장). `LatexSanitizer.looksLikeProse` 가 그런 결과를 알아보고 미리보기에 “문장으로 보입니다 — 그대로 복사했으니, 수식만 필요하면 다시 선택하세요”를 띄웁니다.

**복사는 문장이어도 항상 합니다.** 예전에는 문장으로 보이면 클립보드에 쓰지 않았는데, 그러면 이전에 복사해 둔 내용이 그대로 남아 붙여넣기에 엉뚱한 값이 들어갔습니다(오판 한 번이면 사용자는 “다른 값이 복사된다”고 느낍니다). 지금은 결과를 항상 쓰고, 쓰기가 실제로 됐는지 되읽어 확인한 뒤 미리보기 배지에 성공/실패를 표시합니다. 실패하면 미리보기의 **다시 복사** 버튼(또는 ⌘C)으로 바로 고칠 수 있습니다.

측정(문장 크롭 25개 vs 수식 크롭 70개): **검출 24/25, 수식 오탐 0/70** — `\mathrm{MS}` 처럼 두 글자 라벨은 단어로 세지 않고, `\begin{array}` `\frac` `\sum` 같은 수식 구조가 있으면 문장으로 보지 않습니다(실제 실행에서 행렬 수식이 문장으로 오판되어 복사가 건너뛰어진 사례가 있었습니다).

## 여러 개의 근호

근호가 2~4개면 막대를 왼쪽부터 `\sqrt` 순서에 짝지어 **각각 따로** 교정합니다(오른쪽부터 고쳐 인덱스가 밀리지 않게). 막대 수와 `\sqrt` 수가 다르면 짝을 알 수 없으므로 손대지 않고 경고만 남깁니다.

짧은 근호도 이제 잡습니다. 200dpi 에서 `\sqrt{a}` 의 막대는 10~16px 인데 판정 하한이 18px 이어서, 한 글자 근호는 **탐지 자체가 안 돼** 교정이 한 번도 돌지 않았습니다(`\sqrt{a}+\sqrt{b}` 실측: 막대 0개). 하한을 9px 로 내리고 대신 판정 근거를 조였습니다 — 막대 왼쪽 끝 **바로 아래 3px 안에 대각선이 붙어 있을 것**(근호의 꼬리는 막대에 닿습니다. `\vec` 화살표는 머리가 막대 안쪽에 있어 닿지 않습니다). 같은 이유로 아래 평행선 판정도 "같은 x에서 시작하는가"를 보게 바꿔, 근호 **안의 분수선**을 등호로 오해하지 않습니다. 중첩 근호(`\sqrt{1+\sqrt{x}}`)는 안쪽 막대를 걸러 바깥 근호와 1:1 로 짝지으므로 더 이상 "근호가 여러 개" 경고가 뜨지 않습니다.

| 판정 실측 (실제 TeX 렌더) | 결과 |
|---|---|
| `\sqrt{a}` `\sqrt{a}+\sqrt{b}` `\sqrt{x}`+`\sqrt{y}` `\sqrt{1+\sqrt{x}}` | 막대를 모두 찾음 → 교정 동작, 5/5 정답 |
| `\bar{x}` `\overline{ab}` `a-b` `a=b` `\frac{a}{b}` `\vec{v}` `x\to y` `\hat{y}` `\tilde{a}` `\ddot{x}` `\sum` | 막대 0개 (오탐 없음) |

근호 **안의 분수**도 이제 막대를 찾습니다. 분수 분자가 막대에 닿아 "막대 밑의 큰 연산자" 판정에 걸리는데, 그 아래 6px 밖에 **막대보다 좁고 안쪽으로 들어온 가로선**(분수선)이 있으면 근호로 인정합니다 — 연산자(∑)에는 그런 안쪽 선이 없어 `\overline{\sum}` 은 그대로 걸러집니다(`\sqrt{\frac{a}{b}}`, `\sqrt{\frac{a}{b}}+\sqrt{\frac{c}{d}}`, `\sqrt{\frac{a+b}{c}}` 모두 막대 탐지, `\overline{\sum}`·`\overline{ab}`·`\sqrt{\sum_i x_i}` 탐지 0).

`\sqrt{\overline{a}}` 처럼 근호 안에 겹친 `\overline` 은 지웁니다 — 막대는 근호가 이미 그립니다(`\frac{\sqrt{a}}{b}` 5/5 회차 모두 `\sqrt{\overline{a}}` 로 읽혔고, 지운 뒤 5/5 정답).

## 실패 유형 실측 (`scripts/formula-benchmark.py`)

TeX로 렌더한 수식 40개(근호·분수·연산자·악센트·스크립트·행렬·스타일·관계·구조·그리스문자)를 4가지 조건으로 인식해 원자 단위로 채점합니다.

| 조건 | 구조까지 동일 |
|---|---|
| 논문 크롭(10pt, 200 DPI) | **40/40** |
| 작게(8pt) | **40/40** |
| 크게(18pt) | **35/40** |
| **다크 모드(검은 배경·흰 글자)** | **38/40** |

측정은 2026-12-12 설치본(`0.1.0`)으로 40케이스 × 4조건을 한 번에 돌린 결과입니다(합계 **153/160**)(같은 날 반복 측정으로 흔들림 확인: `frac-nested` paper 10/10, small 4/5, dark 5/5, dark `accent-tilde` 5/5·`accent-hat` 5/5·`script-nested` 4/5).

**어두운 화면은 실제로 문제였습니다.** 이 표는 한때 "다크는 문제가 아니다"라고 적혀 있었지만, 그것은 그림 보정(악센트·굵기·스타일 판정)이 어두운 화면에서 **통째로 꺼져 있던 것을 세지 않은** 숫자였습니다. 잉크 판정이 `pixels < 128`(밝은 배경 가정)이라 흰 글자를 배경으로 읽었고, 글리프가 1개로 보여 모든 보정이 스스로 포기했습니다. 지금은 극성을 먼저 판정하는 공통 이진화를 모든 판정이 함께 씁니다(아래 "잉크 극성" 절).

남은 실패는 다음 다섯 가지입니다.

| 실패 | 예 | 상태 |
|---|---|---|
| 중첩 분수에서 **내용을 지어냄** | `\frac{a}{\frac{b}{c}}` → `\frac{a}{\frac{b}{c}} = \frac{c}{d}` | **수정** (막대 3개 재조립, 아래 절) |
| 중첩 위첨자 붕괴 | `d^{e^{f}}` → `d^{ef}` | 부분 수정 (8pt·다크에서 5/5, 18pt 2/5) |
| 굵기·서체 손실 | `\mathbf{W}\mathbf{x}+\mathbf{b}` → `W x + b`, `\mathcal{L}` → `L`, `\ell` → `l` | 굵기·`\mathcal` **수정**, `\ell` 미해결 |
| 악센트 중복·소실 | `\hat{y}` → `\hat{\hat{y}}`, 다크에서 `\tilde{x}` → `x` | **수정** (중복 제거 + 그림에 있는 표시 복원) |
| 대소문자·기호 혼동 | `c^2` → `C^2`, `\leq` → `\preceq`, `\epsilon` 누락 | 미해결(확률적) |
| 그림에 없는 세로 막대 추가 | `\mathbf{W}\mathbf{x}+\mathbf{b}` → `\left\vert \mathbf{W}\mathbf{x}+\mathbf{b} \right\vert` | **수정** (`DelimiterInk`, 그림에 규칙이 없으면 지움) |

그리고 가장 치명적이던 것:

| 실패 | 예 | 상태 |
|---|---|---|
| **안전 필터 거부 → 빈 결과** | `\vec{v}\cdot\vec{w}` 가 4/4 조건에서 `Detected content likely to be unsafe` 로 실패 | **수정** (`Guardrails.permissiveContentTransformations` + 안내 문구) |

## 잉크 극성 — 어두운 화면에서도 같은 그림으로 판정한다

그림 보정(악센트·굵기·스타일·근호·분수)은 모두 **잉크의 위치와 두께**를 읽습니다. 그 판정이 `pixels < 128` 이라는 밝은 배경 가정 위에 있어, 다크 모드 크롭(검은 바탕·흰 글자)에서는 배경을 글자로 읽고 **글리프가 1개**로 보였습니다. 그 결과 악센트·굵기·스타일 판정이 모두 "그림과 맞지 않는다"며 스스로 포기했고, 다크 변형의 악센트 4케이스가 전부 0/5 였습니다.

지금은 공통 이진화(`ImageInk.inkOnLight`) 한 곳에서 극성을 정합니다.

1. CGContext로 그레이 버퍼를 뜨고 히스토그램의 **최빈값을 배경**으로 잡습니다(면적상 배경이 항상 최빈)
2. 가장자리에 **반대 톤 1픽셀 테두리**가 있으면 지웁니다 — 어두운 페이지를 크롭하면 마지막 행·열이 흰색으로 남는 경우가 있고, 그리면 모든 열에 잉크가 생겨 열 분리가 무너집니다(테스트 픽셀 55행 = 전부 255)
3. 배경이 128보다 어두우면 **반전**해서 "밝은 종이에 검은 잉크"로 맞춥니다

`BoldInk` · `RadicalDetector` · `Capture`(열 분리·꼬리 측정) · `FractionRemedy` · `AccentAdd` · `DelimiterInk` 가 모두 이 함수를 씁니다. 두 번째(탈상관) 읽기만 예외입니다 — 그림을 그대로 뒤집어야 하므로 원본 버퍼를 유지합니다.

측정: 다크 변형 33/40 → **38/40**. 다크에서 0/5였던 `accent-tilde` 5/5, `frac-nested` 5/5, `script-nested` 4/5.

## 그림에 있는 악센트 되살리기 (accentFix)

악센트 **지우기**는 그림에 없는 표시를 벗깁니다. 반대 방향도 필요합니다: 다크·작은 렌더에서 읽기가 `\tilde{x}` 대신 `x` 를 돌려주는 일이 있습니다.

`AccentAdd` 는 그림의 작은 덩어리를 표시 후보로 보고, 다음이 **모두** 맞을 때만 감싼니다.

1. 읽기에 악센트 주장이 **하나도 없음**(지우기 단계가 이미 처리한 경우는 건드리지 않음)
2. 읽기 기호 수 == 그림의 열 덩어리 수(표시 자체의 열은 빼고 셉니다 — 이탤릭 `x` 에서 물결이 왼쪽으로 비켜 않을 수 있음)
3. 표시 모양을 모두 알아봄: 1행 막대=`\bar`, 좌우 높이가 다른 물결=`\tilde`, 가운데가 가장 높은 꺾쇠=`\hat`, 채워진 행이 있는 화살표=`\vec`. 점(`\dot`)은 프라임과 구분이 안 되어 넣지 않습니다
4. 대상 기호가 ASCII 글자 한 개이고 뒤에 첨자가 없을 것

측정: `accent-tilde` 다크 0/5 → **5/5**, small 0/5 → **5/5** (paper은 이미 통과).

## 그림에 없는 세로 막대 지우기 (delimFix)

어두운 18pt 렌더에서 `\mathbf{W}\mathbf{x}+\mathbf{b}` 가 `\left\vert \mathbf{W}\mathbf{x}+\mathbf{b} \right\vert` 로 나왔습니다 — 그림에 없는 절댓값입니다. 막대는 눈에 가장 쉬운 모양이라 읽기가 스스로 덧붙입니다.

`DelimiterInk` 는 그림에서 **세로 규칙**(폭 3px 이하 + 글자 높이의 1.2배 이상)을 찾습니다. 기준 높이는 **폭 4px 이상 성분만**으로 잡습니다 — 막대 자신(10pt에서 높이 27)이 평균에 들어가면 정작 막대를 못 찾습니다(`\|\mathbf{x}\|_2` 가 그렇게 사라졌습니다). 규칙이 없으면 `\left| … \right|` 계열 쌍을 지우고 안쪽만 남깁니다.

측정: 다크 `style-mathbf` 0/5 → **5/5**, paper `delim-norm` (`\|\mathbf{x}\|_2`)은 그대로 통과.

## 중첩 분수는 그림에서 다시 조립한다 (기본 켜짐)

남은 실패 중 유일하게 **틀린 값을 조용히 복사하던** 것이 중첩 분수였습니다.

```
그림:  \frac{\frac{a}{b}}{\frac{c}{d}}
읽기:  \frac{a}{\frac{b}{c}} = \frac{d}{c}     ← 없는 등식을 지어냄
```

막대 위치는 애매함이 없으므로, **다른 막대를 품은 가로 규칙**을 찾아 위/아래를 각각 3·4·5배로 읽고 `\frac{분자}{분모}` 로 다시 조립합니다(`FractionRemedy`). 3단 중첩에는 막대가 **세 개**이고 폭이 서로 겹칩니다. 그래서 "품은 막대가 있는 가장 긴 규칙"은 바깥 막대 대신 안쪽 막대를 고르기도 합니다(작은 렌더에서 절반을 잘못 잘라 5회 중 2회 실패). 지금은 **잉크 세로 중앙에 가장 가까운 막대**를 바깥 막대로 봅니다 — 분수의 주 막대는 항상 세로 가운데에 있습니다.

안전장치(전부 실측으로 정함):
- 재조립의 내용 토큰이 **원본 결과 안에 모두 존재**해야 함 — `\frac`·`\sqrt` 같은 구조 명령은 개수가 늘 수 있어 비교에서 빼고, 글자·숫자·그리스 이름만 셉니다(이걸 안 빼면 `\frac` 가 3개 대 2개라 정답 재조립이 버려졌습니다)
- 원본 결과의 **서로 다른 글자를 하나도 잃지 않아야** 함 — 반쪽 읽기가 글자를 흘리는 경우(`\frac{a}{\overline{d}}` 로 `c` 소실)를 거름
- **빈 칸**(`{}`)을 남기는 재조립은 버림 — 큰 렌더에서 반쪽 읽기가 빈 분자를 돌려준 적이 있음
- 재조립이 **원본의 70% 이상**을 설명해야 함 — `\frac{1}{\sqrt{2\pi}}e^{-…}` 처럼 막대가 일부인 식에서 나머지를 날리는 사고를 막습니다(12/40 토큰만 남아 탈락)
- 통과한 후보 중 **더 많이 담은 쪽** 채택 — 3배에서 분자를 `a` 로 얕게 읽는 경우가 있어서요

측정: `frac-nested` paper 10/10, dark 5/5, small 4/5, 18pt 2/5. 게이트(paper)는 그대로 40/40.

## 굵은 글씨 복구 — 획 두께로 판정 (기본 켜짐)

모델은 `\mathbf` 을 **조용히 버립니다**. 굵은 글씨 10케이스 × 10회 측정에서 정답 64/100, 그중
`\mathbf{A}\mathbf{x} = \lambda\mathbf{x}` 는 **0/10** — 눈에는 분명히 굵은데 결과에는 굵기가 전혀 없습니다.
프롬프트로 굵기를 지시하면 일반 글자까지 굵어진다(측정: script 6/8→2/8)는 것을 이미 확인했으므로,
**그림의 획 두께**에서 결정합니다.

1. 8연결 성분으로 글리프를 나눕니다(구멍 있는 글자도 하나)
2. 각 글리프 안에서 배경까지의 거리(chamfer)를 계산해 **획 두께 = 2 × 최대 거리**를 잽니다 — 2px 획과 4px 획이 2배 차이
3. 굵은 줄인지 아닌지는 **절대 픽셀이 아니라 글자 높이에 견줘** 판정합니다. 18pt 평범한 수식은 획이 3–5px 라 "3px 넘으면 굵다"가 참이 되고(실측: 18pt 평범한 줄이 굵다고 나옴), 10pt 굵은 글씨는 4px 라 거짓이 됩니다. 두 조건을 모두 넘어야 그 줄을 굵은 줄로 인정합니다(앵커): 두꺼운 심지 비율 `thickFraction` ≥ 0.10 **그리고** 가장 두꺼운 획이 글자 높이의 **20% 이상**. 실측값 — 18pt 평범 0.22 / 0.15(높이 비), 18pt 굵음 0.42 / 0.23, 10pt 굵음 0.26 / 0.25, 10pt·8pt·12pt 평범 0.00 / — → 일반 수식에는 앵커가 없습니다
4. 앵커와 획 두께가 80% 이상 비슷한 글리프를 함께 굵은 것으로 봅니다(굵기는 글자 하나가 아니라 덩어리로 옵니다)
5. LaTeX 쪽 기호와 그림 글리프를 **1:1로 맞출 때만** 해당 글자를 `\mathbf{...}` 로 감쌉니다(개수가 다르면 손대지 않음). 이미 스타일이 붙은 기호(`\mathbb`, `\mathrm` …)와 그리스 문자는 건드리지 않습니다
6. **붙어 있는 굵은 글자**는 잉크가 한 성분으로 뭉칩니다. 1:1 대응이 성립하지 않을 때, 그림에 보이는 **한 덩어리(간격 3px 이하)의 성분 수가 읽기의 굵은 기호 수보다 많으면** 그 차이만큼 뒤따르는 평범한 한 글자를 감쌉니다 — `\operatorname{softmax}(\mathbf{W} h)` → `(\mathbf{W}\mathbf{h})`. 덩어리가 여럿이거나 뒤 글자가 기호·그리스 문자면 아무것도 하지 않습니다

측정 (같은 조건, 각 10회):

| 케이스 | 전 | 후 |
|---|---|---|
| `bold-matrix` `\mathbf{A}\mathbf{x}=\lambda\mathbf{x}` | 0/10 | **10/10** |
| `bold-vector` `\mathbf{W}\mathbf{x}+\mathbf{b}` | 4/10 | **10/10** |
| `text-upright` `\operatorname{softmax}(\mathbf{W}\mathbf{h})` | 9/10 | 9/10 |
| `roman-diff` | 8/10 | 9/10 |
| `bold-accent` (`\hat{\mathbf{y}}`) | 3/10 | **8/10** |
| `bold-sub` (`\mathbf{x}_i\mathbf{x}_i`) | 0/10 | **10/10** |
| **합계** | **64/100** | **94/100** |

오탐(굵지 않은 수식에 `\mathbf` 이 생김): `--invented-bold` 를 **네 변형 모두**로 확대해 측정했습니다 — paper 0/38, large(18pt) 0/38, dark 0/38, small 1/38(재현 안 됨: 같은 그림 5회 재측정 0건, 모델이 스스로 쓴 `\boldsymbol`). 회귀 게이트도 formula 40/40 유지.

18pt 에서의 오탐은 **고치기 전 4건**이었습니다(`sqrt-simple`, `accent-vec`, `script-simple`, `script-nested` — 18pt 평범한 수식에 `\mathbf{a}`, `\mathbf{x}` …). 절대 픽셀 기준이 원인이었고, 위의 비율 기준으로 바꾼 뒤 같은 그림·같은 실행 조건에서 0건입니다.

### 그리스 문자와 겹친 굵기

`\mathbf{\beta}` 는 대부분의 수식 폰트에서 베타를 굵게 만들지 않습니다(`\mathbf` 은 그리스 문자가 없는 직립 텍스트 폰트로 바꿉니다). 그림이 굵은 베타를 보여 준다면 정답은 `\boldsymbol{\beta}` 이고, 모델은 `bold-accent` 10회 중 2회를 `\mathbf{\beta}` 로 썼습니다. 그래서 **`\mathbf` 안이 그리스 명령뿐이면 `\boldsymbol` 으로 바꾸고**, 겹친 굵기(`\mathbf{\boldsymbol{\beta}}`, `\mathbf{\mathbf{y}}`, 악센트를 낀 `\mathbf{\dot{\boldsymbol\beta}}`)는 바깥 층을 벗깁니다(15회 중 3회). 악센트를 지우는 단계가 `\mathbf` 만 남기는 경우가 있어 파이프라인 끝에서 한 번 더 정리합니다.

`\mathbf{a\boldsymbol\beta}` 처럼 바깥 `\mathbf` 이 실제로 `a` 를 굵게 하는 경우는 그대로 둡니다.

### 대소문자를 그림 높이로 판정

`\sum_{i} \mathbf{x}_{i}\mathbf{x}_{i}` 를 10번 읽으면 10번 모두 두 번째 글자를 **대문자 `\mathbf{X}`** 로 읽습니다 — 그림은 소문자입니다. 굵기는 이미 맞으므로 획 두께로는 고칠 수 없습니다.

대소문자는 높이로 판정합니다. 다만 "이 줄의 대문자 높이"는 줄마다 다르므로 두 가지 증거를 함께 씁니다.

1. **붙은 첨자**: 굵은 글자에 아래첨자가 붙어 있으면 그 크기가 본문 크기의 약 0.7 → x-높이를 역산합니다(`\mathbf{x}_{i}`: 첨자 8px → x-높이 11.4px). 글자가 그 범위 안이면 소문자
2. **줄에서 가장 큰 글자가 아님**: `\mathbf{W}_{q}` 의 W는 줄에서 가장 큰 글자(19px)라 대문자로 남습니다. `\mathbf{x}` 는 줄에 그보다 큰 글자(13px)가 있어 소문자로 판정됩니다

두 조건을 모두 만족할 때만, **굵은 글자 개수와 그림의 굵은 글리프 개수가 정확히 일치할 때만** 소문자로 내립니다. 반대 방향(소문자→대문자)은 하지 않습니다 — 높이만으로는 `\mathbf{x}\mathbf{y}` 와 `\mathbf{W}` 를 구분할 수 없기 때문입니다.

측정: `bold-sub` 0/10 → **10/10**, `bold-mixed`(`\mathbf{W}_q\mathbf{h}_t`) 10/10 유지, `text-upright` 9/10 유지.

### 그림에 없는 악센트 지우기 (accentFix)

`\hat{\mathbf{y}}` 를 10번 읽으면 7번은 `\hat{\mathbf{\dot{y}}}` 로 나옵니다 — 그림에 점은 없습니다. 악센트는 글자 위에 따로 떠 있는 작은 잉크 덩어리이므로 셀 수 있습니다.

1. `\hat/\bar/\tilde/\vec` 는 **가로로 넓은** 표시, `\dot/\ddot/\acute/\grave` 는 **점**으로 분류
2. 그림에서 글자 위(작은 성분 + 본문 글자와 수평으로 겹침) 표시를 같은 두 종류로 세기
3. 읽기가 주장한 수가 그림보다 **많을 때만**, 안쪽 악센트를 벗겨냅니다(`\dot{y}` → `y`). 반대 방향(추가)은 하지 않습니다

측정: `bold-accent` 2/10 → **8/10**. 악센트 4케이스(`accent-bar/hat/tilde/vec`)는 게이트에서 그대로 통과(40/40).

남은 한계:
- ~~`bold-sub`는 해상도 한계~~ → **대소문자 규칙으로 해결**(아래)
- `bold-accent` 는 모델이 `\dot{y}` 를 덧붙이던 오류를 **악센트 대조**로 따로 잡았습니다(아래)
- 남은 실패는 굵기와 무관합니다: `bold-accent` 에서 모델이 `\beta` 를 `\theta` 로 읽는 경우(7/10), `roman-diff` 에서 `\mathrm` 이 빠지는 경우(8/10)
- 기호 개수와 글리프 개수가 다른 수식(괄호·연산자가 섞인 긴 줄)은 **의도적으로 손대지 않습니다** — 잘못 짚느니 놔둡니다
- 측정 도구도 함께 고쳤습니다: `\mathbf{Wh}` 와 `\mathbf{W}\mathbf{h}` 를 같은 것으로 보도록 채점기를 정규화했습니다(이 수정만으로 기준선이 56 → 64로 바뀌었고, 이후 전/후 비교는 같은 채점기로 했습니다)

## 3단 중첩 아래첨자 — 그림이 결정한다 (기본 켜짐)

모델은 `p_{i_{j_{k}}}` 를 스스로 못 읽습니다: 확대 2·4·6·8배에서 더 평평해지고, 프롬프트에 중첩 규칙을 넣어도 그대로이며, **계단 부분만 잘라** 3·4·5배로 다시 읽혀도 9회 모두 `O_{i j k}` 였습니다(없는 기준 글자를 지어냅니다).

그래서 그림을 봅니다. 글자 하나하나를 분리하지 않고(이탤릭 `W`·`p` 는 성분이 여러 조각으로 갈라집니다) **꼬리 잉크의 바닥선이 처음보다 얼마나 내려갔는지**만 잽니다:

| 그림 | 바닥선 하강 |
|---|---|
| `p_{i_{j_{k}}}` `p_{i j k}`(중첩 렌더) `x_{i_{j}}` | **12 · 12 · 8 px** |
| `p_{i j k}` `x_{i j}` `x_{i g}` `p_{a g p y}` `q_{u v w}` `T_{i j}` `W_{i j}` | 2 · 2 · 3 · 2 · 4 · 4 · 5 px |

기준 `max(6, 기준 글자 높이 × 0.45)` 를 넘을 때만, 그리고 수식 **끝**에 오는 `_{…}` 그룹(글자 2~4개, 이미 중첩된 형태는 제외)에만 중첩을 넣습니다. `j` 꼬리 때문에 생기는 5px 는 문턱 아래라 `T_{ij}` 같은 흔한 다중 지수는 그대로입니다.

측정 (TeX 200dpi, 5회): `p_{i_{j_{k}}}` 0/5 → **5/5**, `x_{i_{j}}` 5/5, 평평한 `x_{i j}` 5/5 그대로, `T_{i j}^{k^{l}}` 4/5(중첩 판정과 무관한 지수 오독 1회), `p_{i j k}`·`p_{a g p y}` 는 각각 `P_{...}`·`P a g p y` 로 읽혀 실패하지만 **중첩이 잘못 들어간 회차는 0**(로그로 확인). 회귀 게이트 script 그룹도 11/12 → **12/12** 로 올라 baseline 을 올렸습니다.

### 그림으로 되살리는 스타일 (`\mathcal` · `\mathbb`)

모델은 필기체·칠판체 대문자의 스타일을 자주 잃습니다(`\mathcal{C}` → `\mathbb{C}` 또는 `C`). 글자 모양은 그림에 남아 있으므로 스타일을 그림에서 판정합니다.

- **학습 데이터**: 실제 TeX 로 A–Z × 다섯 스타일(`\mathcal`, `\mathbb`, 이탤릭, `\mathrm`, `\mathbf`)을 8·10·12·18pt × 150·200·300dpi 로 렌더하고, 흐림·배율 변형을 더해 15,600 표본. 10pt/200dpi(종이 캡처 설정)는 **학습에서 통째로 빼 두고** 검증에만 씁니다.
- **표현**: 글리프를 20×20 잉크 덮개 격자로 정규화(가로세로 비 유지, 칸마다 평균 잉크) → 0·1·2 3단계(2비트). 스타일마다 k-means 원형 2개 → **260개, 26KB** 를 `GlyphStyle.swift` 에 담았습니다.
- **판정**: 읽기에서 이미 글자를 아니까, 같은 글자의 스타일 원형끼리만 비교합니다. 두 여유(같은 글자의 다른 스타일과의 거리 차 `styleMargin`, 다른 글자와의 거리 차 `letterMargin`)가 각각 25·20 이상일 때만 채택합니다.
- **정렬**: 읽기를 시각 토큰으로 나눈 개수가 그림의 글리프 덩어리 개수와 **정확히 같을 때만** 그 자리를 다시 씁니다. 다르면 그냥 둡니다.

측정 (200dpi, 5회): `f(x) \in \mathcal{C}` **4/12 → 5/5**, `\mathcal{C} = \{x : x > 0\}` **0/12 → 5/5**. 대조군은 그대로: `\mathbb{R}` 5/5, `C x + d` 5/5, `C` 5/5, `A x + b` 5/5, `L` 5/5, 게이트 style 10/10. 오탐 점검으로 `C = 2\pi r`, `F = ma`, `(A + B)^{2}`, `E = mc^{2}`, `\Delta G = H - TS`, `P(A \mid B)`, `N = 5`, `x \in R`, `V = \frac{4}{3}\pi r^{3}`, `K + Q`, `T_{1}`, `X \to P` 12종 36회에서 스타일을 잘못 넣은 경우 **0**. 검증 세트 정확도(학습에 없는 설정) 스타일 98.5% / 글자 98.5%, 흐림·2/3배율 변형에서도 스타일 99% 이상. 다시 만드는 방법은 `scripts/glyph-style-train.py` (GPU 불필요, CPU 수 초).

### 근호가 항을 통째로 옮긴 읽기

모델은 근호를 한 항에만 감고 나머지를 밖으로 빼는 실수를 합니다: `\sqrt{\frac{a+b}{c}}` 를 `\frac{\sqrt{a+b}}{c}` 로 씁니다. 이때는 범위를 "옮길" 것이 없어 위의 접두사 규칙이 손댈 수 없습니다. 대신 막대가 **수식의 잉크를 전부 덮고 있으면** 근호가 곧 수식이므로, 막대 아래만 잘라 읽은 결과로 수식 전체를 다시 세웁니다:

- 막대 아래 잉크가 모두 막대의 x 범위 안에 있고, 막대 왼쪽의 잉크 덩어리가 하나 이하(근호 꼬리)이며, 막대보다 **넓은 가로선이 아래에 없을 때**(바깥 분수 안에 든 근호가 아님)만.
- 기존 근호 안의 원자(atom)가 새 읽기에 순서대로 다 살아 있어야 합니다 — 크롭이 항을 잃거나 지어내면 거부.

측정 (200dpi, 5회): `\sqrt{\frac{a+b}{c}}` 0/5 → **5/5**, `\sqrt{\frac{a}{b}}`·`\sqrt{\frac{a}{b}}+\sqrt{\frac{c}{d}}`·`\sqrt{a+b}+c`·`\sqrt{a^{2}+b^{2}}`·`\sqrt{x}+\sqrt{y}` 5/5 유지, `\frac{\sqrt{a}}{b}` 5/5(바깥 분수선 가드가 잡음), 게이트 전 그룹 baseline 유지.

## 아직 안 되는 것 (측정 근거)

| 실패 | 실측 | 왜 지금은 못 고치나 |
|---|---|---|
| 한 줄이 아닌 수식의 스타일 (`\frac{\mathcal{C}}{2}`, 대문자가 둘 이상인 식) | 교정하지 않습니다 | 글리프를 읽기 토큰과 맞추려면 "한 덩어리 = 한 토큰"이 성립해야 합니다. 첨자·분수·근호가 있거나 대문자가 둘 이상이면 어느 덩어리가 어느 글자인지 확정할 수 없어 **손대지 않습니다**(그림 근거 없이 추측하지 않음). |
| `\boldsymbol{\beta}` 의 글자 동일성 | bold-accent 5회 중 1회 β→θ | 스타일 문제가 아니라 글자 오독입니다(정규화·굵기 보정을 다 거친 뒤에도 남음). |

## 한 번의 캡처가 지나는 순서

```
ink 게이트(빈 크롭이면 모델 호출 안 함)
→ 읽기(2배 확대, 기본 15초 데드라인 + 1회 재시도)
→ 교차 확인(반전 이미지 2차 읽기, verifyRead)
→ 중첩 분수 재조립(fracFix)
→ 위첨자 재읽기(nestFix)
→ 꼬리 재읽기(tailFix, 중첩 첨자가 있을 때만)
→ 그림에 없는 악센트 제거(accentFix)
→ 굵은 글씨 복구(boldFix, 획 두께) + 대소문자 판정
→ 직립 복구(uprightFix, 글자 기울기 — 미분 d 의 \mathrm)
→ 근호 범위 교정(radicalFix)
→ 안내 문구/프로즈 게이트 → 클립보드
```

이 동작들은 모두 **기본 켜짐이고 설정 창에 스위치가 없습니다** — 측정으로 이득이 확인된 기본값이라 끌 이유가 없고, 스위치를 두면 어떤 조합이 옳은지 사용자가 판단해야 합니다(그래서 설정 창은 동작을 설명하는 예시 카드만 보여 줍니다). 그 실행에서만 끄려면 CLI 플래그(`--no-verify` · `--scale 1` · `--no-bold-fix` · `--no-style-fix` · `--no-warmup` …)를 쓰고, 플래그는 저장값을 덮어쓰지 않습니다.

## 첫 실행 · 타임아웃 · cask 설치

**첫 실행 안내** — 처음 실행할 때 한 번만 뜹니다: 단축키, 인식 엔진(기기 내/네트워크), 화면 기록 권한 상태를 알려주고, 권한이 없으면 바로 설정 화면을 엽니다.

**모델 워밍업** — 앱이 시작되면 작은 이미지로 모델을 미리 한 번 돌립니다(`Warmup`). 측정: 같은 프로세스에서 첫 호출 **0.91초** → 두 번째 **0.19초**, 실제 수식 크롭에서는 2.4초 → 1.3초. 워밍업이 없으면 사용자의 첫 캡처가 그 값을 냅니다. `--no-warmup` 으로 그 실행에서만 끌 수 있습니다(설정 스위치는 없음).

정확히는: 콜드 비용은 **모델 데몬이 아직 안 떠 있을 때**입니다. 데몬이 이미 로드된 상태(예: 바로 재실행)에서는 `--warmup` 이 `cold=0.24s warm=0.21s` 로 나옵니다. 즉 이득은 로그인/부팅 뒤 첫 실행에 집중됩니다.

**모델 타임아웃** — 한 번의 호출에 **15초** 데드라인을 걸고(`AsyncDeadline`), 넘으면 한 번 재시도한 뒤 명확한 메시지로 실패합니다. 예전에는 모델이 멈추면 캡처 HUD가 끝없이 돌았습니다. `--deadline <초>` 로 조정.

**cask 설치** — Homebrew는 경로에 있는 cask 파일을 설치하지 못하므로 `scripts/cask-verify.sh` 가 임시 tap을 만들어 실제로 설치·검증합니다. 검증 항목: 서명 체인, quarantine 제거(postflight), 셀프테스트, 그리고 제거 후 `install.sh` 로 복구.

```
signature: ok / Authority=Apple Development / quarantine: absent / 14/14 checks passed
```

Homebrew는 받은 cask에 quarantine을 붙이고, 그 상태로는 미공증 앱이 실행되지 않습니다. 그래서 cask에 `postflight`로 `xattr -dr com.apple.quarantine` 을 넣었습니다(넣기 전 실측: quarantine PRESENT).

## 회귀 게이트 `./scripts/regress.sh`

지금까지의 개선을 고정하는 안전망. 설치본으로 고정 코퍼스(수식 40 + 중첩분수 10 + 중첩첨자 12 + 스타일 10)를 돌려 `scripts/regress-baseline.json` 보다 낮으면 **exit 1**.

- 각 케이스는 **최대 6회까지 다시 읽되, 맞는 순간 멈춥니다.** 처음에 2회 고정으로 두었더니 아래 두 케이스 때문에 게이트가 대부분의 실행에서 헛경보를 냈습니다(실측 10회):

  | 케이스 | 정답률 | 2회 고정 시 통과율 |
  |---|---|---|
  | `style-mathbf` (굵은 `\mathbf{W}`) | **4/10** | 64% |
  | `nested-simple` (중첩 분수) | 8/10 | 96% |

  지금은 실패한 케이스만 재시도하므로 건강한 코퍼스는 케이스당 1회로 끝나고, 6회를 다 쓰는 케이스는 실제로 불안정한 케이스입니다(실행마다 `재시도: style-mathbf×3 …` 처럼 표시).
- 코퍼스는 `.build/regress/` 에 한 번만 렌더해 재사용
- 스타일 그룹은 `\mathbf` / `\mathrm` / `\mathcal` 가 살아남는지 봅니다 — 굵기·직립 복구가 조용히 망가지면 여기서 걸립니다
- 좋아졌으면 `./scripts/regress.sh --update` 로 기준을 올립니다
- `python3` 는 3.10 이상을 스크립트가 직접 찾습니다(`/usr/bin/python3` 가 3.9인 최소 PATH 환경에서도 동작). `PYTHON_BIN` 으로 지정 가능

## 첨자 블록 다시 읽기 — 깊은 중첩 복구 (기본 켜짐)

`T_{ij}^{k^{l}}` 는 `T_{i j}^{k l}` 로 나옵니다 — 모델이 **중첩 깊이를 잃습니다**. 글자는 다 읽었는데 구조만 사라지므로 프롬프트로는 고쳐지지 않습니다.

그래서 결과에 `^{a b}` 처럼 **여러 토큰이 든 평평한 위첨자 그룹**이 있을 때만:
1. 그림에서 **본문 띠(가장 잉크가 많은 행) 위쪽의 오른쪽 잉크 블록**을 찾아 냅니다(`ImageTools.superscriptRegion`, 중첩 첨자의 사이 간격은 10px 까지 넘어가며 확장)
2. 그 블록만 3·4·5배로 각각 읽어 보고(`k^{l}` 이 나오는 배율이 있음)
3. 토큰이 **순서까지 같고** 첨자만 늘어난 읽기만 채택합니다(`ScriptTail.adoptable`) — 새 기호가 들어오거나 순서가 바뀌면 버립니다

**아래첨자는 이 방법으로 못 고칩니다.** 그림에서 찾을 수 있는 것은 본문 위쪽 잉크뿐이라 `p_{i_{j_{k}}}` → `p_{i j_{k}}` 같은 붕괴는 그대로 남습니다(설계상 `^` 그룹만 대상).

측정:
| | 결과 |
|---|---|
| `T_{ij}^{k^{l}}` (10회) | 8회 정답 (`k^{l}` 복구), 2회 실패 |
| 중첩 첨자 12개 벤치 | 9/12 → **10/12** |
| 40개 수식 전체 경로 | **39/40**, 평균 1.69 s |

## 꼬리 다시 읽기 — 첨자 방향 교정 (기본 켜짐)

한 줄 안에서 모델은 **앞부분의 첨자 층을 뒤까지 끌고 갑니다**. 실제로 `a_{b_{c}} + d^{e^{f}}` 는 8회 모두 `a_{b_{c}} + d^{e_{f}}` 로 나왔는데, 같은 그림을 `+` 앞에서 잘라 읽으면 `d^{e^{f}}` 로 정확했습니다.

그래서 결과에 **첨자 안의 첨자**(`^{…_{…}}` 꼴)가 있을 때만 마지막 넓은 빈 띠 뒤를 다시 읽고(`ScriptTail`), 두 결과가 **`^`/`_` 말고는 완전히 같을 때만** 꼬리를 교체합니다.

안전장치:
- 공통 꼬리가 8자 이상일 때만 (`d^{e_{f}}` vs `d^{e^{f}}` 는 11자 일치)
- 다시 읽은 쪽의 첨자 개수가 **줄어들면 교체하지 않음** — `p_{i j_{k}}` → `p_{i j k}` 처럼 레벨이 사라지는 교체를 막습니다
- 교체는 `^`↔`_` 만 바꿀 수 있어서 새로운 내용이 들어갈 수 없습니다

측정 (40개 수식, 같은 조건에서 기본/tail-fix 연속 실행): 36/40 → **38/40**, 발동 1건(정확히 그 사례), 악화 0건. 12개 중첩 첨자 전용 벤치마크는 9/12 (남은 실패는 3단 중첩 붕괴 `T_{ij}^{k^{l}}` → `k l`, 2단 붕괴 `p_{i j_{k}}`). 기본 경로 평균 1.62 s.

기본 켜짐입니다. 설정 스위치는 없고, `--tail-fix` 는 명시적으로 켜는 플래그입니다(발동 조건이 좁아 악화 0건으로 측정되어 끄는 플래그는 두지 않았습니다). `--recognize` 의 `tail=` 진단값과 로그로 발동 여부를 확인합니다.

## 읽기 전에 2배 확대 (기본값)

모델에 보내기 전에 크롭을 **2배 확대**합니다(`ImageTools.upscaled`, 바이큐빅). 특히 작은 아래첨자·굵은 글씨가 살아납니다.

| 조건 (TeX 렌더 40개, 2회 평균) | 1배 | 2배 |
|---|---|---|
| paper 10pt/200dpi (PDF 크롭) | 67/80 | **75/80** |
| large 18pt (슬라이드) | 70/80 | **74/80** |
| dark 12pt 흰글씨/검은바탕 | 68/80 | **72/80** |
| small 8pt/300dpi (이미 선명) | **75/80** | 71/80 |

이미 선명한 300dpi 렌더에서는 손해가 있어서 `--scale 1` 로 한 실행만 되돌릴 수 있습니다(설정 스위치는 없고 기본값은 2배). 확대는 **모델에 보내는 픽셀에만** 적용되고 근호 검출·크롭 기하·교차 확인 비교에는 원본 좌표를 그대로 씁니다.

전체 40개 기준 paper 정확도는 33/40 → **37/40**, 평균 소요 1.30 → 1.57 s 입니다.

## 두 번 읽어 교차 확인 (기본 켜짐)

한 번 읽은 결과를 그대로 믿으면 **없는 항목을 지어내는** 경우가 있습니다. 실제로 `\frac{\frac{a}{b}}{\frac{c}{d}}` 를 한 번은 `\frac{a}{\frac{b}{c}} = \frac{c}{d}` 로 읽어 없는 등식 항을 만들었습니다.

그래서 결과를 낸 뒤 **뒤집은 이미지**(`ImageTools.inverted`)를 한 번 더 읽고, 두 결과가 같은지 비교합니다(`ReadAgreement`). 비교할 때는 `{\frac12}` vs `\frac{1}{2}`, `\operatorname*{lim}` vs `\lim`, `\mid` vs `|`, `\begin{array}{l l}` vs `{c c}`, `\mathbf{y}` vs `y` 같은 **조판 차이는 같은 것으로** 보고, 기호·대소문자·악센트·구조가 다르면 다르다고 봅니다.

| 항목 | 측정값 (TeX 렌더 수식 40개) |
|---|---|
| 두 읽기가 완전히 동일 | 32/40 |
| 동일한데 정답 | 31/32 |
| 불일치 경고 | 7/40 (17.5%) |
| 경고 중 첫 읽기가 실제 오답 | 5/7 (정밀도 71%) |
| 오답 중 경고로 잡힌 비율 | 5/7 (재현율 71%) |
| 추가 비용 | +0.24 s (1.30 s → 1.54 s) |

불일치일 때 앱은 **첫 결과를 복사하되** 미리보기에 `두 번 읽었을 때 결과가 다릅니다 — 확인 후 사용하세요` 와 `두 번째 읽기: …` 를 함께 보여줍니다. 둘 중 어느 쪽이 맞는지 자동으로 고르지는 않습니다 — 측정해 보면 첫 읽기가 맞은 경우(2/7)와 두 번째가 맞은 경우(4/7)가 갈려서, 규칙으로 정하면 오히려 틀린 쪽을 고르게 됩니다.

`--no-verify` 로 한 실행만 끌 수 있습니다(설정 스위치는 없고 기본값은 켜짐).

## Apple Intelligence가 꺼져 있을 때

기본 엔진이 온디바이스 모델 하나뿐이라, 시스템 설정에서 Apple Intelligence가 꺼져 있으면 앱이 아무것도 하지 못합니다. 그 상태에서는 메뉴 막대에 `⚠️ Apple Intelligence를 켜야 인식됩니다 — 설정 열기` 항목이 뜨고, 설정 창도 같은 안내로 바뀝니다(툴팁에 `사용 불가: …` 사유 표시). 상태는 `SystemLanguageModel.default.isAvailable` 로 판단하며 `--recognize` 는 기존처럼 명확한 오류를 냅니다.

## 한계

- 그림 보정으로도 다 안 됩니다(2026-12-12 측정). `\vec` 는 다크·18pt 모두 **0/5** — 화살표가 글자와 닿아 한 성분으로 붙으면 악센트 후보가 되지 못합니다(`\vec{v} \cdot \vec{w}` → `v \cdot w`). 18pt 는 35/40 으로 아직 가장 낮습니다: 악센트가 **둘 이상**인 식에서 두 번째 표시를 되살리지 못하고(`accent-hat` 0/5, 읽기에 이미 `\hat` 주장이 있어 추가 단계가 통째로 물러섭니다), `script-nested` 는 위첨자 중첩이 평평해지며, `frac-nested` 는 3/5 입니다. `c^2`→`C^2` 같은 대소문자 혼동은 모델 쪽 오독이라 남아 있습니다(`--no-bold-fix` 로도 그대로).
- macOS 14+ (ScreenCaptureKit `SCScreenshotManager` 요구). macOS 26/27에서 개발·검증했습니다.
- 화면 기록 권한은 사용자가 직접 켜야 합니다. 앱이 대신 켤 수 없습니다.
- 외부 AI를 고르지 않는 한 수식 이미지는 기기 밖으로 나가지 않습니다(`applemodel`). `openai`/`codex`를 고르면 이미지·프롬프트가 전송됩니다.
- Apple Vision OCR 기반 경로는 2026-11-16 사용자 결정으로 제거했습니다. 근호 범위 0/20, 근호 존재 11/22 누락, 수식/산문 게이트 재현율 12~21/30으로 측정되어 섞어도 이득이 없었고, "AI를 쓰지 않는 오프라인 옵션"도 함께 없앴습니다(이력은 커밋에 남아 있음).
- Developer ID가 없으므로 `spctl --assess` 는 실패합니다. 이는 정상이며 quarantine이 없는 설치 경로(Homebrew/스크립트)에서는 실행에 영향이 없습니다.
- `\mathrm{pos}` 처럼 upright 인자 안에 글자 사이 공백이 섞여 오면(`{\mathrm{ p o s }}`) 공백을 붙여서 복사합니다. 수식 모드에서는 어차피 무시되는 공백이라 결과는 같고, 붙여넣은 텍스트만 읽기 쉬워집니다. `\text{...}` 안의 공백은 실제 내용이라 건드리지 않습니다.
- 미리보기는 TeX가 아니라 **미니 LaTeX 렌더러**입니다. 지원: `\frac`, `\sqrt`, `^{}`/`_{}`, `\left(\right)`, `pmatrix`/`array`, `\mathbf`(굵게), `\mathrm`/`\text`, `\mathcal`(스크립트), `\hat` `\bar` `\tilde` `\vec` `\dot` `\overline`, 그리스 문자·연산자 기호. 모르는 명령은 빨간 대체 표시와 경고 문구로 알려줍니다(정확한 조판은 아닙니다). 지원 목록은 `MiniLatex.symbolMap` 에 있고, 실제 인식 결과에 나오는 기호(`\ell`·`\prime`·`\mathbb`·`\varphi`·`\top`·`\circ` 등)는 단위 테스트가 `unknown` 0개로 고정합니다.

## 라이선스

MIT — [LICENSE](LICENSE).
