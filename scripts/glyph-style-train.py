#!/usr/bin/env python3
"""Build the glyph-style classifier that lives in `Sources/LaTeXSnip/GlyphStyle.swift`.

The on-device model drops or misreads the style of a capital letter
(`\\mathcal{C}` read as `\\mathbb{C}` or as a plain `C`). The picture still carries
the shape, so the app classifies the glyph itself: 26 letters × five styles
(`\\mathcal`, `\\mathbb`, italic, `\\mathrm`, `\\mathbf`), rendered with real TeX at
several sizes/DPI, blurred and rescaled so a screen capture lands near a sample.
Each glyph becomes a 20×20 ink-coverage grid quantized to 0·1·2 (2 bits), and the
app keeps two k-means prototypes per (letter, style) — 260 prototypes, 26 KB.

No GPU: 13,000 augmented samples train in seconds on the CPU, and the app only
compares 260 × 400 cells when it has a candidate glyph.

    python3 scripts/glyph-style-train.py render   # ~1,600 TeX renders (~10 min)
    python3 scripts/glyph-style-train.py train    # prototypes + held-out accuracy
    python3 scripts/glyph-style-train.py embed     # rewrite GlyphStyle.swift

Requires numpy and pillow (a scratch venv is fine): `python3 -m venv /tmp/ml && \
/tmp/ml/bin/pip install numpy pillow && /tmp/ml/bin/python scripts/glyph-style-train.py all`.

Measured on the held-out configuration (10pt/200dpi, never trained on): 99.2% style,
94.6% letter; blurred/2/3-scaled variants 95.5%+.
"""
from __future__ import annotations

import base64
import glob
import os
import subprocess
import sys

import numpy as np
from PIL import Image, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, ".build/glyph-style")
TARGET = os.path.join(ROOT, "Sources/LaTeXSnip/GlyphStyle.swift")
PDFLATEX = "/Library/TeX/texbin/pdflatex"
PDFTOPPM = "/opt/homebrew/bin/pdftoppm"
GRID = 20
LEVELS = 3                      # 0, 1/2, 1 → 2 bits per cell
STYLES = ["cal", "bb", "roman", "upright", "bold"]
TEMPLATE = {"cal": r"\mathcal{%s}", "bb": r"\mathbb{%s}", "roman": r"%s",
            "upright": r"\mathrm{%s}", "bold": r"\mathbf{%s}"}
LETTERS = [chr(c) for c in range(ord("A"), ord("Z") + 1)]
NS = len(STYLES)
# held out entirely from training: the paper configuration the control corpus uses
TRAIN_SIZES = [(8, 150), (8, 300), (12, 150), (12, 200), (12, 300),
               (18, 150), (18, 200), (18, 300), (10, 150), (10, 300)]
TEST_SIZES = [(10, 200)]


def render(path: str, latex: str, size: int, dpi: int) -> bool:
    folder = os.path.dirname(path)
    os.makedirs(folder, exist_ok=True)
    name = os.path.basename(path)[:-4]
    tex = ("\\documentclass[border=4pt]{standalone}\n\\usepackage{amsmath,amssymb}\n"
           "\\begin{document}\n"
           f"\\fontsize{{{size}}}{{{size + 2}}}\\selectfont\n"
           f"${latex}$\n\\end{{document}}\n")
    open(os.path.join(folder, name + ".tex"), "w").write(tex)
    done = subprocess.run([PDFLATEX, "-interaction=nonstopmode", "-halt-on-error", name + ".tex"],
                          cwd=folder, capture_output=True, text=True)
    if done.returncode != 0:
        print("  !! TeX failed", name, done.stdout[-160:].replace("\n", " "))
        return False
    subprocess.run([PDFTOPPM, "-gray", "-png", "-r", str(dpi), "-singlefile",
                    os.path.join(folder, name + ".pdf"), os.path.join(folder, name)], check=True)
    return True


def command_render() -> None:
    made = 0
    for letter in LETTERS:
        for style, template in TEMPLATE.items():
            for size, dpi in TRAIN_SIZES:
                path = f"{OUT}/train/{letter}_{style}_{size}_{dpi}.png"
                if os.path.exists(path):
                    continue
                made += render(path, "x \\in " + (template % letter), size, dpi)
            for size, dpi in TEST_SIZES:
                path = f"{OUT}/test/{letter}_{style}.png"
                if not os.path.exists(path):
                    made += render(path, "x \\in " + (template % letter), size, dpi)
            for size, dpi in ((11, 144), (14, 240)):
                path = f"{OUT}/fresh/{letter}_{style}_{size}_{dpi}.png"
                if not os.path.exists(path):
                    made += render(path, "x \\in " + (template % letter), size, dpi)
    print(f"rendered {made} images into {OUT}")


