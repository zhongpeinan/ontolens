# ontolens

MoonBit module `zhongpeinan/ontolens`.

## Prerequisites

Install the MoonBit toolchain:

```bash
curl -fsSL https://cli.moonbitlang.com/install/unix.sh | bash
```

Then ensure `~/.moon/bin` is on your `PATH`, and verify:

```bash
moon version
```

## Inspect a model

Use Node.js 22.13+ and MoonBit. From a clean checkout, build the JS
bridge and add the repository's launcher to your shell's search path:

```sh
moon build --target js
export PATH="$PWD/bin:$PATH"
ontolens inspect model.wasm
ontolens inspect model.wasm --entity network_device
ontolens inspect model.wasm --relation alarm_main_network_device
ontolens inspect model.wasm --relation alarm_main_network_device --json
```

Replace `model.wasm` with a Wasm file containing one
`telora.build.information` section. The host reads metadata without running
the module. The examples use IC identifiers; selectors match exact IDs.
You can also use `node bin/ontolens` instead of modifying `PATH`.

Counts describe observed records. A partial listing with zero items does
not establish absence. Entity members and each edge direction carry their
own coverage. Evidence paths are JSON Pointers into the original section.
With `--json`, stdout contains one inspection object, including the source
digest. Diagnostics go to stderr. Errors produce no inspection object.

| Exit | Meaning |
| --- | --- |
| 0 | Overview or a found record |
| 1 | File, artifact, validation or runtime error |
| 2 | Invalid arguments, including conflicting selectors |
| 3 | Absent: a complete inventory rules out the ID |
| 4 | Unobserved: the inventory cannot establish absence |

## Development workflow

From the repository root:

```bash
moon check          # type-check
moon test           # run tests
moon fmt            # format sources
moon fmt --check    # verify formatting without writing
moon build --target js
node --test host/inspect_cli.test.mjs host/telora_host.test.mjs
```

Optional local git hooks (runs `moon check` before each commit):

```bash
chmod +x .githooks/pre-commit
git config core.hooksPath .githooks
```

## CI

Push and pull requests to `main` run `.github/workflows/stable_check.yml`:
install MoonBit, then `moon check --deny-warn`, format verification, and
`moon test` (debug and release) across Ubuntu, macOS, and Windows.

## Layout

- `moon.mod` — module metadata
- `ontolens.mbt` — library package
- `ontolens_test.mbt` / `ontolens_wbtest.mbt` — blackbox / whitebox tests
- `bin/ontolens` and `host/` — inspection CLI, Wasm extraction and MoonBit bridge
