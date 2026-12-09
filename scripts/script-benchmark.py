#!/usr/bin/env python3
"""Nested script sweep: does the model put the inner script on the right side?

The on-device model reads the letters of a nested script but sometimes flips
the type (d^{e^{f}} came back as d^{e_{f}}) or flattens it (a_{i_{j}} as
a_{i j}). This sweep renders cases that exercise both and grades them atom by
atom, so a fix can be measured instead of eyeballed.

Usage: python3 scripts/script-benchmark.py [--bin <path>]
"""
from __future__ import annotations
import importlib.util
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BIN = os.path.join(ROOT, ".build/out/Products/Release/LaTeXSnip")
OUT = "/tmp/scriptbench"

spec_ = importlib.util.spec_from_file_location("fb", os.path.join(ROOT, "scripts/formula-benchmark.py"))
fb = importlib.util.module_from_spec(spec_)
spec_.loader.exec_module(fb)
fb.OUT = OUT

SPEC = {"size": 10, "dpi": 200, "bg": "white", "fg": "black"}

CASES = [
    ("sup-sup",      r"d^{e^{f}}"),
    ("sub-sub",      r"a_{b_{c}}"),
    ("sup-sub",      r"x^{a_{b}}"),
    ("sub-sup",      r"y_{a^{b}}"),
    ("base-both",    r"A_{i}^{j}"),
    ("three-sub",    r"p_{i_{j_{k}}}"),
    ("exp-square",   r"e^{x^{2}}"),
    ("power-index",  r"2^{n_{k}}"),
    ("mixed-bold",   r"\mathbf{x}^{t}_{i}"),
    ("sum-nested",   r"\sum_{i=1}^{n} a_{i}^{b^{c}}"),
    ("log-nested",   r"\log_{2} 2^{x^{y}}"),
    ("tensor",       r"T_{i j}^{k^{l}}"),
]


def main() -> None:
    args = sys.argv[1:]
    binary = BIN
    if "--bin" in args:
        binary = args[args.index("--bin") + 1]
    os.makedirs(OUT + "/paper", exist_ok=True)
    rows = []
    for name, latex in CASES:
        png = fb.render(name, latex, "paper", SPEC)
        if not png:
            continue
        r = subprocess.run([binary, "--recognize", png], capture_output=True, text=True)
        lines = [l for l in r.stdout.splitlines() if l.strip()]
        got = lines[0] if lines else ""
        atoms_ok = fb.atoms(latex) == fb.atoms(got)
        rows.append(dict(name=name, truth=latex, got=got, ok=atoms_ok,
                         diff=fb.diff_against(fb.atoms(latex), fb.atoms(got))))
        print(f"{'OK ' if atoms_ok else 'BAD'} {name:12s} {got[:52]:54s} {rows[-1]['diff'][:44]}")
    print(f"\n정확 {sum(r['ok'] for r in rows)}/{len(rows)}")
    json.dump(rows, open("/tmp/scriptbench/result.json", "w"), ensure_ascii=False, indent=1)


if __name__ == "__main__":
    main()
