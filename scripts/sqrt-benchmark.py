#!/usr/bin/env python3
"""Square-root extent benchmark for LaTeXSnip.

Renders each formula with real TeX at paper-like scale, recognises it with and
without the radical fixer, and compares only the radicand boundaries against
the known ground truth.
"""
import os, re, subprocess, sys, json, time

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
# 어디를 체크아웃해도 동작해야 한다: 저장소 안 상대 경로만 쓴다.
BIN = os.environ.get("LATEXSNIP_BIN") or os.path.join(ROOT, ".build/out/Products/Release/LaTeXSnip")
OUT = "/tmp/radbench"

CASES = [
    ("trailing-factor-sum",  r"\sqrt{a+b}\,c"),
    ("diffusion-step",       r"\sqrt{1-\beta_t}\,x_{t-1}"),
    ("no-trailing-factor",   r"\sqrt{a+bc}"),
    ("frac-inside",          r"\sqrt{\frac{a}{b}}\,x"),
    ("pythagoras",           r"\sqrt{x^2+y^2}"),
    ("gaussian-norm",        r"\sqrt{2\pi\sigma^2}"),
    ("cube-root",            r"\sqrt[3]{abc}"),
    ("gaussian-density",     r"\frac{1}{\sqrt{2\pi\sigma^2}}e^{-\frac{(x-\mu)^2}{2\sigma^2}}"),
    ("posterior-sqrt",       r"\sqrt{\bar{\alpha}_t}\,x_0"),
    ("two-radicals",         r"\sqrt{a}\sqrt{b}"),
    ("sum-inside",           r"\sqrt{\sum_{i=1}^{n}x_i^2}"),
    ("distance",             r"\sqrt{(x_1-x_2)^2+(y_1-y_2)^2}"),
    ("prob-factor",          r"p(z\mid x)=\sqrt{\frac{1}{2\pi}}\exp(-z^2/2)"),
    ("two-eigenvalues",      r"\sqrt{\lambda_1}+\sqrt{\lambda_2}"),
    ("rmse",                 r"\hat{y}=\sqrt{\frac{1}{n}\sum_{i=1}^{n}(y_i-\hat{y}_i)^2}"),
    ("bar-alpha",            r"\sqrt{1-\bar{\alpha}_t}\,x_t"),
    ("two-roots-plus",       r"\sqrt{ab}+\sqrt{cd}"),
    ("mean-ci",              r"\mu\pm\sqrt{\frac{\sigma^2}{n}}\cdot z"),
    ("nested",               r"\sqrt{1+\sqrt{x}}"),
    ("long-radicand",        r"\sqrt{(x_1-\mu_1)^2/\sigma_1^2+(x_2-\mu_2)^2/\sigma_2^2}\,w"),
]


def tex_doc(body: str) -> str:
    return ("\\documentclass[border=4pt]{standalone}\n"
            "\\usepackage{amsmath,amssymb}\n"
            "\\begin{document}\n"
            "\\fontsize{10}{12}\\selectfont\n$" + body + "$\n"
            "\\end{document}\n")


def render(name: str, body: str) -> str | None:
    src = os.path.join(OUT, name + ".tex")
    with open(src, "w") as f:
        f.write(tex_doc(body))
    r = subprocess.run(["/Library/TeX/texbin/pdflatex", "-interaction=nonstopmode", "-halt-on-error", name + ".tex"],
                       cwd=OUT, capture_output=True, text=True)
    if r.returncode != 0:
        print(name, "TeX failed:", r.stdout[-300:])
        return None
    png = os.path.join(OUT, name + ".png")
    subprocess.run(["/opt/homebrew/bin/pdftoppm", "-png", "-r", "200", "-singlefile",
                    os.path.join(OUT, name + ".pdf"), os.path.join(OUT, name)], check=True)
    return png


def recognise(png: str, extra=()) -> tuple[str, str, str]:
    """Returns (latex, note, raw) — raw is the first reading before any fix."""
    r = subprocess.run([BIN, "--recognize", png, *extra], capture_output=True, text=True)
    lines = [l for l in r.stdout.splitlines() if l.strip()]
    latex = lines[-1].strip() if lines else ""
    note = raw = ""
    for l in r.stderr.splitlines():
        if "note=" in l:
            note = l.split("note=", 1)[1].strip()
        if "] raw=" in l:
            raw = l.split("raw=", 1)[1].strip()
    return latex, note, (raw or latex)


ACCENTS = ("\\bar", "\\overline", "\\hat", "\\widehat", "\\tilde", "\\widetilde",
           "\\ddot", "\\dot", "\\vec")


