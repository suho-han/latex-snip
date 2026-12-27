# LaTeXSnip — CLI

The executable inside the app bundle is also a CLI (for tests and automation). `LaTeXSnip --help` lists every flag.

## Options

The executable inside the app bundle is also a CLI (for tests and automation). `--help` lists everything.

    LaTeXSnip --recognize formula.png --copy        # file → LaTeX → clipboard
    LaTeXSnip --simulate-snip screen.png --rect 300,190,900,280 --scale 2 --copy
    LaTeXSnip --render out.png --latex "\frac{1}{2}"   # PNG from the preview renderer
    LaTeXSnip --update-check [--json] | --update-apply
    LaTeXSnip --permission | --selftest | --version | --help
    LaTeXSnip --backend applemodel|pix2text|codex|openai --prompt "..."
    LaTeXSnip --download-model                      # download the Pix2Text MFR 1.5 model (exit 0 once installed)
    LaTeXSnip --recognize f.png --no-fix --no-verify --scale 1     # change repair/cross-check/scale for this run
    LaTeXSnip --ink-stats f.png | --bold-stats | --accent-stats | --upright-stats | --radical-stats | --style-stats
    LaTeXSnip --demo-menu --snapshot m.png | --demo-settings [--advanced] [--engine <name>] --snapshot s.png | --demo-list --snapshot l.png | --demo-ui

`--recognize` reports `verify=same|diff|off`, `tail=flipped<n>|none`, `note=`, `raw=` and `prose=` on stderr.

`openai` is **Custom API** in the app. ⚠️ With `codex`/`openai` the image may be sent outside your Mac.

`--download-model` fetches the MIT-licensed model from Hugging Face and ONNX Runtime from GitHub into `~/Library/Application Support/LaTeXSnip/pix2text-mfr-1.5`, printing progress to stderr in 10% steps. The environment variable `LATEXSNIP_MODEL_DIR` overrides the model folder.
