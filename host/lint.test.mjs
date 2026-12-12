import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test, { after, before } from "node:test";
import { fileURLToPath } from "node:url";
import { buildTestWasm, resolveJsonPointer, SYNTHETIC_TELORA_JSON } from "./telora_fixture.mjs";
import { TELORA_SECTION_NAME } from "./telora_host.mjs";

const cli = fileURLToPath(new URL("../bin/ontolens", import.meta.url));
const contractFile = "vendor contract.json";
const contract = {
  format: "ontolens.contract",
  version: 1,
  roles: [{
    id: "devices",
    required_subjects: ["device"],
    bindings: [{ dataset: "device", vendor_dimension: "maker" }],
  }],
  rules: [{ id: "vendor", role: "devices", kind: "vendor_groupable" }],
};
const cases = [
  { verdict: "pass", groupable: true, status: 0, coverage: "complete" },
  { verdict: "fail", groupable: false, status: 1, coverage: "complete" },
  { verdict: "unknown", groupable: undefined, status: 1, coverage: "partial" },
];
let cwd;

function modelFixture(groupable) {
  const metadata = JSON.parse(SYNTHETIC_TELORA_JSON);
  const { instructions } = metadata.entries["ontology.knowledge"].data;
  const [, capabilities] = instructions.find(([kind]) => kind === "capabilities");
  capabilities.dimensions.push({ dataset: "device", id: "maker", output_type: "String", groupable });
  return JSON.stringify(metadata);
}

before(async () => {
  cwd = await mkdtemp(join(tmpdir(), "ontolens-lint-"));
  await Promise.all([
    writeFile(join(cwd, contractFile), JSON.stringify(contract)),
    writeFile(join(cwd, "bad contract.json"), "{"),
    writeFile(join(cwd, "bad model.wasm"), Uint8Array.of(0x00, 0x01, 0x02)),
    ...cases.map(({ verdict, groupable }) => writeFile(join(cwd, verdict + ".wasm"), buildTestWasm([
      { name: TELORA_SECTION_NAME, payload: modelFixture(groupable) },
    ]))),
  ]);
});

after(async () => {
  if (cwd) await rm(cwd, { recursive: true, force: true });
});

function lint(args, status) {
  const result = spawnSync(cli, ["lint", ...args], { cwd, encoding: "utf8", timeout: 10_000 });
  assert.ifError(result.error);
  assert.equal(result.signal, null);
  assert.equal(result.status, status, result.stderr);
  return result;
}

test("empty rules and lossy versions are contract errors", async () => {
  for (const [text, path] of [
    [JSON.stringify({ ...contract, rules: [] }), "/rules"],
    [JSON.stringify(contract).replace('"version":1', '"version":1.0000000000000001'), "/version"],
  ]) {
    await writeFile(join(cwd, "invalid.json"), text);
    const result = lint(["pass.wasm", "--contract", "invalid.json", "--json"], 2);
    assert.equal(result.stdout, "");
    assert.ok(result.stderr.includes(path), result.stderr);
  }
});

for (const { verdict, groupable, status, coverage } of cases) {
  test(`reports a required ${verdict} with exit status ${status}`, () => {
    const args = [verdict + ".wasm", "--contract", contractFile];
    const json = lint([...args, "--json"], status);
    assert.equal(json.stderr, "");
    assert.equal(lint([...args, "--json"], status).stdout, json.stdout);
    const report = JSON.parse(json.stdout);
    assert.match(report.source.sha256, /^[a-f0-9]{64}$/);
    assert.equal(report.blocking, status === 1);
    assert.equal(report.findings.length, 1);
    if (verdict === "unknown") {
      assert.equal(report.findings.filter(finding => finding.verdict === "fail").length, 0);
    }
    const [finding] = report.findings;
    const { evidence, ...outcome } = finding;
    assert.deepEqual(outcome, {
      rule: "vendor",
      subject: ["dataset", "device"],
      verdict,
      required: true,
      expected: { dimension: "maker", groupable: true },
      observed: { status: "present", groupable: groupable ?? null },
      coverage,
    });
    assert.ok(evidence.some(item => item.source === "contract"));
    assert.ok(evidence.some(item => item.source === "model"));
    const metadata = JSON.parse(modelFixture(groupable));
    for (const { source, path } of evidence) {
      assert.notEqual(resolveJsonPointer(source === "model" ? metadata : contract, path), undefined);
    }

    const terminal = lint(args, status);
    assert.equal(terminal.stderr, "");
    assert.deepEqual(terminal.stdout.trimEnd().split("\n"), [
      `Artifact SHA-256: ${report.source.sha256}`,
      `${finding.verdict} ${finding.rule} ${JSON.stringify(finding.subject)} (required)`,
      `  Expected: ${JSON.stringify(finding.expected)}`,
      `  Observed: ${JSON.stringify(finding.observed)}`,
      `  Coverage: ${finding.coverage}`,
      `  Evidence: ${JSON.stringify(evidence)}`,
      report.blocking ? "Blocking" : "Non-blocking",
    ]);
  });
}

test("keeps invalid inputs and usage out of findings in both output modes", () => {
  for (const mode of [[], ["--json"]]) {
    for (const [args, error] of [
      [["pass.wasm", "--contract", "bad contract.json"], /contract error \[[^\]]+\]/],
      [["bad model.wasm", "--contract", contractFile], /extract error \[invalid_wasm\]/],
      [["pass.wasm"], /usage: --contract is required/],
    ]) {
      const result = lint([...args, ...mode], 2);
      assert.equal(result.stdout, "");
      assert.match(result.stderr, error);
    }
  }
});
