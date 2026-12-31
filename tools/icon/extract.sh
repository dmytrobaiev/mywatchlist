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
