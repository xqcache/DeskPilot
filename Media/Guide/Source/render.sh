#!/bin/bash
# Run from any directory on a Mac with Swift and FFmpeg.
set -euo pipefail
cd "$(dirname "$0")/../../.."
mkdir -p .build/guide
command -v ffmpeg >/dev/null
cat Media/Promo/Source/main.swift Media/Guide/Source/{Guide,Scenes}.swift > .build/guide/main.swift
swiftc .build/guide/main.swift -o .build/guide/deskpilot-demo
.build/guide/deskpilot-demo "$@"
