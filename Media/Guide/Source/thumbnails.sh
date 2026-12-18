#!/bin/bash
# Generate small previews, leaving original PNGs and their checksums intact.
set -euo pipefail
cd "$(dirname "$0")/../../.."
command -v cwebp >/dev/null
preview() {
  local section="$1" width="$2" source stem
  shift 2
  mkdir -p "Media/Guide/Thumbs/$section"
  for source in "$@"; do
    stem="$(basename "$source" .png)"
    cwebp -quiet -q 74 -m 6 -sharp_yuv -resize "$width" 0 "$source" \
      -o "Media/Guide/Thumbs/$section/$stem.webp"
  done
}

preview promo 408 Media/Promo/PNG/*.png
preview finder 384 Media/Guide/*.png
preview v1 288 Media/Design-v1/PNG/*.png
preview native 324 Media/Native-0.4.0/*.png
preview current 440 Media/Native-0.5.0/*.png
preview artwork 180 Resources/Artwork/*.png
