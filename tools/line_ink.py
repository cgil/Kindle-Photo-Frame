#!/usr/bin/env python3
"""
Convert an image to a pen-and-ink style line illustration.

Designed for Kindle/e-ink: strong black lines on white, minimal midtone mush.

Usage:
  python3 tools/line_ink.py in.jpg out.jpg

Tuning via CLI flags (all optional):
  --canny-low / --canny-high   Edge thresholds
  --blur                      Gaussian blur kernel size (odd int)
  --kernel                    Dilation kernel size (line thickness)
  --soften                    Final blur kernel size (odd int; 0 disables)
  --tone                      Blend faint original tone under ink (0/1)
  --tone-min / --tone-max     Tone range when --tone=1 (closer to 255 => fainter wash)
  --quality                   JPEG quality (1..100)
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path


def odd_int(v: str) -> int:
    i = int(v)
    if i < 0:
        raise argparse.ArgumentTypeError("must be >= 0")
    if i != 0 and i % 2 == 0:
        raise argparse.ArgumentTypeError("must be odd (or 0 to disable)")
    return i


def pos_int(v: str) -> int:
    i = int(v)
    if i <= 0:
        raise argparse.ArgumentTypeError("must be > 0")
    return i


def main(argv: list[str]) -> int:
    p = argparse.ArgumentParser(add_help=True)
    p.add_argument("in_path")
    p.add_argument("out_path")
    p.add_argument("--canny-low", type=pos_int, default=80)
    p.add_argument("--canny-high", type=pos_int, default=160)
    p.add_argument("--blur", type=odd_int, default=5, help="odd int; 0 disables")
    p.add_argument("--kernel", type=pos_int, default=2, help="dilation kernel size (line thickness)")
    p.add_argument("--kernel-shape", type=str, choices=("rect", "ellipse"), default="rect", help="kernel shape for dilation")
    p.add_argument("--soften", type=odd_int, default=3, help="odd int; 0 disables")
    p.add_argument("--tone", type=int, choices=(0, 1), default=0, help="blend faint tone under ink")
    p.add_argument("--tone-min", type=int, default=200, help="0..255; used when --tone=1")
    p.add_argument("--tone-max", type=int, default=255, help="0..255; used when --tone=1")
    p.add_argument("--quality", type=int, default=90)
    args = p.parse_args(argv)

    in_path = Path(args.in_path)
    out_path = Path(args.out_path)
    if not in_path.exists():
        print(f"error: input not found: {in_path}", file=sys.stderr)
        return 2

    # Import heavy deps only after basic arg validation.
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

    # Normalize contrast.
    img = cv2.equalizeHist(img)

    work = img
    if args.blur and args.blur >= 3:
        work = cv2.GaussianBlur(work, (args.blur, args.blur), 0)

    # Edge detection.
    edges = cv2.Canny(work, args.canny_low, args.canny_high)

    # Thicken edges.
    if args.kernel_shape == "ellipse":
        k = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (args.kernel, args.kernel))
    else:
        k = np.ones((args.kernel, args.kernel), np.uint8)
    edges = cv2.dilate(edges, k, iterations=1)

    # Invert to black lines on white.
    ink = 255 - edges

    if args.soften and args.soften >= 3:
        ink = cv2.GaussianBlur(ink, (args.soften, args.soften), 0)

    if args.tone == 1:
        # Blend tone underneath ink lines.
        # For "wash" effect: use a wider/darker tone range (e.g., 120-240) to show actual depth/form.
        # For subtle tone: use narrow/light range (e.g., 220-255).
        tmin = max(0, min(255, int(args.tone_min)))
        tmax = max(0, min(255, int(args.tone_max)))
        if tmax < tmin:
            tmin, tmax = tmax, tmin
        tone = cv2.normalize(img, None, tmin, tmax, cv2.NORM_MINMAX)

        # Smart blend: preserve edges (ink), show tone in non-edge areas.
        # Create an edge mask (0 = edge, 1 = non-edge) from the edges before inversion.
        edge_strength = 255 - edges  # Now: 255=no edge, 0=strong edge
        edge_mask = edge_strength.astype(np.float32) / 255.0

        # Blend: where edges are strong (mask→0), use ink (white/255 after inversion).
        # Where edges are weak (mask→1), allow tone to show through more.
        # Result: ink.astype(float) * (1 - mask * 0.7) + tone.astype(float) * (mask * 0.7)
        # Simplified: let tone darken non-edge areas more aggressively.
        alpha = edge_mask * 0.85  # 0.85 = how much tone shows through in non-edge areas
        final = ink.astype(np.float32) * (1.0 - alpha) + tone.astype(np.float32) * alpha
        ink = np.clip(final, 0, 255).astype(np.uint8)

    out_img = Image.fromarray(ink).convert("L")
    out_path.parent.mkdir(parents=True, exist_ok=True)

    q = max(1, min(100, int(args.quality)))
    # Always save JPEG (script assumes .jpg output).
    out_img.save(str(out_path), format="JPEG", quality=q, optimize=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
