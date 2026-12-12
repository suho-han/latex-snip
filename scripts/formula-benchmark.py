#!/usr/bin/env python3
"""Failure-mode sweep for LaTeXSnip.

Renders a wide variety of formulas with real TeX, then asks the on-device model
to transcribe them. Each result is graded atom by atom against the ground truth
so that failures can be grouped into classes instead of judged one by one.

Variants per formula:
  paper  – 10pt black on white, 200 DPI (what a PDF crop looks like)
  small  – 8pt (a crop taken far from the screen / zoomed out page)
  large  – 18pt (a presentation slide)
  dark   – 12pt white on black (dark-mode PDF viewer, IDE)

Usage: python3 scripts/formula-benchmark.py [--variants paper,dark] [--only <substr>]
"""
from __future__ import annotations
import json
import os
import re
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BIN = os.path.join(ROOT, ".build/out/Products/Release/LaTeXSnip")
OUT = "/tmp/formulabench"
PDFLATEX = "/Library/TeX/texbin/pdflatex"
PDFTOPPM = "/opt/homebrew/bin/pdftoppm"

# name, category, latex
CASES = [
    # --- radicals
    ("sqrt-simple",        "radical", r"\sqrt{a+b}\,c"),
    ("sqrt-diffusion",     "radical", r"\sqrt{1-\beta_t}\,x_{t-1}"),
    ("sqrt-nested",        "radical", r"\sqrt{1+\sqrt{x}}"),
    ("sqrt-frac",          "radical", r"\frac{1}{\sqrt{2\pi\sigma^2}}e^{-\frac{(x-\mu)^2}{2\sigma^2}}"),
    # --- fractions
    ("frac-simple",        "fraction", r"\frac{a+b}{c-d}"),
    ("frac-nested",        "fraction", r"\frac{\frac{a}{b}}{\frac{c}{d}}"),
    ("frac-limit",         "fraction", r"\lim_{n\to\infty}\left(1+\frac{1}{n}\right)^n"),
    ("frac-derivative",    "fraction", r"\frac{\partial L}{\partial \theta}"),
    # --- sums / integrals
    ("sum-index",          "operator", r"\sum_{i=1}^{n} x_i^2"),
    ("sum-frac",           "operator", r"\sum_{k=0}^{\infty}\frac{(-1)^k}{2k+1}"),
    ("integral-limits",    "operator", r"\int_{0}^{1} f(x)\,dx"),
    ("integral-frac",      "operator", r"\int_{-\infty}^{\infty}\frac{1}{\sqrt{2\pi}}e^{-x^2/2}\,dx"),
    ("prod-limits",        "operator", r"\prod_{i=1}^{n} p(x_i)"),
    # --- accents and decorations
    ("accent-bar",         "accent", r"\sqrt{\bar{\alpha}_t}\,x_0"),
    ("accent-hat",         "accent", r"\hat{y} = \frac{1}{n}\sum_{i=1}^{n}\hat{y}_i"),
    ("accent-tilde",       "accent", r"\tilde{x} \sim \mathcal{N}(0, 1)"),
    ("accent-vec",         "accent", r"\vec{v}\cdot\vec{w}"),
    # --- scripts
    ("script-simple",      "script", r"x_i^2 + y_j^2 = z_k^2"),
    ("script-nested",      "script", r"a_{b_{c}} + d^{e^{f}}"),
    ("script-prime",       "script", r"f'(x) = \lim_{h\to 0}\frac{f(x+h)-f(x)}{h}"),
    # --- delimiters / matrices
    ("matrix-pmat",        "delimiter", r"\begin{pmatrix} a & b \\ c & d \end{pmatrix}"),
    ("matrix-det",         "delimiter", r"\det\begin{pmatrix} a & b \\ c & d \end{pmatrix} = ad - bc"),
    ("delim-set",          "delimiter", r"\left\{ x \in \mathbb{R} \mid x > 0 \right\}"),
    ("delim-norm",         "delimiter", r"\|\mathbf{x}\|_2 = \sqrt{\sum_{i} x_i^2}"),
    # --- bold / roman / calligraphic
    ("style-mathcal",      "style", r"\mathcal{L} = \sum_{i} \ell(y_i, \hat{y}_i)"),
    ("style-mathbf",       "style", r"\mathbf{W}\mathbf{x} + \mathbf{b}"),
    ("style-roman",        "style", r"p(y \mid x) = \mathrm{softmax}(Wx)"),
    ("style-text",         "style", r"x \text{ where } x > 0"),
    # --- relations and logic
    ("rel-chain",          "relation", r"a \leq b < c \Rightarrow a < c"),
    ("rel-approx",         "relation", r"q(x_t \mid x_0) \approx \mathcal{N}(0, I)"),
    ("rel-set",            "relation", r"S = \{(i, j) \mid i \in A, j \in B\}"),
    # --- multi-part / tags
    ("tag-equation",       "context", r"L = -\sum_i y_i \log p_i , \quad (3)"),
    ("multi-part",         "context", r"z = W x + b, \qquad a = \sigma(z)"),
    ("text-inline",        "context", r"\lambda_t = 1 - \beta_t \text{ for all } t"),
    # --- greek-heavy
    ("greek-mix",          "greek", r"\alpha\beta\gamma\delta\epsilon\theta\lambda\mu\sigma\omega"),
    ("greek-formula",      "greek", r"\mu = \frac{1}{n}\sum_{i=1}^{n}x_i, \quad \sigma^2 = \frac{1}{n}\sum_{i=1}^{n}(x_i-\mu)^2"),
    # --- big / small structures
    ("big-cases",          "structure", r"f(x) = \begin{cases} 1 & x > 0 \\ 0 & x \leq 0 \end{cases}"),
    ("big-limits",         "structure", r"\lim_{n \to \infty} \frac{1}{n}\sum_{k=1}^{n} a_k"),
    ("big-binom",          "structure", r"\binom{n}{k} = \frac{n!}{k!(n-k)!}"),
    ("deep-frac",          "structure", r"\frac{\partial^2 u}{\partial t^2} = c^2 \frac{\partial^2 u}{\partial x^2}"),
]

