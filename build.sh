#!/usr/bin/env bash
# Builds the flycast-wasm Dreamcast core and assembles a local EmulatorJS site.
# Run inside WSL2 (Ubuntu) or Linux:  bash build.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
WORK="$ROOT/work"
SITE="$ROOT/site"
EMSDK_VERSION="${EMSDK_VERSION:-3.1.74}"   # flycast-wasm needs 3.1.74 or newer
FLYCAST_COMMIT="2c48c01"                   # upstream commit the patch targets
# EmulatorJS's RetroArch fork, last commit before flycast-wasm's verified build (2026-08-01).
EJS_RA_COMMIT="${EJS_RA_COMMIT:-ad2ca2a62fbef8f6742819bba7652e66ff12ebe0}"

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
PATCH="$PWD/patches/wasm-jit-phase1-modified.patch"
# A source tree without the marker is a half-finished earlier run: start it over.
if [ -d source ] && [ ! -f source/.flycast-web-patched ]; then
  echo "Removing incomplete Flycast checkout from an earlier run"
  rm -rf source
fi
if [ ! -d source ]; then
  git clone https://github.com/flyinghead/flycast.git source
  (
    cd source
    git checkout "$FLYCAST_COMMIT"
    git submodule update --init --recursive
    # Some upstream files use CRLF line endings, but the patch was saved with LF,
    # so git can't match them (shell/libretro/audiostream.cpp). Convert the
    # files the patch touches to LF first.
    grep '^+++ b/' "$PATCH" | sed 's#^+++ b/##' | while read -r f; do
      if [ -f "$f" ] && grep -q $'\r' "$f"; then
        echo "Converting CRLF to LF: $f"
        sed -i 's/\r$//' "$f"
      fi
    done
    git apply "$PATCH"
    mkdir -p core/rec-wasm
    cp ../patches/rec_wasm.cpp ../patches/wasm_emit.h \
       ../patches/wasm_module_builder.h ../patches/fly_instrument.h core/rec-wasm/
    touch .flycast-web-patched
  )
fi
cd "$WORK"

# --- 4. EmulatorJS's RetroArch objects (build-prod.sh links against them) -----
# build-prod.sh expects a RetroArch tree compiled for Emscripten, with objects in
# obj-emscripten/. Flags match its link step: full asyncify, WebGL2, CHD, 7-Zip,
# no threads. The final RetroArch link is expected to fail (an empty placeholder
# stands in for the core); only the objects are needed.
if [ ! -d EJS-RetroArch/.git ]; then
  rm -rf EJS-RetroArch
  git init -q EJS-RetroArch
  git -C EJS-RetroArch remote add origin https://github.com/EmulatorJS/RetroArch.git
  git -C EJS-RetroArch fetch -q --depth 1 origin "$EJS_RA_COMMIT"
  git -C EJS-RetroArch -c advice.detachedHead=false checkout -q FETCH_HEAD
fi
if [ ! -f EJS-RetroArch/obj-emscripten/.flycast-web-built ]; then
  (
    cd EJS-RetroArch
    rm -f libretro_emscripten.a
    emar rcs libretro_emscripten.a
    set +e
    emmake make -k -f Makefile.emulatorjs \
      HAVE_7ZIP=1 HAVE_CHD=1 HAVE_THREADS=0 PTHREAD_POOL_SIZE=0 ASYNC=1 \
      HAVE_OPENGLES3=1 HAVE_AL=0 HAVE_RWEBAUDIO=1 \
      TARGET=flycast_libretro.js -j"$(nproc)" 2>&1 | tee ../ejs-retroarch-build.log
    set -e
    rm -f flycast_libretro.js flycast_libretro.wasm libretro_emscripten.a
  )
  if grep -Eq '\.(c|cpp|m):[0-9]+:[0-9]+: (fatal )?error' ejs-retroarch-build.log; then
    echo "RetroArch objects failed to compile; see work/ejs-retroarch-build.log"
    grep -E '\.(c|cpp|m):[0-9]+:[0-9]+: (fatal )?error' ejs-retroarch-build.log | head -20
    exit 1
  fi
  obj_count="$(find EJS-RetroArch/obj-emscripten -name '*.o' | wc -l)"
  echo "RetroArch objects compiled: $obj_count"
  if [ "$obj_count" -lt 50 ]; then
    echo "Too few RetroArch objects; see work/ejs-retroarch-build.log"
    exit 1
  fi
  touch EJS-RetroArch/obj-emscripten/.flycast-web-built
fi

# --- 5. Build the core --------------------------------------------------------
# Link Flycast's bundled libzip, which flycast-wasm's link step leaves out.
python3 "$ROOT/tools/patch_build_prod.py" flycast-wasm/build-prod.sh
(
  cd flycast-wasm
  # tools/gl_override.js answers GL_EXTENSIONS without raising GL_INVALID_ENUM,
  # which otherwise made RetroArch's video driver fail (black screen for every game).
  EJS_RA="$WORK/EJS-RetroArch" OUT_DIR="$WORK/flycast-wasm/out" \
    GL_OVERRIDE="$ROOT/tools/gl_override.js" bash build-prod.sh
)
WASM="$WORK/flycast-wasm/out/flycast_libretro.wasm"
JS="$WORK/flycast-wasm/out/flycast_libretro.js"
if [ ! -f "$WASM" ] || [ ! -f "$JS" ]; then
  echo "Build finished but the core files are missing from work/flycast-wasm/out. Check build-prod.sh output above."
  exit 1
fi
echo "Core built: $WASM ($(du -h "$WASM" | cut -f1))"

# --- 6. EmulatorJS (pinned; tested with this core) ----------------------------
EJS_TAG="${EJS_TAG:-v4.2.3}"
if [ -d EmulatorJS ] && [ "$(git -C EmulatorJS describe --tags 2>/dev/null)" != "$EJS_TAG" ]; then
  rm -rf EmulatorJS
fi
if [ ! -d EmulatorJS ]; then
  echo "Using EmulatorJS $EJS_TAG"
  git clone --depth 1 --branch "$EJS_TAG" https://github.com/EmulatorJS/EmulatorJS.git
fi
rm -rf "$SITE/data"
cp -r EmulatorJS/data "$SITE/data"
mkdir -p "$SITE/data/cores"
# Keep folders when extracting BIOS zips, so dc/dc_boot.bin lands where Flycast looks.
python3 "$ROOT/tools/patch_emulatorjs.py" "$SITE/data/src/emulator.js"

# --- 7. package the core the way EmulatorJS expects (.data = 7z archive) ----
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
# Core report: a new buildStart per build lets EmulatorJS cache the core between
# visits and fetch a fresh copy after each update (without it, nothing is cached).
mkdir -p "$SITE/data/cores/reports"
printf '{"buildStart": %s, "options": {"defaultWebGL2": true}}\n' "$(date +%s)" \
  > "$SITE/data/cores/reports/flycast.json"

# --- 8. BIOS (optional, your own dump) ----------------------------------------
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
