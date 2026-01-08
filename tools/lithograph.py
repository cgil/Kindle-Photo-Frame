#!/usr/bin/env python3
"""
Lithograph / charcoal shading for e-ink.

Look: gritty, velvety shading with strong edges (like charcoal on paper).

Strategy:
  - Edge-preserving smoothing (bilateral filter)
  - Local contrast enhancement (CLAHE)
  - Subtle paper grain texture
  - Results in rich tonal depth that reads beautifully on e-ink

Great for: faces, buildings, nature scenes where you want texture + depth.

Usage:
  python3 tools/lithograph.py in.jpg out.jpg

Tuning:
  --bilateral-d       Pixel neighborhood diameter (default: 9)
  --bilateral-sigma   Sigma for color/space (default: 75)
  --clahe-limit       Contrast limit for CLAHE (default: 2.0; higher = more punch)
  --clahe-grid        Grid size for CLAHE (default: 8)
  --grain             Grain strength (0..100; default: 3; 0 = no grain)
  --quality           JPEG quality (1..100; default: 90)
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path


def pos_int(v: str) -> int:
    i = int(v)
    if i <= 0:
        raise argparse.ArgumentTypeError("must be > 0")
    return i


def non_neg_int(v: str) -> int:
    i = int(v)
    if i < 0:
        raise argparse.ArgumentTypeError("must be >= 0")
    return i


def pos_float(v: str) -> float:
    f = float(v)
    if f <= 0:
        raise argparse.ArgumentTypeError("must be > 0")
    return f


def main(argv: list[str]) -> int:
    p = argparse.ArgumentParser(add_help=True)
    p.add_argument("in_path")
    p.add_argument("out_path")
    p.add_argument("--bilateral-d", type=pos_int, default=9, help="pixel neighborhood diameter")
    p.add_argument("--bilateral-sigma", type=pos_float, default=75.0, help="sigma for color/space")
    p.add_argument("--clahe-limit", type=pos_float, default=3.0, help="contrast limit (higher = more punch)")
    p.add_argument("--clahe-grid", type=pos_int, default=8, help="grid size for CLAHE")
    p.add_argument("--grain", type=non_neg_int, default=6, help="grain strength (0..100; 0=none)")
    p.add_argument("--quality", type=int, default=90)
    args = p.parse_args(argv)

    in_path = Path(args.in_path)
    out_path = Path(args.out_path)
    if not in_path.exists():
        print(f"error: input not found: {in_path}", file=sys.stderr)
        return 2

    # Diagnostic output (to stderr so it doesn't interfere with piping).
    print(f"[litho] bilateral={args.bilateral_d}/{args.bilateral_sigma:.1f} "
          f"clahe={args.clahe_limit:.1f}/{args.clahe_grid} grain={args.grain}", file=sys.stderr)

    try:
        import cv2  # type: ignore
        import numpy as np  # type: ignore
        from PIL import Image  # type: ignore
    except Exception as e:
        print("error: missing deps. Install: pip3 install opencv-python pillow numpy", file=sys.stderr)
        print(f"details: {e}", file=sys.stderr)
        return 2

    img = cv2.imread(str(in_path), cv2.IMREAD_GRAYSCALE)
    if img is None:
        print(f"error: failed to read image: {in_path}", file=sys.stderr)
        return 2

    # Step 1: Edge-preserving smoothing (bilateral filter).
    # Smooths flat areas but preserves strong edges.
    smooth = cv2.bilateralFilter(img, args.bilateral_d, args.bilateral_sigma, args.bilateral_sigma)

    # Step 2: Local contrast enhancement (CLAHE).
    # Boosts contrast in local regions, giving "charcoal shading" depth.
    clahe = cv2.createCLAHE(clipLimit=args.clahe_limit, tileGridSize=(args.clahe_grid, args.clahe_grid))
    enhanced = clahe.apply(smooth)

    # Step 2.5: Subtle edge emphasis (makes charcoal strokes more visible).
    # Use unsharp mask: original + (original - blurred) * amount.
    blurred = cv2.GaussianBlur(enhanced, (5, 5), 1.5)
    enhanced = cv2.addWeighted(enhanced, 1.3, blurred, -0.3, 0)
    enhanced = np.clip(enhanced, 0, 255).astype(np.uint8)

    # Step 3: Optional subtle paper grain.
    if args.grain > 0:
        h, w = enhanced.shape
        # Generate fine noise.
        grain_strength = min(100, max(0, args.grain))
        noise = np.random.randn(h, w) * (grain_strength / 10.0)
        result = enhanced.astype(np.float32) + noise
        result = np.clip(result, 0, 255).astype(np.uint8)
    else:
        result = enhanced

    out_img = Image.fromarray(result).convert("L")
    out_path.parent.mkdir(parents=True, exist_ok=True)

    q = max(1, min(100, int(args.quality)))
    out_img.save(str(out_path), format="JPEG", quality=q, optimize=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
