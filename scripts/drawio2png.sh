#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 1 || $# -gt 2 ]]; then
  echo "Usage: $(basename "$0") <input.drawio> [output_dir]" >&2
  exit 1
fi

INPUT_FILE="$1"

if [[ ! -f "$INPUT_FILE" ]]; then
  echo "Error: File not found: $INPUT_FILE" >&2
  exit 1
fi

# Default output folder to the input file's directory if not provided
OUT_DIR="${2:-$(dirname "$INPUT_FILE")}"
mkdir -p "$OUT_DIR"

# Strip directory and .drawio extension for the output filename
BASENAME="$(basename "${INPUT_FILE%.drawio}")"
OUTPUT_FILE="${OUT_DIR%/}/${BASENAME}.png"

if ! command -v drawio >/dev/null 2>&1; then
  echo "Error: draw.io is not installed (make install installs it; on EL10 it needs EPEL)" >&2
  exit 1
fi

# macOS has a display, so no xvfb-run there. EL10 has no Xvfb: xwfb-run runs draw.io on Xwayland.
if [[ "$(uname -s)" == "Darwin" ]]; then
  drawio -x -f png -o "$OUTPUT_FILE" "$INPUT_FILE"
elif command -v xvfb-run >/dev/null 2>&1; then
  xvfb-run -a drawio -x -f png -o "$OUTPUT_FILE" "$INPUT_FILE" --no-sandbox
elif command -v xwfb-run >/dev/null 2>&1; then
  xwfb-run -- drawio -x -f png -o "$OUTPUT_FILE" "$INPUT_FILE" --no-sandbox
else
  echo "Error: no headless display for draw.io: install xorg-x11-server-Xvfb, xwayland-run (EL10) or xvfb" >&2
  exit 1
fi
echo "Exported: $OUTPUT_FILE"
