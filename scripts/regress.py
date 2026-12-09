#!/usr/bin/env python3
"""Regression gate for LaTeXSnip.

Runs a fixed corpus through the *installed* app and fails when accuracy drops
below the thresholds measured at the last accepted state. Groups: formula, frac,
script, and style (`\\mathbf` / `\\mathrm` / `\\mathcal` survival). Every improvement so
far (2x read, cross-check, tail re-read, superscript repair, nested-fraction
rebuild) was measured by hand once; this script is what keeps them measured.

    ./scripts/regress.sh            # or: python3 scripts/regress.py
    ./scripts/regress.py --update   # rewrite the baseline after a real gain

The corpus is rendered once into .build/regress (git-ignored) and reused, so a
run is ~80 model calls (~2 minutes) instead of a full render as well.
"""
from __future__ import annotations
import argparse
import importlib.util
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CACHE = os.path.join(ROOT, ".build/regress")
BASELINE = os.path.join(ROOT, "scripts", "regress-baseline.json")
APP = "/Applications/LaTeXSnip.app/Contents/MacOS/LaTeXSnip"
FALLBACK_BIN = os.path.join(ROOT, ".build/out/Products/Release/LaTeXSnip")
PAPER = {"size": 10, "dpi": 200, "bg": "white", "fg": "black"}
# The on-device model is not deterministic: `style-mathbf` came back with the
# bold W 4 times out of 10, `nested-simple` 8 out of 10. With a fixed two
# attempts those two cases alone made the gate fire on most runs, which hides a
# real regression in the noise. A case now gets up to MAX_ATTEMPTS runs but stops
# at the first correct one, so a healthy corpus still costs ~1 run per case and
# only a case that keeps failing is retried (worst case 0.6^6 = 4.7% false alarm
# for `style-mathbf`, none measurable for the rest).
MAX_ATTEMPTS = 6


def load(name):
    spec = importlib.util.spec_from_file_location(name, os.path.join(ROOT, "scripts", name + ".py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def groups():
    formula = load("formula-benchmark")
    frac = load("frac-benchmark")
    script = load("script-benchmark")
    style = load("style-benchmark")
    return [
        ("formula", formula, formula.CASES, lambda row: row[2]),
        ("frac", formula, [(n, "fraction", l) for n, l in frac.CASES], lambda row: row[2]),
        ("script", formula, [(n, "script", l) for n, l in script.CASES], lambda row: row[2]),
        # `\\mathbf` / `\\mathrm` / `\\mathcal` cases: the model drops these often
        # enough that a change can go unnoticed without a gate on them.
        ("style", formula, [c for c in style.CASES if c[1] == "bold"], lambda row: row[2]),
    ]


def ensure(png_group, name, latex, formula):
    directory = os.path.join(CACHE, png_group)
    os.makedirs(directory, exist_ok=True)
    png = os.path.join(directory, name + ".png")
    if os.path.exists(png):
        return png
    formula.OUT = CACHE
    return formula.render(name, latex, png_group, PAPER)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--update", action="store_true", help="rewrite the baseline with this run")
    parser.add_argument("--bin", default=None)
    args = parser.parse_args()

    binary = args.bin or (APP if os.path.exists(APP) else FALLBACK_BIN)
    if not os.path.exists(binary):
        print("no binary to test:", binary)
        return 2
    print("binary:", binary)

    formula = load("formula-benchmark")
    results = {}
    for group, module, cases, latex_of in groups():
        hits = 0
        misses = []
        retried = []
        for row in cases:
            name, latex = row[0], latex_of(row)
            png = ensure(group, name, latex, formula)
            if not png:
                misses.append((name, "render failed"))
                continue
            # the on-device model is not deterministic (the same nested fraction
            # came back right 8 times out of 10), so a case counts as passing when
            # either of two runs reads it correctly. Without this the gate fires on
            # model variance instead of on a real regression.
            readings = []
            for _ in range(MAX_ATTEMPTS):
                out = subprocess.run([binary, "--recognize", png], capture_output=True, text=True)
                lines = [l for l in out.stdout.splitlines() if l.strip()]
                readings.append(lines[0] if lines else "")
                if readings and formula.atoms(latex) == formula.atoms(readings[-1]):
                    break
            if any(formula.atoms(latex) == formula.atoms(got) for got in readings):
                hits += 1
                attempts_used = len(readings)
            else:
                attempts_used = len(readings)
                misses.append((name, readings[-1][:60]))
            if attempts_used > 1:
                retried.append((name, attempts_used))
        results[group] = {"hits": hits, "total": len(cases), "misses": misses,
                          "retried": retried}
        print(f"{group:8s} {hits}/{len(cases)}")

    baseline = {}
    if os.path.exists(BASELINE):
        baseline = json.load(open(BASELINE))
    if not baseline or args.update:
        json.dump({k: {"minimum": v["hits"], "total": v["total"]} for k, v in results.items()},
                  open(BASELINE, "w"), indent=1)
        print("baseline written to", BASELINE)
        return 0

    failed = False
    for group, data in results.items():
        minimum = baseline.get(group, {}).get("minimum", 0)
        status = "ok" if data["hits"] >= minimum else "REGRESSED"
        retried = data.get("retried") or []
        extra = f"  (재시도: {', '.join(f'{n}×{k}' for n, k in retried)})" if retried else ""
        print(f"{group:8s} {data['hits']}/{data['total']} (minimum {minimum}) {status}{extra}")
        if data["hits"] < minimum:
            failed = True
            for name, got in data["misses"]:
                print(f"   miss {name:20s} {got}")
    if failed:
        print("\nregression: a measured capability got worse")
        return 1
    print("\nall groups at or above the baseline")
    return 0


if __name__ == "__main__":
    sys.exit(main())
