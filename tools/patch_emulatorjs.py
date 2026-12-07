"""Patch EmulatorJS so BIOS archives keep their folders when extracted.

EmulatorJS flattens every file it extracts from a BIOS archive into one folder,
so dc/dc_boot.bin becomes /dc_boot.bin. Flycast reads its BIOS from
<system folder>/dc/, so a real BIOS would never be found. This keeps the folder
structure for BIOS archives only; games and other cores are unaffected.

Usage: python3 patch_emulatorjs.py path/to/data/src/emulator.js
Fails loudly if the expected code isn't found, e.g. after an EmulatorJS update.
"""
import sys

ORIGINAL = """                    if (k.endsWith("/")) continue;
                    this.gameManager.FS.writeFile(coreFilePath + k.split("/").pop(), data[k]);"""

PATCHED = """                    if (k.endsWith("/")) continue;
                    if (type === "bios" && k.includes("/")) {
                        // flycast-web patch: keep folders in BIOS archives (Flycast reads <system>/dc/).
                        const biosPath = coreFilePath + k.replace(/^\\/+/, "");
                        this.gameManager.FS.mkdirTree(biosPath.substring(0, biosPath.lastIndexOf("/")));
                        this.gameManager.FS.writeFile(biosPath, data[k]);
                        continue;
                    }
                    this.gameManager.FS.writeFile(coreFilePath + k.split("/").pop(), data[k]);"""

MARKER = "flycast-web patch: keep folders in BIOS archives"


def main(path):
    with open(path, encoding="utf-8") as f:
        src = f.read()
    if MARKER in src:
        print(f"{path}: already patched")
        return
    count = src.count(ORIGINAL)
    if count != 1:
        sys.exit(f"{path}: expected the BIOS extraction code exactly once, found {count}. "
                 "EmulatorJS has changed; update tools/patch_emulatorjs.py.")
    with open(path, "w", encoding="utf-8") as f:
        f.write(src.replace(ORIGINAL, PATCHED))
    print(f"{path}: BIOS folder patch applied")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
