"""Patch EmulatorJS (v4.2.3) for the Flycast core.

1. BIOS folders: EmulatorJS flattens every file it extracts from a BIOS
   archive into one folder, so dc/dc_boot.bin becomes /dc_boot.bin. Flycast
   reads its BIOS from <system folder>/dc/, so a real BIOS would never be
   found. Keep the folder structure for BIOS archives only.

2. First-run options: when a game has no saved settings yet, getCoreSettings()
   returns nothing and ignores EJS_defaultOptions, so the core starts with its
   own defaults. Flycast reads some options only at startup (threaded rendering,
   HLE BIOS), and with those wrong the game loads to a black screen. Fall back
   to the default options instead.

3. Verbose logging: EJS_DEBUG_XX both loads the unminified sources (needed,
   because the git checkout has no minified files) and turns on debug mode,
   which starts RetroArch with -v, logs every core message to the console and
   disables core caching. Debug mode now also needs EJS_VERBOSE, so the page
   can load the sources without slowing games down.

4. Game data without extra copies: the game file is written into the
   emulator's file system with FS.writeFile, which copies it. For a 700 MB
   disc that is one more 700 MB copy, enough to fail on a Chromebook. Game
   files are now handed to the file system as they are.

5. A hook before the game starts: window.EJS_beforeGameStart(FS, fileName)
   runs after the game file is written and before the core opens it. The page
   uses it to write a .gdi or .cue set's track files straight into the file
   system, instead of bundling them into a zip that is read, unpacked and
   copied again (three to four copies of a 1 GB disc set at once).

Usage: python3 patch_emulatorjs.py path/to/data/src/emulator.js
Fails loudly if the expected code isn't found, e.g. after an EmulatorJS update.
"""
import sys

PATCHES = [
    (
        "BIOS folders",
        "flycast-web patch: keep folders in BIOS archives",
        """                    if (k.endsWith("/")) continue;
                    this.gameManager.FS.writeFile(coreFilePath + k.split("/").pop(), data[k]);""",
        """                    if (k.endsWith("/")) continue;
                    if (type === "bios" && k.includes("/")) {
                        // flycast-web patch: keep folders in BIOS archives (Flycast reads <system>/dc/).
                        const biosPath = coreFilePath + k.replace(/^\\/+/, "");
                        this.gameManager.FS.mkdirTree(biosPath.substring(0, biosPath.lastIndexOf("/")));
                        this.gameManager.FS.writeFile(biosPath, data[k]);
                        continue;
                    }
                    this.gameManager.FS.writeFile(coreFilePath + k.split("/").pop(), data[k]);""",
    ),
    (
        "first-run options",
        "flycast-web patch: use default options on a game's first run",
        """        return "";
    }
    loadSettings() {""",
        """        // flycast-web patch: use default options on a game's first run, before any are saved.
        if (this.config.defaultOptions) {
            let rv = "";
            for (const k in this.config.defaultOptions) {
                let value = isNaN(this.config.defaultOptions[k]) ? `"${this.config.defaultOptions[k]}"` : this.config.defaultOptions[k];
                rv += `${k} = ${value}\\n`;
            }
            return rv;
        }
        return "";
    }
    loadSettings() {""",
    ),
    (
        "verbose logging",
        "flycast-web patch: verbose logging is opt-in",
        """        this.debug = (window.EJS_DEBUG_XX === true);""",
        """        // flycast-web patch: verbose logging is opt-in (EJS_DEBUG_XX alone only loads the sources).
        this.debug = (window.EJS_DEBUG_XX === true && window.EJS_VERBOSE === true);""",
    ),
    (
        "game data without copies (single file)",
        "flycast-web patch: game file handed over without a copy",
        """                    if (fileName === "!!notCompressedData") {
                        this.gameManager.FS.writeFile(altName, fileData);
                        fileNames.push(altName);
                    } else {
                        this.gameManager.FS.writeFile(`/${fileName}`, fileData);""",
        """                    if (fileName === "!!notCompressedData") {
                        // flycast-web patch: game file handed over without a copy.
                        this.flycastWebWriteOwned(altName, fileData);
                        fileNames.push(altName);
                    } else {
                        this.flycastWebWriteOwned(`/${fileName}`, fileData);""",
    ),
    (
        "hook before the game starts",
        "flycast-web patch: EJS_beforeGameStart hook",
        """                    resolve();
                });
            }
            const downloadFile = async () => {""",
        """                    // flycast-web patch: EJS_beforeGameStart hook, e.g. to add a disc set's tracks.
                    const hook = (typeof window.EJS_beforeGameStart === "function") ? window.EJS_beforeGameStart(this.gameManager.FS, this.fileName) : null;
                    Promise.resolve(hook).then(resolve, (e) => this.startGameError(String(e && e.message || e)));
                });
            }
            const downloadFile = async () => {""",
    ),
]

# Appended once at the end of emulator.js
APPENDIX = """
// flycast-web patch: write a file into the emulator's file system without copying it.
EmulatorJS.prototype.flycastWebWriteOwned = function (path, data) {
    const FS = this.gameManager.FS;
    const stream = FS.open(path, "w+");
    try { FS.write(stream, data, 0, data.length, 0, true); } finally { FS.close(stream); }
};
"""
APPENDIX_MARKER = "flycast-web patch: write a file into the emulator's file system without copying it."


def main(path):
    with open(path, encoding="utf-8") as f:
        src = f.read()
    for name, marker, original, patched in PATCHES:
        if marker in src:
            print(f"{path}: {name} patch already applied")
            continue
        count = src.count(original)
        if count != 1:
            sys.exit(f"{path}: expected the code for the {name} patch exactly once, found {count}. "
                     "EmulatorJS has changed; update tools/patch_emulatorjs.py.")
        src = src.replace(original, patched)
        print(f"{path}: {name} patch applied")
    if APPENDIX_MARKER not in src:
        src = src.rstrip("\n") + "\n" + APPENDIX
        print(f"{path}: file-system helper added")
    with open(path, "w", encoding="utf-8") as f:
        f.write(src)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
