# LaTeXSnip — CLI

앱 번들 안의 실행 파일이 그대로 CLI 로 동작합니다(테스트·자동화용). 전체 플래그는 `LaTeXSnip --help`.

## 옵션

앱 번들 안의 실행 파일이 그대로 CLI 로 동작합니다(테스트·자동화용). 전체 목록은 `--help`.

    LaTeXSnip --recognize formula.png --copy        # 파일 → LaTeX → 클립보드
    LaTeXSnip --simulate-snip screen.png --rect 300,190,900,280 --scale 2 --copy
    LaTeXSnip --render out.png --latex "\frac{1}{2}"   # 미리보기 렌더러로 PNG
    LaTeXSnip --update-check [--json] | --update-apply
    LaTeXSnip --permission | --selftest | --version | --help
    LaTeXSnip --backend applemodel|pix2text|codex|openai --prompt "..."
    LaTeXSnip --download-model                      # Pix2Text MFR 1.5 모델 내려받기 (설치되면 exit 0)
    LaTeXSnip --recognize f.png --no-fix --no-verify --scale 1     # 이 실행에서만 보정/교차확인/배율 변경
    LaTeXSnip --ink-stats f.png | --bold-stats | --accent-stats | --upright-stats | --radical-stats | --style-stats
    LaTeXSnip --demo-menu --snapshot m.png | --demo-settings [--advanced] [--engine <name>] --snapshot s.png | --demo-list --snapshot l.png | --demo-ui

`--recognize` 는 `verify=same|diff|off`, `tail=flipped<n>|none`, `note=`, `raw=`, `prose=` 를 stderr 로 알려줍니다.

`openai` 는 앱의 **Custom API** 입니다. ⚠️ `codex`/`openai` 는 이미지가 외부로 전송될 수 있습니다.

`--download-model` 은 MIT 라이선스 모델을 Hugging Face 에서, ONNX Runtime 을 GitHub 에서 받아 `~/Library/Application Support/LaTeXSnip/pix2text-mfr-1.5` 에 설치합니다. 진행률은 10% 단위로 stderr 에 나옵니다. 환경 변수 `LATEXSNIP_MODEL_DIR` 로 모델 폴더를 바꿀 수 있습니다.