VARIANTS = {
    "paper": dict(size=10, fg="black", bg="white", dpi=200),
    "small": dict(size=8, fg="black", bg="white", dpi=200),
    "large": dict(size=18, fg="black", bg="white", dpi=200),
    "dark": dict(size=12, fg="white", bg="black", dpi=200),
}

ACCENTS = {"\\bar", "\\overline", "\\hat", "\\widehat", "\\tilde", "\\widetilde",
           "\\ddot", "\\dot", "\\vec", "\\acute", "\\grave", "\\check", "\\breve"}
SPACING = {"\\,", "\\;", "\\:", "\\!", "\\ ", "\\quad", "\\qquad", "\\!"}
DROP = {"\\left", "\\right", "\\big", "\\Big", "\\bigl", "\\bigr", "\\\\", "~", "\\prime"}

# spellings that mean the same thing
SYNONYM = {
    "\\operatorname*": "\\operatorname", "\\text": "\\mathrm", "\\boldsymbol": "\\mathbf",
    "\\overline": "\\bar", "\\widetilde": "\\tilde", "\\widehat": "\\hat",
    "\\rightarrow": "\\to", "\\Rightarrow": "\\to", "\\mid": "|", "\\vert": "|",
    "\\{": "(", "\\}": ")", "\\lbrace": "(", "\\rbrace": ")",
    "\\cdot": "*", "\\times": "*", "\\ldots": "...", "\\cdots": "...", "\\dots": "...",
    "\\approx": "~", "\\sim": "~", "\\leq": "<=", "\\le": "<=", "\\geq": ">=",
    "\\ge": ">=", "\\neq": "!=",
}

# matrix-like environments become their delimiters; inner environments vanish
ENVIRONMENTS = [
    ("pmatrix", "(", ")"), ("bmatrix", "[", "]"), ("vmatrix", "|", "|"),
    ("Bmatrix", "{", "}"), ("cases", "\\{", ""), ("matrix", "", ""),
    ("array", "", ""), ("aligned", "", ""), ("align", "", ""), ("split", "", ""),
]