def ink_of(path: str) -> np.ndarray:
    return 1.0 - np.asarray(Image.open(path).convert("L"), dtype=np.float32) / 255.0


def last_cluster_box(path: str, threshold: int = 140) -> tuple[int, int, int, int]:
    """(y0, y1, x0, x1) of the right-most ink block: the styled letter."""
    image = np.asarray(Image.open(path).convert("L"), dtype=np.uint8)
    ink = (image < threshold).any(axis=0)
    width = len(ink)
    runs, x = [], 0
    while x < width:
        if not ink[x]:
            x += 1
            continue
        last, gap, probe = x, 0, x + 1
        while probe < width:
            if ink[probe]:
                last, gap = probe, 0
            else:
                gap += 1
                if gap > 3:
                    break
            probe += 1
        runs.append((x, last))
        x = last + 1
    x0, x1 = runs[-1]
    offset = max(0, x0 - 1)
    ys, xs = np.where(image[:, offset:x1 + 2] < threshold)
    return (int(ys.min()), int(ys.max()), int(xs.min()) + offset, int(xs.max()) + offset)


def augment(ink: np.ndarray, blur: float, scale: float) -> np.ndarray:
    image = Image.fromarray((np.clip(ink, 0, 1) * 255).astype(np.uint8))
    if scale != 1.0:
        image = image.resize((max(6, int(image.width * scale)), max(6, int(image.height * scale))),
                             Image.LANCZOS)
    if blur > 0:
        image = image.filter(ImageFilter.GaussianBlur(blur))
    return np.asarray(image, dtype=np.float32) / 255.0


def coverage(ink: np.ndarray, grid: int = GRID, box=None) -> np.ndarray | None:
    """Area-averaged ink coverage of one glyph in a `grid`×`grid` square."""
    ink = np.asarray(ink, dtype=np.float32)
    if box is not None:
        ink = ink[box[0]:box[1] + 1, box[2]:box[3] + 1]
    if ink.size == 0 or ink.max() <= 0.05:
        return None
    height, width = ink.shape
    side = max(height, width)
    padded = np.zeros((side, side), dtype=np.float32)
    top, left = (side - height) // 2, (side - width) // 2
    padded[top:top + height, left:left + width] = ink
    small = Image.fromarray((padded * 255).astype(np.uint8)).resize((grid, grid), Image.BOX)
    return np.asarray(small, dtype=np.float32) / 255.0


def quantize(mask: np.ndarray) -> np.ndarray:
    return np.round(np.clip(mask, 0, 1) * (LEVELS - 1)).astype(np.int16)


def load_train() -> tuple[np.ndarray, np.ndarray]:
    X, y = [], []
    for path in sorted(glob.glob(f"{OUT}/train/*.png")):
        letter, style, _, _ = os.path.basename(path)[:-4].split("_")
        label = LETTERS.index(letter) * NS + STYLES.index(style)
        y0, y1, x0, x1 = last_cluster_box(path)
        # tight box: the app slices exactly the glyph's own ink, so training must too
        base = ink_of(path)[y0:y1 + 1, x0:x1 + 1]
        for blur, scale in ((0.0, 1.0), (0.8, 1.0), (0.6, 2 / 3), (0.8, 1.5)):
            mask = coverage(augment(base, blur, scale))
            if mask is None:
                continue
            for shift in (-1, 0, 1):
                X.append(np.roll(mask.reshape(GRID, GRID), shift, axis=1).ravel())
                y.append(label)
    return np.array(X), np.array(y)


def kmeans(X: np.ndarray, k: int, seed: int = 0, iterations: int = 25) -> np.ndarray:
    rng = np.random.default_rng(seed)
    centres = X[rng.choice(len(X), size=k, replace=False)].copy()
    for _ in range(iterations):
        assign = ((X[:, None, :] - centres[None, :, :]) ** 2).sum(axis=2).argmin(axis=1)
        for index in range(k):
            members = X[assign == index]
            if len(members):
                centres[index] = members.mean(axis=0)
    return centres


