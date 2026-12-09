#!/usr/bin/env python3
"""Nested-fraction sweep.

The only failure class that copies a *wrong* formula silently is a fraction
stacked inside a fraction: the model returns `\\frac{a}{\\frac{b}{c}} = \\frac{d}{c}`
for a picture that has no `=` at all. This sweep renders ten such shapes so the
geometry-based rebuild (`FractionRemedy`) can be measured against the plain
read, including cases where it must not fire at all (a sqrt over a fraction).

Usage: python3 scripts/frac-benchmark.py [--compare]
"""
from __future__ import annotations
import importlib.util
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BIN = os.path.join(ROOT, ".build/out/Products/Release/LaTeXSnip")
OUT = "/tmp/fracbench"

spec_ = importlib.util.spec_from_file_location("fb", os.path.join(ROOT, "scripts/formula-benchmark.py"))
fb = importlib.util.module_from_spec(spec_)
spec_.loader.exec_module(fb)
fb.OUT = OUT

SPEC = {"size": 10, "dpi": 200, "bg": "white", "fg": "black"}

CASES = [
    ("nested-simple",   r"\frac{\frac{a}{b}}{\frac{c}{d}}"),
    ("nested-inner",    r"\frac{a}{\frac{b}{c}}"),
    ("nested-continued", r"\frac{1}{1+\frac{1}{x}}"),
    ("nested-times",    r"\frac{\frac{1}{2}x}{y}"),
    ("nested-sum",      r"\frac{\frac{a}{b} + \frac{c}{d}}{2}"),
    ("nested-partial",  r"\frac{\frac{\partial f}{\partial x}}{\frac{\partial g}{\partial y}}"),
    ("nested-simple2",  r"\frac{x}{\frac{y}{z}}"),
    ("nested-common",   r"\frac{p(x)}{q(x) + \frac{1}{n}}"),
    ("sqrt-over-frac",  r"\sqrt{\frac{a}{b}}"),
    ("plain-frac",      r"\frac{a+b}{c-d}"),
]


def main() -> None:
    compare = "--compare" in sys.argv[1:]
    modes = [("기본", ["--no-verify"]), ("frac-fix", ["--no-verify", "--frac-fix"])] if compare else [("frac-fix", ["--frac-fix"])]
    results = {}
    for mode, extra in modes:
        rows = []
        for name, latex in CASES:
            png = fb.render(name, latex, "paper", SPEC)
            if not png:
                continue
            r = subprocess.run([BIN, "--recognize", png] + extra, capture_output=True, text=True)
            lines = [l for l in r.stdout.splitlines() if l.strip()]
            got = lines[0] if lines else ""
            ok = fb.atoms(latex) == fb.atoms(got)
            fired = "frac: bar=" in open(os.path.expanduser("~/Library/Logs/LaTeXSnip.log")).read()[-4000:] if os.path.exists(os.path.expanduser("~/Library/Logs/LaTeXSnip.log")) else False
            rows.append(dict(name=name, truth=latex, got=got, ok=ok, fired=fired))
            print(f"{'OK ' if ok else 'BAD'} [{mode:8s}] {name:18s} {got[:52]}")
        results[mode] = rows
        print(f"[{mode}] {sum(r['ok'] for r in rows)}/{len(rows)}\n")
    json.dump(results, open(os.path.join(OUT, "result.json"), "w"), ensure_ascii=False, indent=1)


if __name__ == "__main__":
    main()
