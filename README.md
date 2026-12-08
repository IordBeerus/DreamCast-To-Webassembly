# Dreamcast in the browser (flycast-wasm)

Builds the [flycast-wasm](https://github.com/nasomers/flycast-wasm) core and runs it with [EmulatorJS](https://github.com/EmulatorJS/EmulatorJS) in the browser.

## Play online

**https://iordbeerus.github.io/DreamCast-To-Webassembly/**

Pick your BIOS files (optional) and a game file. Both stay on your device and are never uploaded.
The page checks the BIOS files' sizes and checksums, and remembers them in your browser so you only pick them once
("Forget saved BIOS" removes them). Use a BIOS dumped from your own Dreamcast; this repo doesn't include or download one.
The first visit reloads once while a helper service worker turns on multi-threading.

The site is rebuilt and deployed by GitHub Actions on every push to `main` (`.github/workflows/pages.yml`).
One-time setup for the repo owner: **Settings → Pages → Build and deployment → Source: GitHub Actions**.

Source code: this repo, [flycast-wasm](https://github.com/nasomers/flycast-wasm) and [Flycast](https://github.com/flyinghead/flycast) (GPLv2), [EmulatorJS](https://github.com/EmulatorJS/EmulatorJS) (GPLv3), [coi-serviceworker](https://github.com/gzuidhof/coi-serviceworker) v0.1.7 (MIT, bundled in `vendor/`).

## Single-file version (Chromebooks, offline)

**https://iordbeerus.github.io/DreamCast-To-Webassembly/dreamcast-offline.html** (about 6 MB),
also on the [`offline-build`](https://github.com/IordBeerus/DreamCast-To-Webassembly/tree/offline-build) branch.

Download it, then open it from your Downloads folder in Chrome. Everything (emulator,
core, menus) is inside that one file, so it needs no web server and no internet.
Games and BIOS files are still picked from your device, the same as on the website.
It's rebuilt by `tools/make_single_file.py` on every push to `main`.

## Run it locally on Windows

1. Install WSL2 once, from PowerShell as admin: `wsl --install`, then reboot and finish the Ubuntu setup.
2. In Ubuntu, put this folder in your Linux home (e.g. `~/flycast-web`). Building from `/mnt/c/...` is much slower.
3. Optional: copy your own Dreamcast BIOS dump into `bios/` as `dc_boot.bin` and `dc_flash.bin`.
   Without it, the page asks Flycast for its built-in HLE BIOS, which may not work with every game.
4. Build (the first run downloads Emscripten and the sources, so allow a while):
   ```
   bash build.sh
   ```
5. Serve the `site/` folder with any static server. `serve.py` is optional:
   ```
   python3 serve.py                      # sends the isolation headers itself
   python3 -m http.server 8080 -d site   # plain Python server
   npx serve site                        # Node
   ```
   VS Code's Live Server extension pointed at `site/` works too.
   Then open http://localhost:8080 (or the port your server prints) in Chrome or Firefox and pick a game file.

Servers other than `serve.py` don't send the cross-origin isolation headers, so the bundled
`coi-serviceworker.js` adds them in the browser. The page reloads once on the first visit while it turns on.

**Why not just double-click `index.html`?** Browsers block what the emulator needs on `file://` pages:
service workers don't run there, the core files can't be fetched, and multi-threading is unavailable.
Use any local server above, or the online version.

## Tips

- Start with free Dreamcast homebrew in CDI format, then try your own disc dumps (CHD is best).
- A GDI dump is a `.gdi` file plus several track files, and the page takes one file. Convert it to a single CHD first:
  `chdman createcd -i game.gdi -o game.chd` (`chdman` comes with MAME).
- Service workers need `localhost` or HTTPS. Opening the site at `http://<your LAN IP>` from another device won't enable threads.
- If the page still warns that threads aren't available after a reload, check that the browser isn't in private mode, where service workers may be off.
- Windows CE titles (e.g. Sega Rally 2) don't run yet: the JIT lacks SH4 MMU support.
- Bios are on bios folder you download them and add them to the bios page.

## If something fails

- **Build step:** the output of `build-prod.sh` says what's missing; `sudo apt install ninja-build build-essential` covers most gaps.
- **"Core not found" / blank screen:** open the browser console (F12) and note which `data/cores/...` file it requested.
  The packaging step guesses EmulatorJS's naming; rename a copy to match if it differs.

  ## Where to get roms for it

  **Internet Archive:** use this link *https://archive.org/download/sega-dreamcast-roms* to get roms for the emulator.
