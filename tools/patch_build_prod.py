"""Patch flycast-wasm's build-prod.sh to link Flycast's bundled libzip.

build-prod.sh lists Flycast's static archives one by one in its link step and
leaves out libzip, while --allow-undefined hides the gap. Flycast reads its
zipped resources (message translations) with libzip, so any error message,
such as "This media cannot be loaded", aborted the core with
"missing function: zip_source_buffer_create" instead of being shown.

Usage: python3 patch_build_prod.py path/to/flycast-wasm/build-prod.sh
Fails loudly if the expected line isn't found, e.g. after a flycast-wasm update.
"""
import sys

MARKER = "# flycast-web: link libzip"
ANCHOR = '  "$BUILD_DIR/core/deps/xxHash/cmake_unofficial/libxxhash.a" \\\n'
ADDED = '  $(find "$BUILD_DIR/core/deps/libzip" -name libzip.a | head -1) \\\n'


def main(path):
    with open(path, encoding="utf-8") as f:
        src = f.read()
    if MARKER in src:
        print(f"{path}: libzip already linked")
        return
    if src.count(ANCHOR) != 1:
        sys.exit(f"{path}: expected the libxxhash.a link line exactly once; "
                 "flycast-wasm has changed, update tools/patch_build_prod.py.")
    src = src.replace(ANCHOR, ANCHOR + ADDED, 1)
    src = src.replace('echo "=== STEP 3:',
                      MARKER + " (Flycast reads its zipped resources with it)\n"
                      'echo "=== STEP 3:', 1)
    with open(path, "w", encoding="utf-8") as f:
        f.write(src)
    print(f"{path}: libzip added to the link step")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
