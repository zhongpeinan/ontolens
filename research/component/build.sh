#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)
experiment="$root/research/component"
out=$(mkdir -p "$1" && cd "$1" && pwd)
: "${WIT_BINDGEN:=wit-bindgen}" "${WASM_TOOLS:=wasm-tools}" "${JCO:=jco}"

stage="$out/module"
if [[ -e "$stage" ]]; then
  echo "Choose a fresh output directory ($stage already exists)." >&2
  exit 1
fi
mkdir -p "$stage"
cp "$root/moon.mod" "$stage/"
for package in adapter codec diagnostic index model validation host; do
  cp -R "$root/$package" "$stage/"
done

"$WIT_BINDGEN" moonbit "$experiment/wit" --out-dir "$stage" \
  --ignore-module-file --project-name zhongpeinan/ontolens
guest="$stage/gen/interface/ontolens/research/inspection"
sed -i.bak '/^declare pub fn/d' "$guest/top.mbt"
rm "$guest/top.mbt.bak"
if [[ ${RAW_BINDINGS:-0} != 1 ]]; then
  python3 "$experiment/fix_abi.py" "$guest/ffi.mbt"
fi

js="$stage/reused_js"
mkdir -p "$js"
sed -n '/^import {/,/^}/p' "$root/host/bridge/moon.pkg" > "$js/moon.pkg"
cat "$js/moon.pkg" >> "$guest/moon.pkg"
cat >> "$js/moon.pkg" <<'PKG'

supported_targets = "js"

pkgtype(kind: "foreign_library")

options(link: { "js": { "format": "esm" } })
PKG

for package in "$guest" "$js"; do
  sed '/^\/\/\/ JS host bridge entrypoint/,$d' "$root/host/bridge/bridge.mbt" |
    sed '$d' > "$package/diagnostics.mbt"
  cp "$experiment/core.mbt" "$package/core.mbt"
done
cp "$experiment/guest.mbt" "$guest/guest.mbt"
cp "$experiment/js.mbt" "$js/js.mbt"

cd "$stage"
moon build --target wasm --release gen
moon build --target js --release host/bridge
moon build --target js --release reused_js

cp _build/js/release/build/host/bridge/bridge.js "$out/bridge.mjs"
cp _build/js/release/build/reused_js/reused_js.js "$out/reused-js.mjs"
"$WASM_TOOLS" component embed "$experiment/wit" _build/wasm/release/build/gen/gen.wasm \
  --encoding utf16 -o "$out/embedded.wasm"
"$WASM_TOOLS" component new "$out/embedded.wasm" -o "$out/inspection.wasm"
"$WASM_TOOLS" validate "$out/inspection.wasm"
"$JCO" transpile "$out/inspection.wasm" -o "$out/jco"
