#!/usr/bin/env python3
"""Builds the app logo and the adaptive-icon layers from the "comet" artwork.

Usage (from the repo root): python3 tools/icon/build_comet_icon.py "<source.png>"
then tools/icon/extract.sh --layers-ready (mipmaps) and
tools/heavy.sh dart run flutter_launcher_icons (legacy icon, iOS).

Source: a square picture of white "mwL" letters on a starry blue sky, drawn as a
rounded square with black corners.

Outputs:
- assets/images/mwl-black-bg.png: the logo as a full 1024 px square (the black
  corners filled with the sky), used in the app and as flutter_launcher_icons' source.
- assets/images/app_icon/background.png: the sky without the letters.
- assets/images/app_icon/foreground.png and monochrome.png: the white letters on
  transparency, scaled into the 66 dp safe zone of a 108 dp adaptive icon.
"""

import sys

import numpy as np
from PIL import Image, ImageFilter

SIZE = 1024


def diffuse(img: np.ndarray, hole: np.ndarray, iterations: int) -> np.ndarray:
    """Fills the [hole] pixels of [img] (float RGB) with the average of their
    neighbours, repeated: a smooth continuation of the surrounding sky."""
    out = img.copy()
    known = ~hole
    # Start the hole from the mean of the known pixels around it.
    out[hole] = img[known].mean(axis=0)
    for _ in range(iterations):
        padded = np.pad(out, ((1, 1), (1, 1), (0, 0)), mode='edge')
        avg = (padded[:-2, 1:-1] + padded[2:, 1:-1] + padded[1:-1, :-2] + padded[1:-1, 2:]) / 4
        out[hole] = avg[hole]
    return out


def inpaint(img: np.ndarray, hole: np.ndarray) -> np.ndarray:
    """Coarse-to-fine diffusion: solve at 1/4 size, upscale as the start, refine."""
    h, w, _ = img.shape
    small = np.asarray(Image.fromarray(img.astype(np.uint8)).resize((w // 4, h // 4), Image.BILINEAR), dtype=np.float32)
    small_hole = np.asarray(Image.fromarray(hole.astype(np.uint8) * 255).resize((w // 4, h // 4), Image.BILINEAR)) > 0
    small = diffuse(small, small_hole, 1500)
    up = np.asarray(Image.fromarray(small.clip(0, 255).astype(np.uint8)).resize((w, h), Image.BILINEAR), dtype=np.float32)
    start = img.copy()
    start[hole] = up[hole]
    out = start.copy()
    for _ in range(300):
        padded = np.pad(out, ((1, 1), (1, 1), (0, 0)), mode='edge')
        avg = (padded[:-2, 1:-1] + padded[2:, 1:-1] + padded[1:-1, :-2] + padded[1:-1, 2:]) / 4
        out[hole] = avg[hole]
    return out


def main(src_path: str) -> None:
    src = Image.open(src_path).convert('RGB').resize((SIZE, SIZE), Image.LANCZOS)
    rgb = np.asarray(src, dtype=np.float32)
    lo = rgb.min(axis=2)
    hi = rgb.max(axis=2)

    # Black corners outside the rounded square.
    yy, xx = np.mgrid[0:SIZE, 0:SIZE]
    corner_zone = ((xx < 260) | (xx > SIZE - 260)) & ((yy < 260) | (yy > SIZE - 260))
    corners = corner_zone & (hi < 40)
    corners = np.asarray(Image.fromarray(corners.astype(np.uint8) * 255).filter(ImageFilter.MaxFilter(9))) > 0

    # The letters: near-white pixels in the middle band (the stars are tiny and
    # elsewhere, so the band keeps them out).
    band = (yy > SIZE * 0.30) & (yy < SIZE * 0.66) & (xx > SIZE * 0.06) & (xx < SIZE * 0.94)
    letters_soft = np.clip((lo - 110) / (235 - 110), 0, 1) * band
    # An opening (erode then dilate) drops the stars caught in the band: the letter
    # strokes are far thicker than 9 px.
    solid = Image.fromarray(((letters_soft > 0.5) * 255).astype(np.uint8))
    opened = solid.filter(ImageFilter.MinFilter(9)).filter(ImageFilter.MaxFilter(15))
    keep = np.asarray(opened.filter(ImageFilter.MaxFilter(7))) > 0
    letters_soft = letters_soft * keep
    letters = letters_soft > 0.02
    # Grown wide enough to cover the letters' dark drop shadow too.
    letters_grown = np.asarray(Image.fromarray(letters.astype(np.uint8) * 255).filter(ImageFilter.MaxFilter(31))) > 0

    # 1. The logo as a full square: corners filled with the sky.
    logo = inpaint(rgb, corners)
    Image.fromarray(logo.clip(0, 255).astype(np.uint8)).save('assets/images/mwl-black-bg.png', optimize=True)

    # 2. The sky alone: the letters (and the corners) filled too.
    sky = inpaint(logo, letters_grown)
    Image.fromarray(sky.clip(0, 255).astype(np.uint8)).save('assets/images/app_icon/background.png', optimize=True)

    # 3. The letters: white with the source's soft edge as alpha, cropped, then
    #    569 px wide on the 1024 canvas (the 66 dp safe circle of 108 dp).
    alpha = Image.fromarray((letters_soft * 255).astype(np.uint8))
    box = alpha.getbbox()
    alpha = alpha.crop(box)
    width = 569
    height = round(alpha.height * width / alpha.width)
    alpha = alpha.resize((width, height), Image.LANCZOS)
    canvas = Image.new('L', (SIZE, SIZE), 0)
    canvas.paste(alpha, ((SIZE - width) // 2, (SIZE - height) // 2))
    for name in ('foreground', 'monochrome'):
        layer = Image.new('RGBA', (SIZE, SIZE), (255, 255, 255, 0))
        layer.putalpha(canvas)
        layer.save(f'assets/images/app_icon/{name}.png', optimize=True)


if __name__ == '__main__':
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
