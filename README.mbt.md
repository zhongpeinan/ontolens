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
Entity inspection shows the published group identity, sample definitions,
field key flags, and time encodings. The sample definitions are available
even when the measures listing is empty. In JSON, `samples`, `group_identity`,
and field `time` carry the producer's data in profile-tagged `raw` values.
With `--json`, stdout contains one inspection object, including the source
digest. Diagnostics go to stderr. Errors produce no inspection object.

| Exit | Meaning |
| --- | --- |
| 0 | Overview or a found record |
| 1 | File, artifact, validation or runtime error |
| 2 | Invalid arguments, including conflicting selectors |
| 3 | Absent: a complete inventory rules out the ID |
| 4 | Unobserved: the inventory cannot establish absence |

## Verify structure

Build the JS bridge as above. The [example contract](examples/ic.contract.json)
declares the participants, local dimension bindings and required operators.
See [RFC 003](docs/rfc/003-semantic-contracts.md) for the evidence rules.

```sh
bin/ontolens lint model.wasm --contract examples/ic.contract.json
bin/ontolens lint model.wasm --contract examples/ic.contract.json --json
node --test host/lint.test.mjs host/az.test.mjs
node --test conformance/verify.test.mjs
```

The tests build small fixtures from text. CI runs them without private files.
Lint exits 0 when no required check blocks, 1 for a required failure or
unknown, and 2 for execution errors such as an invalid contract. JSON reports
include source, blocking status and ordered findings. Diagnostics use stderr.

The IC example uses `"scope": "published"` to check direct A/Z endpoints
in the supplied Telora artifact for ports, network devices, PON devices,
FC switches, storage devices and servers. The default `"model"` scope
keeps parity unknown when the producer cannot guarantee full enumeration.
The published scope makes no claim about unpublished relations or runtime
traversal. To run the same checks and mutations on an IC artifact, set
`ONTOLENS_IC_WASM` and run `node --test host/az.test.mjs`.

For the opt-in [#193](https://github.com/hh9527/lab-ontology/issues/193)
comparison, supply an independently exported pre-waiver report. Use
`sha256` and `contractSha256` for the lowercase digests of the original
artifact and contract bytes, `preWaiver: true`, and a nonempty `findings`
array of overlapping checks with `rule`, typed `subject` and `verdict`.

```sh
node conformance/reconcile.mjs "$ONTOLENS_IC_WASM" examples/ic-193.contract.json conformance/ic-193.reference.json
```

Exit 1 indicates a discrepancy. Missing or incompatible references block
comparison with exit 2. On the reference IC digest recorded below, the
example contract passed all six published coverage and parity pairs,
the KPI clock and network device vendor passed, and the FC switch vendor
failed because groupability was explicitly false.

The separate #193 comparison uses all six comparison operators. The reference
was collected using lab-ontology `8249a20` with `checkModelConsistency` on
`normalizeModelFromWasm(bytes)` without an exceptions ledger. To identify
eligible subjects including passes, a separate copy with groupability false
and empty operator lists exposed the auditor's scope. Only the original
unmodified input supplied verdicts. Match manufacturer dimensions and raw
time dimensions sourced from the declared clock. Six secondary event times
on `current_alarm` fall outside that scope. The auditor requires exact
operator equality while OntoLens checks inclusion. No additional operators
affected this comparison. All 8 vendor and 15 clock findings agreed,
including 5 vendor and 6 clock failures. The reference carries the digest
of the mapped OntoLens contract and the shared artifact digest.

## Verify device substitution

The [device contract](examples/ic-device-symmetry.contract.json) checks five
families and a separate port control. See the [IC inventory and execution
report](docs/reports/v0.4-device-symmetry-inventory.md) for digest-specific
results, reproduction commands and opt-in DARI execution on synthetic rows.

```sh
moon build --target js
node conformance/device_inventory.mjs model.wasm
bin/ontolens lint model.wasm --contract examples/ic-device-symmetry.contract.json
node --test host/device_symmetry.test.mjs conformance/device_symmetry.test.mjs
```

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
Ubuntu also runs the host, CLI and JS/Wasm conformance checks below.

## Observe release checks

From the repository root, with `ONTOLENS_IC_WASM` unset:

```sh
moon test --target js,wasm
moon build --target js
node --test host/*.test.mjs
node --test conformance/observe.test.mjs
```

The conformance suite compares parsed JS and Wasm observations with
independent expectations for the [RFC 002 test matrix](docs/rfc/002-model-ir.md#7-test-plan-and-stabilization-criteria).
No private artifact or sibling checkout is needed.

For a separate IC reconciliation, explicitly supply a local artifact after
building the bridge. The tests do not download or run the guest module.

```sh
export ONTOLENS_IC_WASM=/absolute/path/to/ic-model.wasm
moon test --target js
node --test host/*.test.mjs
bin/ontolens inspect "$ONTOLENS_IC_WASM" --relation alarm_main_network_device --json
```

The reference run used SHA-256
`1ff8caadd2738062e0307e336cb16e7872f807c6e8b279d68adaf18eb29c2528`.
No discrepancies were found for observed IDs, entity adjacency, alarm
guard, ordered Prefer branches, both tenant predicates, merged link key
or the checked evidence pointers. These checks do not imply complete
publication of the model. For another digest, the test locates records
by ID instead of assuming the reference instruction offsets.

The matrix checks stale correspondence against IDs returned by the index
and compares endpoint keys in the test harness. These are release checks,
not a public cross-version alignment or lint API.

## Layout

- `moon.mod` — module metadata
- `ontolens.mbt` — library package
- `ontolens_test.mbt` / `ontolens_wbtest.mbt` — blackbox / whitebox tests
- `bin/ontolens` and `host/` — inspection CLI, Wasm extraction and MoonBit bridge
