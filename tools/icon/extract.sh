#!/usr/bin/env bash
# Builds the app logo and the adaptive-icon layers from the "comet" artwork, then the
# mipmaps. Needs python3 (Pillow, numpy) and ImageMagick (`magick`). Run from the repo root:
#   tools/icon/extract.sh "<source.png>"
#   tools/heavy.sh dart run flutter_launcher_icons
# build_comet_icon.py writes assets/images/mwl-black-bg.png (the logo, full square) and
# assets/images/app_icon/{background,foreground,monochrome}.png.
set -euo pipefail
SRC=${1:?usage: tools/icon/extract.sh <source.png>}
OUT=assets/images/app_icon
mkdir -p "$OUT"
python3 -I tools/icon/build_comet_icon.py "$SRC"

# Adaptive layers at 108 dp for every density, referenced by
# mipmap-anydpi-v26/ic_launcher.xml (same layout as DailyAL).
RES=android/app/src/main/res
for d in mdpi:108 hdpi:162 xhdpi:216 xxhdpi:324 xxxhdpi:432; do
  dir=$RES/mipmap-${d%%:*}; px=${d##*:}
  mkdir -p "$dir"
  for name in foreground monochrome background; do
    magick "$OUT/$name.png" -resize ${px}x${px} "PNG32:$dir/ic_launcher_$name.png"
  done
done
mkdir -p $RES/mipmap-anydpi-v26
cat > $RES/mipmap-anydpi-v26/ic_launcher.xml <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
  <background android:drawable="@mipmap/ic_launcher_background"/>
  <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
  <monochrome android:drawable="@mipmap/ic_launcher_monochrome"/>
</adaptive-icon>
XML
cp $RES/mipmap-anydpi-v26/ic_launcher.xml $RES/mipmap-anydpi-v26/ic_launcher_round.xml

# Round logo of the pre-Android 12 launch screen (drawable/launch_background.xml): the
# whole logo cut to a circle, like the Android 12+ splash and the in-app loader.
mkdir -p $RES/drawable-nodpi
python3 -I - "$RES/drawable-nodpi/splash_logo.png" <<'PY'
import sys
from PIL import Image, ImageDraw
logo = Image.open('assets/images/mwl-black-bg.png').convert('RGBA').resize((480, 480), Image.LANCZOS)
big = Image.new('L', (1920, 1920), 0)
ImageDraw.Draw(big).ellipse((0, 0, 1919, 1919), fill=255)
logo.putalpha(big.resize((480, 480), Image.LANCZOS))
logo.save(sys.argv[1], optimize=True)
PY
