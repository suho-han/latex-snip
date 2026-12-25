# LaTeXSnip — CLI

앱 번들 안의 실행 파일이 그대로 CLI 로 동작합니다(테스트·자동화용). 전체 플래그는 `LaTeXSnip --help`.

## 옵션

앱 번들 안의 실행 파일이 그대로 CLI 로 동작합니다(테스트·자동화용). 전체 목록은 `--help`.

    LaTeXSnip --recognize formula.png --copy        # 파일 → LaTeX → 클립보드
    LaTeXSnip --simulate-snip screen.png --rect 300,190,900,280 --scale 2 --copy
    LaTeXSnip --render out.png --latex "\frac{1}{2}"   # 미리보기 렌더러로 PNG
    LaTeXSnip --update-check [--json] | --update-apply
    LaTeXSnip --permission | --selftest | --version | --help
    LaTeXSnip --backend applemodel|openai|codex --prompt "..."
    LaTeXSnip --recognize f.png --no-fix --no-verify --scale 1     # 이 실행에서만 보정/교차확인/배율 변경
    LaTeXSnip --ink-stats f.png | --bold-stats | --accent-stats | --upright-stats | --radical-stats | --style-stats
    LaTeXSnip --demo-menu --snapshot m.png | --demo-settings [--advanced] --snapshot s.png | --demo-list --snapshot l.png | --demo-ui

`--recognize` 는 `verify=same|diff|off`, `tail=flipped<n>|none`, `note=`, `raw=`, `prose=` 를 stderr 로 알려줍니다.