def atoms(radicand: str) -> list[str]:
    s = re.sub(r"\\(quad|qquad|[,;:! ])", "", radicand)
    out = []
    i = 0
    while i < len(s):
        ch = s[i]
        if ch in "{}" or ch.isspace():
            i += 1
            continue
        if ch == "\\":
            j = i + 1
            while j < len(s) and s[j].isalpha():
                j += 1
            tok = s[i:j] if j > i + 1 else s[i:i + 2]
            i = j if j > i + 1 else i + 2
            tok = "\\bar" if tok == "\\overline" else tok
            if tok not in ACCENTS:
                out.append(tok)
            continue
        out.append(ch)
        i += 1
    return out


def sqrt_args(latex: str) -> list[str]:
    """Every \\sqrt[...]{...} argument, in order, normalised for comparison."""
    out, i = [], 0
    while True:
        j = latex.find("\\sqrt", i)
        if j < 0:
            break
        k = j + 5
        while k < len(latex) and latex[k].isspace():
            k += 1
        if k < len(latex) and latex[k] == "[":            # index, e.g. [3]
            depth = 0
            while k < len(latex):
                if latex[k] == "[":
                    depth += 1
                elif latex[k] == "]":
                    depth -= 1
                    if depth == 0:
                        k += 1
                        break
                k += 1
            while k < len(latex) and latex[k].isspace():
                k += 1
        if k >= len(latex) or latex[k] != "{":
            i = j + 5
            continue
        depth, start = 0, k
        while k < len(latex):
            if latex[k] == "{":
                depth += 1
            elif latex[k] == "}":
                depth -= 1
                if depth == 0:
                    k += 1
                    break
            k += 1
        out.append(atoms(latex[start + 1:k - 1]))
        i = k
    return out


def normalise(s: str) -> str:
    s = s.replace("\\overline", "\\bar").replace("\\widetilde", "\\tilde").replace("\\widehat", "\\hat")
    s = re.sub(r"\\[,;:! ]", "", s)               # spacing commands
    s = re.sub(r"\\(quad|qquad|,|;|:|!)", "", s)
    s = re.sub(r"\s+", "", s)
    s = re.sub(r"\\cdot|\\times", "", s)
    # {t} == t, but never touch a command such as {\alpha}
    prev = None
    while prev != s:
        prev = s
        s = re.sub(r"\{([A-Za-z0-9])\}", r"\1", s)
    return s


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    rows, t_plain, t_fix = [], 0.0, 0.0
    for name, body in CASES:
        png = render(name, body)
        if not png:
            continue
        start = time.time()
        plain, _, _ = recognise(png, ["--no-fix"])
        t_plain += time.time() - start
        start = time.time()
        fixed, note, raw = recognise(png)
        t_fix += time.time() - start

        truth = sqrt_args("$" + body + "$")
        ok_plain = sqrt_args(plain) == truth
        ok_fixed = sqrt_args(fixed) == truth
        ok_raw = sqrt_args(raw) == truth
        rows.append(dict(name=name, truth=truth, plain=sqrt_args(plain), fixed=sqrt_args(fixed),
                         raw=sqrt_args(raw), ok_plain=ok_plain, ok_fixed=ok_fixed, ok_raw=ok_raw,
                         note=note, latex_fixed=fixed, latex_plain=plain, latex_raw=raw))
        print(f"{name:22s} plain={'OK ' if ok_plain else 'BAD'} fixed={'OK ' if ok_fixed else 'BAD'}"
              f" {'note' if note else '    '}")

    with open(os.path.join(OUT, "result.json"), "w") as f:
        json.dump(rows, f, ensure_ascii=False, indent=1)

    n = len(rows)
    print(f"\n[동일 실행 내 비교] 교정 전 {sum(r['ok_raw'] for r in rows)}/{n}"
          f" → 교정 후 {sum(r['ok_fixed'] for r in rows)}/{n}")
    print(f"[별도 실행 --no-fix] {sum(r['ok_plain'] for r in rows)}/{n}"
          f"  (샘플링 변동 확인용)")
    broke = [r["name"] for r in rows if r["ok_raw"] and not r["ok_fixed"]]
    fixed_names = [r["name"] for r in rows if not r["ok_raw"] and r["ok_fixed"]]
    still = [r["name"] for r in rows if not r["ok_raw"] and not r["ok_fixed"]]
    print("교정된 것:", fixed_names)
    print("깨뜨린 것:", broke)
    print("여전히 틀린 것:", still)
    print(f"평균 소요: 교정 없이 {t_plain / n:.1f}s, 교정 포함 {t_fix / n:.1f}s")


if __name__ == "__main__":
    main()
