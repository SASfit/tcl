#!/bin/sh
# Automates downloading release assets from GitHub based on platform, architecture, and mode.
# Compatible with dash (/bin/sh).
# The script validates required environment variables, checks dependencies (curl, python3), and
# matches asset patterns dynamically for efficient retrieval.
set -eu
set -x

# Check required programs
if ! command -v curl > /dev/null 2>&1; then
  echo "Error: curl is not installed or not in PATH" >&2
  exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
  echo "Error: python3 is not installed or not in PATH" >&2
  exit 1
fi

OWNER="SASfit"
REPO="tcl"

PLATFORM="${PLATFORM:-linux}"     # linux|windows|macos
ARCH="${ARCH:-x86_64}"            # x86_64|arm64|aarch64
MODE="${MODE:-release}"           # release|debug

# Optional: override output filename/path
OUT="${OUT:-}"

case "$PLATFORM" in
  linux|windows|macos) ;;
  *) echo "Invalid PLATFORM='$PLATFORM' (expected: linux|windows|macos)" >&2; exit 2 ;;
esac

case "$ARCH" in
  x86_64|arm64|aarch64) ;;
  *) echo "Invalid ARCH='$ARCH' (expected: x86_64|arm64|aarch64)" >&2; exit 2 ;;
esac

case "$MODE" in
  release|debug) ;;
  *) echo "Invalid MODE='$MODE' (expected: release|debug)" >&2; exit 2 ;;
esac

api_url="https://api.github.com/repos/${OWNER}/${REPO}/releases/latest"

# Fetch release JSON (handle rate limit / errors as best as possible)
jsonfn="$(mktemp)"
curl -fsSL "$api_url" > "$jsonfn"

# Pick the right asset:
# We match names ending with _<platform>_<arch>_<mode>.tar.xz
# Example expected names:
#   tcl-<tag>_linux_x86_64_release.tar.xz
#   tcl_linux_aarch64_debug.tar.xz
pattern="_${PLATFORM}_${ARCH}_${MODE}\\.tar\\.xz$"

asset_info="$(
  python3 - "$pattern" "$jsonfn" <<'PY'
import json, re, sys
pattern = sys.argv[1]
with open(sys.argv[2]) as fd:
  data = json.load(fd)
assets = data.get("assets") or []
rx = re.compile(pattern)

matches = []
for a in assets:
  name = a.get("name","")
  url = a.get("browser_download_url","")
  if rx.search(name) and url:
    matches.append((name, url))

if not matches:
  # Print available assets for debugging
  names = [a.get("name","") for a in assets]
  sys.stderr.write("No matching asset found.\n")
  sys.stderr.write(f"Wanted pattern: {pattern}\n")
  sys.stderr.write("Available assets:\n")
  for n in names:
    sys.stderr.write(f"  - {n}\n")
  sys.exit(3)

# If multiple match, prefer the shortest name (usually the most canonical),
# otherwise just take the first match.
matches.sort(key=lambda t: (len(t[0]), t[0]))
name, url = matches[0]
print(name)
print(url)
PY
)"
rm "$jsonfn"
asset_name="$(printf '%s\n' "$asset_info" | sed -n '1p')"
download_url="$(printf '%s\n' "$asset_info" | sed -n '2p')"

if [ -z "$OUT" ]; then
  OUT="$asset_name"
fi

echo "Repo:        ${OWNER}/${REPO}"
echo "Platform:    ${PLATFORM}"
echo "Arch:        ${ARCH}"
echo "Mode:        ${MODE}"
echo "Asset:       ${asset_name}"
echo "URL:         ${download_url}"
echo "Downloading: ${OUT}"

curl -fL --retry 3 --retry-delay 1 -o "$OUT" "$download_url"

echo "Done."