OPERATOR_NAMES = ["lim", "det", "max", "min", "arg", "exp", "log", "sup", "inf", "Pr"]


def canonical(latex: str) -> str:
    # "\right." / "\right," only carry the invisible delimiter
    latex = re.sub(r"\\right\s*[.,]", "", latex)
    latex = re.sub(r"\\left\s*([.])", "", latex)
    text = re.sub(r"\^\s*\{\s*\\prime\s*\}", "'", latex)
    text = re.sub(r"\^\s*\\prime", "'", text)
    for name in OPERATOR_NAMES:
        text = re.sub(r"\\operatorname\*?\{\s*" + name + r"\s*\}", lambda _m, n=name: "\\" + n, text)
    text = re.sub(r"\\operatorname\*?\{", lambda _m: "\\mathrm{", text)
    for env, opening, closing in ENVIRONMENTS:
        text = re.sub(r"\\begin\{" + env + r"\}\s*(\{[^}]*\})?", " " + opening + " ", text)
        text = re.sub(r"\\end\{" + env + r"\}", " " + closing + " ", text)
    return text


STYLE_COMMANDS = {"\\mathbf", "\\mathcal", "\\mathbb", "\\mathrm",
                  "\\mathit", "\\boldsymbol", "\\mathsf", "\\mathtt"}


def expand_style_groups(latex: str) -> str:
    r"""`\mathbf{Wh}` and `\mathbf{W}\mathbf{h}` mean the same thing.

    Without this the atom comparison calls a correct reading wrong: the model
    writes the two bold letters as one group, the ground truth writes them as
    two. Expanding multi-letter style groups to one group per letter keeps the
    bold/plain distinction (which is the point of the bold cases) while removing
    the innermost-brace noise that is not a recognition error.
    """
    for command in STYLE_COMMANDS:
        pattern = re.compile(re.escape(command) + r"\{([A-Za-z]{2,4})\}")

        def split(match: "re.Match[str]", command: str = command) -> str:
            letters = match.group(1)
            return "".join(command + "{" + ch + "}" for ch in letters)

        latex = pattern.sub(split, latex)
    return latex


def collapse_nested_bold(latex: str) -> str:
    r"""`\mathbf{\boldsymbol{\beta}}` and `\boldsymbol{\beta}` are the same.

    The model sometimes wraps a bold symbol in a second bold command (2 of 10
    reads on `bold-accent`). Both mean "bold", so the extra layer is noise, not a
    different letter — grading it as a miss cost a correct reading.
    """
    for _ in range(2):
        latex = re.sub(r"\\mathbf\{\\boldsymbol\{([^{}]*)\}\}", r"\\boldsymbol{\1}", latex)
        latex = re.sub(r"\\boldsymbol\{\\mathbf\{([^{}]*)\}\}", r"\\boldsymbol{\1}", latex)
    return latex


def strip_redundant_wrapper(latex: str) -> str:
    r"""`{\frac{a}{b}}` is `\frac{a}{b}`: a brace that wraps the whole formula
    and carries no style command of its own adds nothing."""
    stripped = latex.strip()
    while stripped.startswith("{") and stripped.endswith("}"):
        inner = stripped[1:-1]
        depth = 0
        balanced = True
        for index, ch in enumerate(inner):
            if ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
                if depth < 0:
                    balanced = False
                    break
            if depth == 0 and index < len(inner) - 1:
                balanced = False
                break
        if not balanced or depth != 0:
            break
        if re.match(r"\s*\\[A-Za-z]+", inner) is None:
            break
        stripped = inner.strip()
    return stripped


