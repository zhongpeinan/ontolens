# MoonBit component inspection spike

Research for #9. The baseline is `354c94b6ff02866b9e748e40e593f6f7c5453a97`, which includes the semantic index from #4 and the Telora inspection path from #5. The spike builds in a scratch MoonBit module using the checkout's adapter, validator, index and inspection encoders.

The host extracts the Telora section and computes the SHA-256 using the same path as #5. WIT `load` accepts the decoded section and the host's digest and limits, then adapts and validates the section once and constructs one semantic index. Each owned `session` exposes overview and entity or relation lookup. Canonical resource destruction removes the index from the guest's session map. The component returns the existing inspection JSON or diagnostics as strings and keeps the recursive IR in MoonBit. The digest and extraction diagnostics belong to the host boundary.

## Reproduce

Tested on arm64 macOS 27.2.1 with Moon `0.1.20261207` (`454d7df`), moonc `v1.0.0-rc2+ca74ebe6d`, wit-bindgen `0.64.1`, wasm-tools `1.264.0`, Node `24.17.0`, jco `1.43.0`, Wasmtime CLI `48.0.11` and Wasmtime Python `48.0.0` on Python `3.9.6`.

Install the pinned MoonBit toolchain and place the released wit-bindgen and wasm-tools binaries on PATH, or set `WIT_BINDGEN` and `WASM_TOOLS` to their paths. From the repository root:

```sh
scratch=$(mktemp -d)
npm install --prefix "$scratch/jco" @bytecodealliance/jco@1.43.0
python3 -m pip install --target "$scratch/python" wasmtime==48.0.0
export JCO="$scratch/jco/node_modules/.bin/jco"

research/component/build.sh "$scratch/fixed"
node research/component/check.mjs "$scratch/fixed"
PYTHONPATH="$scratch/python" python3 research/component/wasmtime_check.py "$scratch/fixed"
for mode in js component; do
  for run in 1 2 3; do
    node --expose-gc research/component/check.mjs "$scratch/fixed" "$mode"
  done
done

RAW_BINDINGS=1 research/component/build.sh "$scratch/raw"
node --expose-gc research/component/check.mjs "$scratch/raw" component
```

The Node check constructs the repository's synthetic Telora fixture in memory. It adds a non-ASCII revision and a trapping Wasm start function. Inspection succeeds because the input Wasm is only compiled for section extraction. Both hosts check the full overview, found and missing entities and relations, and results for a non-ASCII lookup. The load failures cover malformed JSON, an unsupported section version and an invalid dataset reference. All inspection evidence and diagnostic fields match the #5 host. The Node check saves the input and #5 oracle as `cases.json` for the Wasmtime check. Both runners exercise two concurrent handles, reject a query after explicit disposal and complete 1,000 load/query/drop cycles. The repository's `moon info && moon fmt && moon test` passed all 39 tests.

## ABI and runtime findings

- Bindgen generates declarations replaced by the MoonBit implementation. The build embeds canonical UTF-16 metadata to match the generated MoonBit string shims. Tests include supplementary Unicode code points in input strings and lookup IDs.
- With wit-bindgen 0.64.1, each generated export allocates an indirect result area. The generated post-return functions free any result string and omit the area itself. The scratch build adds an area free to each post-return function. With raw bindings, Node external memory rose from 2,583,577 B to 6,422,965 B after 100,000 repeated queries and stayed there after session disposal. With the patch it stayed around 2.5 MB. V8 external memory includes allocations outside guest linear memory. These readings are process-level observations.
- Wasmtime CLI `run -C cache=n --invoke 'load("{}", "abc", 16777216, 100000, 64)'` prints the failure result. A valid load reaches a panic in the CLI's WAVE formatter (`unsupported value type`) when printing the owned resource. Wasmtime's embedded Python component API can call methods, run post-return hooks, and explicitly drop resources. Under the macOS sandbox, the Python API's default Mach exception-port setup killed the process at store creation. The harness uses Unix signal handling via `macos_use_mach_ports = False`.

## Measurements

The measurements use the small ASCII fixture with two datasets and one relation. Three fresh Node processes per implementation warm with 100 load/query/drop cycles each. Load timing includes 1,000 load-and-dispose calls. Lookup timing alternates four found and missing entity and relation queries 100,000 times on one retained index. Timings include inspection JSON serialization and, for the component, string transfer through the canonical ABI. Host extraction, component import/instantiation and caller-side JSON parsing are outside both timing intervals. All runtime memory figures are process snapshots after forced V8 GC, reported as medians. A guest or V8 allocator can retain pages after disposal.

| Node path | Load and drop (µs/session) | Lookup (µs/query) | RSS baseline / after lookup / after drop (MB) | JS heap after drop (MB) | External after drop (MB) |
| --- | ---: | ---: | ---: | ---: | ---: |
| Reused JS index | 93.9 | 6.98 | 70.7 / 116.5 / 116.5 | 7.77 | 2.25 |
| jco component, patched | 151.9 | 24.30 | 75.0 / 89.1 / 89.1 | 5.73 | 2.49 |

The #5 JS bridge was 936,710 B. The reused-index JS bridge was 942,837 B. The standalone patched component was 266,418 B. jco emitted 112,877 B of JS and 263,685 B of core Wasm, totaling 376,562 B for Node runtime files. Sizes are raw and exclude declarations and dependencies. The Wasmtime Python runs establish native behavior and disposal. Their timings and memory were outside the Node comparison.

## Recommendation

**Defer production adoption.** The component provides a usable owned-resource API on two runtimes and a smaller raw artifact. In Node, the patched version used less process memory after the workload, while loading took about 1.6× as long and lookups took about 3.5× as long as the same MoonBit index compiled to JS. Revisit after bindgen has a verified post-return fix and a concrete non-Node embedding requirement exists. A follow-up should measure representative large models, longer sessions and real deployment artifacts, and review guest resource quotas, canonical allocation and alignment, and host-specific diagnostic handling.
