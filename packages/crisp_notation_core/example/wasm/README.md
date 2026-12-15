# Run the core with WebAssembly

Use the repository's [Flutter SDK version](../../../../.github/workflows/ci.yml)
to run `flutter pub get` at the root. From this directory, compile the
example with the Dart executable from that SDK.

```sh
bash build.sh
node run_node.mjs
```

The script writes `wasm_smoke.wasm` and `main.wasm` with their JavaScript
loaders under `build/`. Run the smoke module with a WasmGC-capable Node.
It checks codec round trips, compressed archives, transposition, and
playback timing. A successful run ends with `WASM SMOKE OK` and counts.

## Call Dart from a browser

```sh
python3 -m http.server 8000
```

Open `http://localhost:8000/` in a browser with WasmGC support. After
[index.html](index.html) instantiates the module and invokes
[main.dart](main.dart), the browser can call these JavaScript functions.

```js
const notes = "c4:q d4 e4 f4 | g4:h a4";
const xml = globalThis.crisp_notationConvert(notes, "musicxml");
const summary = globalThis.crisp_notationInfo(notes);
```

Pass `musicxml`, `mscx`, or `abc` as the output format. Both functions
return strings. The browser demo converts and summarizes scores. To engrave
scores in a browser host, load SMuFL metadata and use the
[core layout and export APIs](../../../../docs/DART.md#lay-out-notation-and-export-it).
