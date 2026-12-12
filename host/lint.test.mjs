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

test("lint evaluates attribution, KPI identity, tenant lineage, and sample statistics on Telora wasm with zero measures", async () => {
  const metadata = JSON.parse(SYNTHETIC_TELORA_JSON);
  const { instructions } = metadata.entries["ontology.knowledge"].data;
  const alarm = instructions.find(([tag, v]) => tag === "dataset" && v.id === "alarm")[1];
  const device = instructions.find(([tag, v]) => tag === "dataset" && v.id === "device")[1];
  const caps = instructions.find(([tag]) => tag === "capabilities")[1];

  alarm.fields.forEach((f) => { f.key = f.name === "id"; f.time = null; });
  device.grain = ["id"];
  device.fields.forEach((f) => { f.key = f.name === "id"; f.time = null; });

  const tenantDs = {
    id: "tenant",
    kind: "Entity",
    source: "tenant_src",
    subjects: [{ entity: "Tenant", field: "id" }],
    grain: ["id"],
    scope: [],
    clock: null,
    fields: [{ name: "id", column: "id", type: "String", storage_type: "String", nullable: false, unit: null, roles: ["Key"], key: true, time: null }],
  };
  const cpuKpi = {
    id: "cpu_kpi",
    kind: "Metric",
    source: "cpu_kpi_src",
    subjects: [{ entity: "Device", field: "res_id" }],
    grain: ["res_id", "ts"],
    group_identity: { fields: ["res_id"], attributes: [] },
    scope: [],
    clock: "ts",
    samples: [{
      field: "cpu_usage",
      definition: { name: "cpu_summary", primary: "Mean", summaries: ["Min", "Max"] },
      names: [],
      nullable: true,
    }],
    fields: [
      { name: "res_id", column: "res_id", type: "String", nullable: false, key: false, time: null },
      { name: "ts", column: "ts", type: "DateTimeUtc", nullable: false, key: false, time: { encoding: "Rfc3339Text", semantics: "Utc" } },
      { name: "tenant_id", column: "tenant_id", type: "String", nullable: false, key: false, time: null },
      { name: "cpu_usage", column: "cpu_usage", type: "Float", nullable: true, key: false, time: null },
    ],
  };
  instructions.splice(2, 0, ["dataset", tenantDs], ["dataset", cpuKpi]);
  caps.measures = [];
  caps.dimensions.push({ dataset: "cpu_kpi", id: "tenant_id", field: "tenant_id", output_type: "String", filterable: true, groupable: false });
  caps.relations.push(
    { id: "cpu_kpi_of_device", from_dataset: "cpu_kpi", to_dataset: "device", cardinality: { from: "Many0", to: "Optional" }, guard: null, key: { op: "eq", from: "res_id", to: "id" } },
    { id: "device_belongs_to_tenant", from_dataset: "device", to_dataset: "tenant", cardinality: { from: "Many0", to: "Optional" }, guard: null, key: { op: "eq", from: "tenant_id", to: "id" } },
  );

  const govContract = {
    format: "ontolens.contract",
    version: 1,
    roles: [
      { id: "alarm_targets", required_subjects: ["device"], bindings: [{ dataset: "device", primary_relation: "alarm_main_device" }] },
      { id: "kpis", required_subjects: ["cpu_kpi"], bindings: [{ dataset: "cpu_kpi", relations: ["cpu_kpi_of_device"], resource_field: "res_id", tenant_field: "tenant_id", tenant_dimension: "tenant_id", sample_field: "cpu_usage" }] },
    ],
    rules: [
      { id: "alarm_shape", kind: "primary_attribution_shape", role: "alarm_targets", source: "alarm", require_guard: true },
      { id: "alarm_grain", kind: "relation_target_grain", role: "alarm_targets", target_side: "subject" },
      { id: "kpi_grain", kind: "relation_target_grain", role: "kpis", target_side: "counterpart" },
      { id: "kpi_id", kind: "kpi_identity", role: "kpis", forbid_tenant_in_grain: true },
      { id: "kpi_lineage", kind: "tenant_lineage", role: "kpis", tenant_dataset: "tenant", require_host_path: true, require_tenant_filterable: true },
      { id: "cpu_stats", kind: "sample_statistics", role: "kpis", required_primary: "Mean", required_summaries: ["Latest", "Max", "Min"] },
    ],
  };

  await Promise.all([
    writeFile(join(cwd, "gov.wasm"), buildTestWasm([{ name: TELORA_SECTION_NAME, payload: JSON.stringify(metadata) }])),
    writeFile(join(cwd, "gov.contract.json"), JSON.stringify(govContract)),
  ]);

  const res = lint(["gov.wasm", "--contract", "gov.contract.json", "--json"], 1);
  const report = JSON.parse(res.stdout);
  assert.equal(report.blocking, true);
  assert.deepEqual(
    report.findings.map((f) => [f.rule, f.verdict]),
    [
      ["alarm_grain", "fail"],
      ["alarm_shape", "pass"],
      ["cpu_stats", "fail"],
      ["kpi_grain", "pass"],
      ["kpi_id", "pass"],
      ["kpi_lineage", "pass"],
    ],
  );
  const cpuFinding = report.findings.find((f) => f.rule === "cpu_stats");
  assert.deepEqual(cpuFinding.observed.missing_summaries, ["Latest"]);
  for (const ev of cpuFinding.evidence) {
    assert.notEqual(resolveJsonPointer(ev.source === "model" ? metadata : govContract, ev.path), undefined);
  }
});