def atoms(latex: str, keep_spacing: bool = False) -> list[str]:
    """Commands and single characters; braces, \\left/\\right and spacing dropped."""
    latex = collapse_nested_bold(strip_redundant_wrapper(expand_style_groups(canonical(latex))))
    out, i = [], 0
    while i < len(latex):
        ch = latex[i]
        if ch in "{}" or ch.isspace():
            i += 1
            continue
        if ch == "\\":
            j = i + 1
            while j < len(latex) and latex[j].isalpha():
                j += 1
            tok = latex[i:j] if j > i + 1 else latex[i:i + 2]
            i = j if j > i + 1 else i + 2
            if i < len(latex) and latex[i] == "*":      # \operatorname*
                tok += "*"
                i += 1
            if tok == "\\operatorname*":
                tok = "\\operatorname"
            tok = SYNONYM.get(tok, tok)
            if tok in DROP:
                continue
            if tok in SPACING and not keep_spacing:
                continue
            out.append(tok)
            continue
        if ch in "~'":
            i += 1
            continue
        out.append(ch)
        i += 1
    return normalize_scripts(out)


def normalize_scripts(tokens: list[str]) -> list[str]:
    """`x^{t}_{i}` and `x_{i}^{t}` are the same formula.

    TeX lets the scripts be written in either order; the picture cannot tell
    them apart. Grading used to call the flipped order a miss, which made
    `mixed-bold` fail 5/5 on a correct reading (and made the gate spend its six
    retries re-reading a case that was already right).
    """
    out: list[str] = []
    i = 0
    while i < len(tokens):
        if tokens[i] not in "^_":
            out.append(tokens[i])
            i += 1
            continue
        pairs: list[tuple[str, str]] = []
        while i + 1 < len(tokens) and tokens[i] in "^_":
            pairs.append((tokens[i], tokens[i + 1]))
            i += 2
        # 같은 글자에 붙은 스크립트는 순서를 무시한다
        for marker, value in sorted(pairs):
            out.append(marker)
            out.append(value)
    return out


def content(latex: str) -> list[str]:
    """Characters and style commands only: what the image actually contains."""
    structural = {"\\frac", "\\sqrt", "\\sum", "\\prod", "\\int", "\\lim", "\\binom",
                  "\\partial", "\\operatorname", "\\begin", "\\end", "\\det", "\\max", "\\min"}
    return [a for a in atoms(latex) if a not in structural]


def render(name: str, latex: str, variant: str, spec: dict) -> str | None:
    d = os.path.join(OUT, variant)
    os.makedirs(d, exist_ok=True)
    color = ""
    if spec["bg"] != "white":
        color = (f"\\usepackage{{xcolor}}\n\\pagecolor{{{spec['bg']}}}\n"
                 f"\\color{{{spec['fg']}}}\n")
    tex = ("\\documentclass[border=4pt]{standalone}\n"
           "\\usepackage{amsmath,amssymb}\n" + color +
           "\\begin{document}\n"
           f"\\fontsize{{{spec['size']}}}{{{spec['size'] + 2}}}\\selectfont\n"
           "$" + latex + "$\n" + "\\end{document}\n")
    src = os.path.join(d, name + ".tex")
    open(src, "w").write(tex)
    r = subprocess.run([PDFLATEX, "-interaction=nonstopmode", "-halt-on-error", name + ".tex"],
                       cwd=d, capture_output=True, text=True)
    if r.returncode != 0:
        print("  !! TeX failed", name, variant, r.stdout[-200:].replace("\n", " "))
        return None
    png = os.path.join(d, name + ".png")
    subprocess.run([PDFTOPPM, "-png", "-r", str(spec["dpi"]), "-singlefile",
                    os.path.join(d, name + ".pdf"), os.path.join(d, name)], check=True)
    return png


def recognise(png: str) -> tuple[str, str]:
    r = subprocess.run([BIN, "--recognize", png], capture_output=True, text=True)
    lines = [l for l in r.stdout.splitlines() if l.strip()]
    latex = lines[-1].strip() if lines else ""
    note = ""
    for l in r.stderr.splitlines():
        if "note=" in l:
            note = l.split("note=", 1)[1].strip()
    return latex, note


def diff_against(truth: list[str], got: list[str]) -> str:
    """First divergence with a little context, for failure classification."""
    i = 0
    while i < min(len(truth), len(got)) and truth[i] == got[i]:
        i += 1
    lo = max(0, i - 3)
    return (f"at {i}: expected {' '.join(truth[lo:i + 3])!r} "
            f"got {' '.join(got[lo:i + 3])!r} (truth {len(truth)} atoms, got {len(got)})")


