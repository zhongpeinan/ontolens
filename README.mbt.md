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

## Development workflow

From the repository root:

```bash
moon check          # type-check
moon test           # run tests
moon fmt            # format sources
moon fmt --check    # verify formatting without writing
moon run cmd/main   # run the CLI entrypoint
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
- `cmd/main` — executable package (`moon run cmd/main`)
