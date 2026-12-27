# LaTeXSnip

<https://github.com/suho-han/latex-snip> · [English](README.en.md)

화면에 있는 수식을 **단축키 한 번, 클릭 두 번**으로 LaTeX 로 만들어 클립보드에 넣는 macOS 메뉴 막대 앱입니다.
서명·공증·설치 파일 없이 바로 실행됩니다.

    ⌘⇧X  →  화면이 얼어붙음  →  첫 클릭(시작점) + 둘째 클릭(끝점)  →  LaTeX가 클립보드에

## 화면

<img src="docs/images/menu.png" width="220" alt="메뉴 막대 패널"> <img src="docs/images/preview.png" width="330" alt="복사 후 미리보기"> <img src="docs/images/action-bar.png" width="330" alt="선택 후 액션 바">

메뉴 막대 패널 · 복사 직후 미리보기(배지가 클립보드 상태를 알려 줍니다) · 선택 후 `변환 ⏎ / 다시 선택 R / 취소 Esc`

<details>
<summary>설정 창 · 예시 카드 · 첫 실행 안내</summary>

<img src="docs/images/settings.png" width="520" alt="설정 창">

<img src="docs/images/settings-advanced.png" width="520" alt="설정 창 고급 ▸ 인식 동작">

**고급 ▸ 인식 동작** — 동작마다 입력(논문 크롭)/출력(모델이 돌려준 결과) 카드가 붙어 있고, 2.6초마다 `지금`(그 동작으로 읽은 결과)과 `빼면`(그 동작 없이 읽은 결과)을 오갑니다.

<img src="docs/images/first-run.png" width="420" alt="첫 실행 안내">

</details>

## 설치

[릴리스 페이지](https://github.com/suho-han/latex-snip/releases/latest)에서 zip 을 받아 풀고 quarantine 만 제거하면 됩니다.

    curl -L -o /tmp/LaTeXSnip.zip https://github.com/suho-han/latex-snip/releases/latest/download/LaTeXSnip-0.1.0.zip
    unzip /tmp/LaTeXSnip.zip -d /Applications
    xattr -dr com.apple.quarantine /Applications/LaTeXSnip.app && open /Applications/LaTeXSnip.app

Homebrew 로도 설치할 수 있습니다: `brew install --cask suho-han/tap/latexsnip`

다른 설치 방법과 서명·권한 설명은 **[docs/install.md](docs/install.md)** 에 있습니다.

## 사용

- **⌘⇧X** 를 누르면 화면이 얼어붙습니다. 수식이 보이는 부분을 **두 번 클릭**하고 Enter — 결과가 클립보드에 복사되고 미리보기로 확인합니다.
- 변환을 기다릴 필요가 없습니다. 이어서 캡처하면 순서대로 변환하고, 여러 개면 **목록**으로 보여 줍니다. 수식을 누르면 복사됩니다.
- 메뉴 막대 `∫` — 수식 캡처 · 마지막 결과 복사/미리보기 · 최근 변환 · 업데이트 확인 · 설정 · 종료.
- 엔진은 설정에서 고릅니다: **Apple Intelligence**(기본) · **Pix2Text MFR 1.5** · **Codex 구독** · **Custom API**. 앞의 둘은 **기기 안에서만** 인식합니다.
- ⚠️ **Codex 구독**과 **Custom API** 를 고르면 캡처한 수식 이미지가 외부로 전송될 수 있습니다. 외부 AI 는 설정에서 직접 고를 때만 호출됩니다.
- 결과가 이상하면 미리보기의 **다시 선택**으로 같은 화면에서 바로 다시 잡으면 됩니다.
- 인식 보정은 늘 켜져 있습니다 — 무엇을 고치는지는 설정 ▸ **고급** 의 예시 카드로 볼 수 있습니다.

메뉴·설정·엔진·인식 동작 표는 **[docs/usage.md](docs/usage.md)** 에 있습니다.

## 업데이트

앱이 6시간마다 새 릴리스를 스스로 확인하고, 있으면 내려받아 서명·버전·체크섬을 검증한 뒤 교체합니다.
메뉴 ▸ **업데이트 확인** 으로 바로 확인할 수 있습니다. 설정 ▸ **업데이트** 에는 마지막으로 확인한 릴리스의 **릴리스 노트**가 읽기 전용으로 있고, 옆의 **GitHub 저장소** 버튼이 저장소 페이지를 엽니다. 규칙 전체는 **[docs/updates.md](docs/updates.md)**.

## 화면 기록 권한이 계속 물어볼 때

1. 설정 ▸ **고급** ▸ **권한 초기화**
2. 시스템 설정 > 개인정보 보호 및 보안 > 화면 기록 에서 LaTeXSnip 켜기
3. 메뉴 ▸ **다시 시작** (권한은 실행 중인 앱에 바로 반영되지 않습니다)

왜 이런 일이 생기는지는 **[docs/install.md](docs/install.md)** 에 설명해 두었습니다.

## 한계

- 악센트가 둘 이상 겹친 수식, 18pt 큰 글씨의 중첩 분수·첨자는 아직 틀릴 수 있습니다.
- 기본 엔진은 Apple Intelligence 가 꺼져 있으면 인식하지 못합니다(설정에서 다른 엔진을 고를 수 있습니다).
- macOS 14+ 에서 동작합니다. 화면 기록 권한은 사용자가 직접 켜야 합니다.

측정 근거와 남은 실패는 **[docs/reference.md](docs/reference.md)** 에 있습니다.

## 문서

| 문서 | 내용 |
|---|---|
| [docs/usage.md](docs/usage.md) | 메뉴·설정·인식 엔진·인식 동작 표 |
| [docs/install.md](docs/install.md) | 설치 네 가지 경로, 서명·권한, 첫 실행 |
| [docs/updates.md](docs/updates.md) | 자동 업데이트 규칙과 릴리스 |
| [docs/cli.md](docs/cli.md) | 명령줄 옵션 |
| [docs/development.md](docs/development.md) | 파일 구조·개발·회귀 게이트 |
| [docs/reference.md](docs/reference.md) | 인식 원리와 실측 |

## 라이선스

MIT — [LICENSE](LICENSE).