def build_prototypes(X: np.ndarray, y: np.ndarray, k: int = 2):
    protos, labels = [], []
    for cls in range(len(LETTERS) * NS):
        members = X[y == cls]
        if len(members) == 0:
            continue
        for centre in kmeans(members, min(k, len(members))):
            protos.append(quantize(np.clip(centre, 0, 1)))
            labels.append(cls)
    return np.array(protos), np.array(labels)


def accuracy(protos: np.ndarray, labels: np.ndarray, X: np.ndarray, y: np.ndarray) -> tuple[float, float]:
    style_ok = letter_ok = 0
    for index in range(len(X)):
        best = int(((X[index][None, :] - protos) ** 2).sum(axis=1).argmin())
        style_ok += labels[best] % NS == y[index] % NS
        letter_ok += labels[best] // NS == y[index] // NS
    return style_ok / len(X), letter_ok / len(X)


def command_train() -> None:
    X, y = load_train()
    test_X, test_y = [], []
    for path in sorted(glob.glob(f"{OUT}/test/*.png")):
        letter, style = os.path.basename(path)[:-4].split("_")
        mask = coverage(ink_of(path), box=last_cluster_box(path))
        if mask is None:
            continue
        test_X.append(quantize(mask).ravel())
        test_y.append(LETTERS.index(letter) * NS + STYLES.index(style))
    test_X, test_y = np.array(test_X), np.array(test_y)
    print(f"train {X.shape} test {test_X.shape}")
    protos, labels = build_prototypes(X, y)
    style, letter = accuracy(protos, labels, test_X, test_y)
    print(f"{len(protos)} prototypes, {len(protos) * GRID * GRID * 2 // 8 // 1024} KB: "
          f"held-out style {style * 100:.1f}% letter {letter * 100:.1f}%")
    for blur, scale in ((0.8, 1.0), (0.6, 2 / 3), (0.8, 1.5)):
        augmented, labels_aug = [], []
        for path in sorted(glob.glob(f"{OUT}/test/*.png")):
            letter_name, style_name = os.path.basename(path)[:-4].split("_")
            y0, y1, x0, x1 = last_cluster_box(path)
            base = ink_of(path)[y0:y1 + 1, x0:x1 + 1]
            mask = coverage(augment(base, blur, scale))
            if mask is None:
                continue
            augmented.append(quantize(mask).ravel())
            labels_aug.append(LETTERS.index(letter_name) * NS + STYLES.index(style_name))
        aug_style, aug_letter = accuracy(protos, labels, np.array(augmented), np.array(labels_aug))
        print(f"   blur {blur} scale {scale:.2f}: style {aug_style * 100:.1f}% letter {aug_letter * 100:.1f}%")
    np.save(f"{OUT}/protos.npy", protos)
    np.save(f"{OUT}/labels.npy", labels)


def command_embed() -> None:
    protos = np.load(f"{OUT}/protos.npy").astype(np.uint8)
    labels = np.load(f"{OUT}/labels.npy")
    packed = bytearray()
    for proto in protos:
        flat = proto.ravel()
        for index in range(0, len(flat), 4):
            byte = 0
            for offset in range(4):
                byte |= int(flat[index + offset]) << (offset * 2)
            packed.append(byte)
    blob = base64.b64encode(bytes(packed)).decode()
    names = "\n".join(f"{LETTERS[int(l) // NS]},{STYLES[int(l) % NS]}" for l in labels)
    source = open(TARGET).read()
    start = source.index("    static let prototypeBlob = [")
    end = source.index("    static let prototypeLabels = \"\"\"")
    chunks = "\n".join(f'        "{blob[i:i + 120]}",' for i in range(0, len(blob), 120))
    rebuilt = source[:start] + "    static let prototypeBlob = [\n" + chunks + "\n    ].joined()\n\n" \
        + source[end:]
    label_start = rebuilt.index('    static let prototypeLabels = """') + len('    static let prototypeLabels = """\n')
    label_end = rebuilt.index('"""\n}', label_start)
    rebuilt = rebuilt[:label_start] + names + "\n" + rebuilt[label_end:]
    open(TARGET, "w").write(rebuilt)
    print(f"wrote {len(protos)} prototypes ({len(packed)} bytes, {len(blob)} base64 chars) into {TARGET}")


if __name__ == "__main__":
    actions = {"render": command_render, "train": command_train, "embed": command_embed}
    argument = sys.argv[1] if len(sys.argv) > 1 else "all"
    if argument == "all":
        for action in ("render", "train", "embed"):
            actions[action]()
    elif argument in actions:
        actions[argument]()
    else:
        print(__doc__)
        sys.exit(2)
