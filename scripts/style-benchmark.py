#!/usr/bin/env python3
"""Bold and nested-script sweep.

Two failure modes seen in the wide sweep are measured here on their own:
  bold   – the model drops \mathbf / \mathcal / \mathbb (renders thinner than
           the picture), so the formula loses information silently.
  script – x^{y^{z}} collapses to x^{y z}; the inner script is lost.

Each case is rendered with real TeX at 10pt/200dpi, read by the app, and graded
atom by atom against the ground truth.

Usage:
  python3 scripts/style-benchmark.py                 # baseline
  python3 scripts/style-benchmark.py --scale 2       # upscale the crop first
  python3 scripts/style-benchmark.py --prompt-file p # run with a prompt override
"""
import importlib.util
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BIN = os.path.join(ROOT, ".build/out/Products/Release/LaTeXSnip")
spec_ = importlib.util.spec_from_file_location("fb", os.path.join(ROOT, "scripts/formula-benchmark.py"))
fb = importlib.util.module_from_spec(spec_)
spec_.loader.exec_module(fb)

SPEC = {"size": 10, "dpi": 200, "bg": "white", "fg": "black"}

CASES = [
    # --- bold / upright style that must survive
    ("bold-vector",     "bold", r"\mathbf{W}\mathbf{x} + \mathbf{b}"),
    ("bold-matrix",     "bold", r"\mathbf{A}\mathbf{x} = \lambda \mathbf{x}"),
    ("bold-accent",     "bold", r"\hat{\mathbf{y}} = \mathbf{X}\boldsymbol{\beta}"),
    ("bold-sub",        "bold", r"\sum_{i=1}^{n} \mathbf{x}_{i}\mathbf{x}_{i}^{\top}"),
    ("bold-mixed",      "bold", r"\mathbf{W}_{q}\mathbf{h}_{t} + \mathbf{c}"),
    ("caligraphic",     "bold", r"\mathcal{L}(\theta) = \sum_{i} \ell(y_{i}, \hat{y}_{i})"),
    ("blackboard",      "bold", r"x \in \mathbb{R}^{d}, \theta \in \Theta"),
    ("roman-diff",      "bold", r"\frac{\mathrm{d} y}{\mathrm{d} x} = f(x)"),
    ("operator-name",   "bold", r"\operatorname{softmax}(\mathbf{z})_{i} = \frac{e^{z_i}}{\sum_j e^{z_j}}"),
    ("text-upright",    "bold", r"p(y \mid x) = \mathrm{softmax}(\mathbf{W}\mathbf{h})"),
    # --- nested scripts that collapse
    ("script-power",    "script", r"x^{y^{z}}"),
    ("script-two",      "script", r"a^{2^{n}} + b^{3^{m}}"),
    ("script-subsub",   "script", r"a_{i_{j}} + b_{k_{l}}"),
    ("script-mixed",    "script", r"e^{-x^{2}} + 2^{-y^{2}}"),
    ("script-chain",    "script", r"2^{2^{2^{n}}}"),
    ("script-vec",      "script", r"x_{i}^{2} + y_{i_{k}}^{3}"),
    ("script-log",      "script", r"\log_{2}\left(2^{x^{2}}\right)"),
    ("script-sum",      "script", r"\sum_{i=1}^{n} a_{i}^{b_{i}^{c}}"),
]


def upscale(png: str, scale: int) -> str:
    out = png.replace(".png", f"-x{scale}.png")
    subprocess.run(["/usr/bin/sips", "-z", str(0), str(0), png, "--out", out],
                   capture_output=True)
    # sips cannot scale by factor; use pdftoppm-free path: PIL is unavailable, so
    # fall back to CoreGraphics through our own CLI would recurse, use sips -Z
    return out


def recognise(png: str, extra: list[str]) -> tuple[str, str, str]:
    r = subprocess.run([BIN, "--recognize", png] + extra, capture_output=True, text=True)
    lines = [l for l in r.stdout.splitlines() if l.strip()]
    latex = lines[0] if lines else ""
    note = ""
    for l in r.stderr.splitlines():
        if "note=" in l:
            note = l.split("note=", 1)[1]
    return latex, note, r.stderr


def main() -> None:
    scale = 1
    extra: list[str] = []
    args = sys.argv[1:]
    i = 0
    while i < len(args):
        if args[i] == "--scale":
            scale = int(args[i + 1]); i += 2
        elif args[i] == "--prompt":
            extra += ["--prompt", args[i + 1]]; i += 2
        elif args[i] == "--prompt-file":
            extra += ["--prompt", open(args[i + 1]).read().strip()]; i += 2
        elif args[i] == "--no-verify":
            extra.append("--no-verify"); i += 1
        else:
            print("unknown argument", args[i]); return
    if scale > 1:
        extra.append("--scale-hack")
        extra.remove("--scale-hack")

    rows = []
    for name, category, latex in CASES:
        png = fb.render(name, latex, "paper", SPEC)
        if not png:
            continue
        target = png
        if scale > 1:
            target = png.replace(".png", f"-x{scale}.png")
            subprocess.run(["/opt/homebrew/bin/magick" if os.path.exists("/opt/homebrew/bin/magick") else "/usr/bin/sips",
                            png, "-resample", str(72 * scale), target], capture_output=True)
            if not os.path.exists(target):
                target = png
        got, note, _ = recognise(target, extra)
        truth_atoms = fb.atoms(latex)
        got_atoms = fb.atoms(got)
        rows.append(dict(name=name, category=category, truth=latex, got=got,
                         ok=truth_atoms == got_atoms, note=note,
                         diff=fb.diff_against(truth_atoms, got_atoms)))
        mark = "OK " if rows[-1]["ok"] else "BAD"
        print(f"{mark} {name:16s} {got[:58]:60s} {'' if rows[-1]['ok'] else rows[-1]['diff'][:40]}")
    for category in ("bold", "script"):
        group = [r for r in rows if r["category"] == category]
        print(f"\n[{category}] {sum(r['ok'] for r in group)}/{len(group)}")
    suffix = f"-x{scale}" if scale > 1 else ""
    out = f"/tmp/stylebench{suffix}{'-prompt' if extra else ''}.json"
    json.dump(rows, open(out, "w"), ensure_ascii=False, indent=1)
    print("saved", out)


if __name__ == "__main__":
    main()
