#!/usr/bin/env bash
# Builds the flycast-wasm Dreamcast core and assembles a local EmulatorJS site.
# Run inside WSL2 (Ubuntu) or Linux:  bash build.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
WORK="$ROOT/work"
SITE="$ROOT/site"
EMSDK_VERSION="${EMSDK_VERSION:-3.1.74}"   # flycast-wasm needs 3.1.74 or newer
FLYCAST_COMMIT="2c48c01"                   # upstream commit the patch targets

# --- 1. prerequisites ---------------------------------------------------------
missing=()
for tool in git python3 cmake make 7z; do
  command -v "$tool" >/dev/null 2>&1 || missing+=("$tool")
done
if [ ${#missing[@]} -gt 0 ]; then
  echo "Missing tools: ${missing[*]}"
  echo "Install them with:"
  echo "  sudo apt update && sudo apt install -y git python3 cmake make ninja-build p7zip-full build-essential"
  exit 1
fi
mkdir -p "$WORK" "$SITE"
cd "$WORK"

# --- 2. Emscripten (Linux copy; a Windows emsdk can't be used from WSL) ----
if [ ! -d emsdk ]; then
  git clone https://github.com/emscripten-core/emsdk.git
fi
./emsdk/emsdk install "$EMSDK_VERSION"
./emsdk/emsdk activate "$EMSDK_VERSION"
# shellcheck disable=SC1091
source ./emsdk/emsdk_env.sh

# --- 3. flycast-wasm, following its README "Building from source" ----------
if [ ! -d flycast-wasm ]; then
  git clone https://github.com/nasomers/flycast-wasm.git
fi
cd flycast-wasm
if [ ! -d source ]; then
  git clone https://github.com/flyinghead/flycast.git source
  (
    cd source
    git checkout "$FLYCAST_COMMIT"
    git submodule update --init --recursive
    git apply ../patches/wasm-jit-phase1-modified.patch
    mkdir -p core/rec-wasm
    cp ../patches/rec_wasm.cpp ../patches/wasm_emit.h \
       ../patches/wasm_module_builder.h ../patches/fly_instrument.h core/rec-wasm/
  )
fi
bash build-prod.sh

WASM="$(find . -name 'flycast_libretro.wasm' -printf '%T@ %p\n' | sort -n | tail -1 | cut -d' ' -f2-)"
if [ -z "$WASM" ]; then
  echo "Build finished but flycast_libretro.wasm was not found. Check build-prod.sh output above."
  exit 1
fi
JS="${WASM%.wasm}.js"
echo "Core built: $WASM"
cd "$WORK"

# --- 4. EmulatorJS (latest stable 4.x tag) ------------------------------------
if [ ! -d EmulatorJS ]; then
  EJS_TAG="$(git ls-remote --tags --refs https://github.com/EmulatorJS/EmulatorJS.git \
             | awk -F/ '{print $3}' | grep -E '^v?4\.[0-9]+(\.[0-9]+)*$' | sort -V | tail -1)"
  echo "Using EmulatorJS $EJS_TAG"
  git clone --depth 1 --branch "$EJS_TAG" https://github.com/EmulatorJS/EmulatorJS.git
fi
rm -rf "$SITE/data"
cp -r EmulatorJS/data "$SITE/data"
mkdir -p "$SITE/data/cores"

# --- 5. package the core the way EmulatorJS expects (.data = 7z archive) ----
PKG="$WORK/pkg"
rm -rf "$PKG" && mkdir -p "$PKG"
cp flycast-wasm/config/core.json "$PKG/core.json"
cp "$JS" "$PKG/flycast_libretro.js"
cp "$WASM" "$PKG/flycast_libretro.wasm"
for lic in flycast-wasm/LICENSE flycast-wasm/source/LICENSE; do
  [ -f "$lic" ] && { cp "$lic" "$PKG/license.txt"; break; }
done
rm -f "$WORK/flycast-wasm.data"
(cd "$PKG" && 7z a -t7z "$WORK/flycast-wasm.data" . >/dev/null)
# EmulatorJS picks a file name by threads/WebGL support; give it every variant.
for name in flycast-wasm flycast-thread-wasm flycast-legacy-wasm \
            flycast-thread-legacy-wasm flycast-legacy-thread-wasm; do
  cp "$WORK/flycast-wasm.data" "$SITE/data/cores/$name.data"
done

# --- 6. BIOS (optional, your own dump) ----------------------------------------
mkdir -p "$SITE/bios"
if [ -f "$ROOT/bios/dc_boot.bin" ] && [ -f "$ROOT/bios/dc_flash.bin" ]; then
  python3 - "$ROOT/bios" "$SITE/bios/dc_bios.zip" <<'PY'
import sys, zipfile, os
src, out = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for name in ("dc_boot.bin", "dc_flash.bin"):
        z.write(os.path.join(src, name), "dc/" + name)  # flycast looks in system/dc/
PY
  echo "BIOS packed into site/bios/dc_bios.zip"
else
  rm -f "$SITE/bios/dc_bios.zip"
  echo "No BIOS in ./bios - the page will try Flycast's built-in HLE BIOS instead."
fi

cp "$ROOT/index.html" "$SITE/index.html"
# Adds the cross-origin isolation headers on servers that can't send them,
# so site/ works on any static server, not only serve.py.
cp "$ROOT/vendor/coi-serviceworker/coi-serviceworker.js" "$SITE/coi-serviceworker.js"
echo
echo "Done. Serve the site/ folder with any static server, for example:"
echo "  python3 serve.py                      (sends the headers itself)"
echo "  python3 -m http.server 8080 -d site"
echo "  npx serve site"
echo "Then open http://localhost:8080 in Chrome or Firefox."
