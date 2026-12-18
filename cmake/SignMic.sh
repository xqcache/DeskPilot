#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -f .signing-identity ]]; then
  identity="$(cat .signing-identity)"
  [[ "$identity" == "$(shasum -a 1 .local-signing/DeskPilot.cer | awk '{print toupper($1)}')" && "$identity" == "${SIGN_IDENTITY:-$identity}" ]]
elif [[ "${GITHUB_ACTIONS:-}" == true && "${SIGN_IDENTITY:-}" == "-" ]]; then
  identity=-
else
  echo 'Run ./configure-signing.sh first' >&2
  exit 1
fi
codesign --force --sign "$identity" --timestamp=none "$1"
codesign --verify --strict "$1"
