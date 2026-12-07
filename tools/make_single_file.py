"""Build a single-file version of the site that runs when opened from disk.

Embeds EmulatorJS's scripts and styles, the zip and 7z extractors, and the
Flycast core into one HTML file. Opened from a computer's Downloads folder
(file://, e.g. on a Chromebook) it needs no web server and no internet.

What a file:// page needs that a web server would otherwise provide:
- Every file EmulatorJS loads is served from a blob: URL through EJS_paths.
- EmulatorJS revokes a blob: URL after fetching it once, but fetches its
  extractors again for every archive, so embedded URLs are kept alive.
- AudioWorklet refuses blob: modules on file:// pages (their origin is null),
  which would drop flycast-wasm's worklet audio back to the choppier path, so
  blob: worklet modules are re-read and passed as data: URLs.
- The cross-origin isolation service worker is left out: service workers don't
  run on file://, and this core doesn't need SharedArrayBuffer.

Usage: python3 make_single_file.py SITE_DIR OUTPUT_HTML
"""
import base64
import json
import os
import re
import sys

SCRIPTS = ["emulator.js", "nipplejs.js", "shaders.js", "storage.js", "gamepad.js",
           "GameManager.js", "socket.io.min.js", "compression.js"]
REVOKE = 'if (path.startsWith("blob:")) URL.revokeObjectURL(path);'
KEEP_EMBEDDED = ('if (path.startsWith("blob:") && !(window.__dcEmbedded && '
                 'window.__dcEmbedded.has(path))) URL.revokeObjectURL(path);')

BOOT = r"""<script>
/* Single-file build: everything the emulator needs is embedded below. */
window.__dcOffline = (() => {
  const ASSETS = __ASSETS__;

  // AudioWorklet can't load blob: modules from a file:// page, so pass them as data: URLs.
  if (location.protocol === 'file:' && window.AudioWorklet) {
    const addModule = AudioWorklet.prototype.addModule;
    AudioWorklet.prototype.addModule = async function (url, options) {
      if (typeof url === 'string' && url.startsWith('blob:')) {
        const text = await (await fetch(url)).text();
        url = 'data:text/javascript;base64,' + btoa(unescape(encodeURIComponent(text)));
      }
      return addModule.call(this, url, options);
    };
  }

  function decode(b64) {
    const bin = atob(b64);
    const out = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
    return out;
  }

  let built = null;
  return {
    // Turn the embedded files into blob: URLs (done when a game starts, not on page load).
    build() {
      if (built) return built;
      const paths = {};
      const urls = new Set();
      for (const [name, asset] of Object.entries(ASSETS)) {
        const url = URL.createObjectURL(new Blob([asset.b64 ? decode(asset.b64) : asset.text], { type: asset.type }));
        paths[name] = url;
        urls.add(url);
      }
      // EmulatorJS picks the core's file name by threads and WebGL support.
      for (const name of ['flycast-wasm.data', 'flycast-thread-wasm.data', 'flycast-legacy-wasm.data',
                          'flycast-thread-legacy-wasm.data', 'flycast-legacy-thread-wasm.data']) {
        paths[name] = paths['core.data'];
      }
      window.__dcEmbedded = urls;
      built = { loader: paths['loader.js'], paths };
      return built;
    },
  };
})();
document.documentElement.classList.add('offline');
</script>
"""


def main(site, output):
    def read_text(*parts):
        with open(os.path.join(site, *parts), encoding="utf-8") as f:
            return f.read()

    def read_bytes(*parts):
        with open(os.path.join(site, *parts), "rb") as f:
            return f.read()

    assets = {}
    for name in SCRIPTS:
        assets[name] = {"type": "text/javascript", "text": read_text("data", "src", name)}
    emulator = assets["emulator.js"]["text"]
    if emulator.count(REVOKE) != 1:
        sys.exit("emulator.js changed: can't keep embedded blob URLs alive; update make_single_file.py")
    assets["emulator.js"]["text"] = emulator.replace(REVOKE, KEEP_EMBEDDED)
    assets["loader.js"] = {"type": "text/javascript", "text": read_text("data", "loader.js")}
    assets["emulator.css"] = {"type": "text/css", "text": read_text("data", "emulator.css")}
    for name in ["extract7z.js", "extractzip.js"]:
        assets[name] = {"type": "text/javascript", "text": read_text("data", "compression", name)}
    assets["flycast.json"] = {"type": "application/json", "text": read_text("data", "cores", "reports", "flycast.json")}
    assets["core.data"] = {"type": "application/octet-stream",
                           "b64": base64.b64encode(read_bytes("data", "cores", "flycast-wasm.data")).decode("ascii")}

    # JSON is valid JavaScript; escape "</" so no embedded text can close the <script> tag.
    blob = json.dumps(assets, ensure_ascii=True, separators=(",", ":")).replace("</", "<\\/")
    boot = BOOT.replace("__ASSETS__", blob)

    page = read_text("index.html")
    page, removed = re.subn(r"<!-- On hosts that can't send COOP/COEP.*?-->\s*<script src=\"coi-serviceworker\.js\"></script>\s*",
                            "", page, flags=re.S)
    if removed != 1 or "coi-serviceworker.js" in page:
        sys.exit("index.html changed: can't remove the service worker script; update make_single_file.py")
    marker = "\n<script>\n"
    if page.count(marker) != 1:
        sys.exit("index.html changed: expected exactly one inline <script>; update make_single_file.py")
    page = page.replace(marker, "\n" + boot + "<script>\n", 1)

    with open(output, "w", encoding="utf-8") as f:
        f.write(page)
    print(f"{output}: {os.path.getsize(output) / 1024 / 1024:.1f} MB single-file build")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
