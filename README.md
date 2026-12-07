# Dreamcast in the browser (flycast-wasm)

Builds the [flycast-wasm](https://github.com/nasomers/flycast-wasm) core and runs it with [EmulatorJS](https://github.com/EmulatorJS/EmulatorJS) in the browser.

## Play online

**https://iordbeerus.github.io/DreamCast-To-Webassembly/**

Pick your BIOS files (optional) and a game file. Both stay on your device and are never uploaded.
The first visit reloads once while a helper service worker turns on multi-threading.

The site is rebuilt and deployed by GitHub Actions on every push to `main` (`.github/workflows/pages.yml`).
One-time setup for the repo owner: **Settings → Pages → Build and deployment → Source: GitHub Actions**.

Source code: this repo, [flycast-wasm](https://github.com/nasomers/flycast-wasm) and [Flycast](https://github.com/flyinghead/flycast) (GPLv2), [EmulatorJS](https://github.com/EmulatorJS/EmulatorJS) (GPLv3), [coi-serviceworker](https://github.com/gzuidhof/coi-serviceworker) (MIT).

## Run it locally on Windows

1. Install WSL2 once, from PowerShell as admin: `wsl --install`, then reboot and finish the Ubuntu setup.
2. In Ubuntu, put this folder in your Linux home (e.g. `~/flycast-web`). Building from `/mnt/c/...` is much slower.
3. Optional: copy your own Dreamcast BIOS dump into `bios/` as `dc_boot.bin` and `dc_flash.bin`.
   Without it, the page asks Flycast for its built-in HLE BIOS, which may not work with every game.
4. Build (the first run downloads Emscripten and the sources, so allow a while):
   ```
   bash build.sh
   ```
5. Serve and open:
   ```
   python3 serve.py
   ```
   Then open http://localhost:8080 in Chrome or Firefox on Windows and pick a game file.

## Tips

- Start with free Dreamcast homebrew in CDI format, then try your own disc dumps (CHD is best).
- If the page warns it isn't cross-origin isolated, you opened it some other way than through `serve.py`.
- Windows CE titles (e.g. Sega Rally 2) don't run yet: the JIT lacks SH4 MMU support.

## If something fails

- **Build step:** the output of `build-prod.sh` says what's missing; `sudo apt install ninja-build build-essential` covers most gaps.
- **"Core not found" / blank screen:** open the browser console (F12) and note which `data/cores/...` file it requested.
  The packaging step guesses EmulatorJS's naming; rename a copy to match if it differs.