def invented_bold(repeat: int, variants: list[str]) -> int:
    """Cases whose reading gained a \\mathbf the ground truth does not have.

    The bold repair decides from stroke widths, so this is the check that it
    never invents emphasis on an ordinary formula. Any hit is a defect. Every
    variant is checked: the repair used to compare strokes against absolute
    pixel widths and a plain 18 pt render (large) was read as bold.
    """
    total_bad = 0
    for variant in variants:
        bad = []
        checked = 0
        for name, category, latex in CASES:
            if "\\mathbf" in latex or "\\boldsymbol" in latex:
                continue            # truth is bold already, adding it is not a defect
            png = render(name, latex, variant, VARIANTS[variant])
            if not png:
                continue
            checked += 1
            for _ in range(repeat):
                got, _note = recognise(png)
                if "\\mathbf" in got or "\\boldsymbol" in got:
                    bad.append((name, got))
                    break
        print(f"invented bold [{variant}]: {len(bad)} of {checked} plain cases (x{repeat} runs each)")
        for name, got in bad:
            print(f"  {name}: {got}")
        total_bad += len(bad)
    return total_bad


def main() -> None:
    if sys.argv[1:2] == ["--invented-bold"]:
        rest = sys.argv[2:]
        repeat = 2
        if rest and rest[0].isdigit():
            repeat = int(rest[0])
        picked = rest[rest.index("--variants") + 1].split(",") if "--variants" in rest else list(VARIANTS)
        raise SystemExit(1 if invented_bold(repeat, picked) else 0)
    variants = sys.argv[sys.argv.index("--variants") + 1].split(",") if "--variants" in sys.argv else ["paper"]
    only = sys.argv[sys.argv.index("--only") + 1] if "--only" in sys.argv else None

    rows, started = [], time.time()
    for name, category, latex in CASES:
        if only and only not in name and only not in category:
            continue
        for variant in variants:
            png = render(name, latex, variant, VARIANTS[variant])
            if not png:
                continue
            got, note = recognise(png)
            truth_atoms, got_atoms = atoms(latex), atoms(got)
            truth_content, got_content = content(latex), content(got)
            same_structure = truth_atoms == got_atoms
            same_content = truth_content == got_content
            rows.append(dict(name=name, category=category, variant=variant,
                             truth=latex, got=got,
                             ok=same_structure, ok_content=same_content,
                             diff="" if same_structure else diff_against(truth_atoms, got_atoms),
                             diff_content="" if same_content else diff_against(truth_content, got_content),
                             note=note))
            mark = "OK " if same_structure else ("~  " if same_content else "BAD")
            print(f"{mark} {variant:5s} {name:18s} {got[:70]}")

    os.makedirs(OUT, exist_ok=True)
    json.dump(rows, open(os.path.join(OUT, f"result-{'+'.join(variants)}.json"), "w"),
              ensure_ascii=False, indent=1)

    print("\n=== 카테고리별 정확도 ===")
    by_cat = {}
    for r in rows:
        by_cat.setdefault((r["variant"], r["category"]), []).append(r["ok"])
    for (variant, category), marks in sorted(by_cat.items()):
        print(f"  {variant:5s} {category:10s} {sum(marks)}/{len(marks)}")
    total = len(rows)
    print(f"\n구조까지 동일 {sum(r['ok'] for r in rows)}/{total}"
          f" | 내용 동일 {sum(r['ok_content'] for r in rows)}/{total}  ({time.time() - started:.0f}s)")

    print("\n=== 내용 오류 (진짜 실패) ===")
    for r in rows:
        if not r["ok_content"]:
            print(f"  {r['variant']:5s} {r['name']:18s} {r['diff_content']}")
            print(f"        got: {r['got'][:110]}")
    print("\n=== 표기만 다른 것 (구조 손실) ===")
    for r in rows:
        if r["ok_content"] and not r["ok"]:
            print(f"  {r['variant']:5s} {r['name']:18s} {r['got'][:80]}")


if __name__ == "__main__":
    main()
