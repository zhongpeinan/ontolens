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
const model = "synthetic model.wasm";
const metadata = JSON.parse(SYNTHETIC_TELORA_JSON);
let cwd;

before(async () => {
  cwd = await mkdtemp(join(tmpdir(), "ontolens-inspect-"));
  await Promise.all([
    writeFile(join(cwd, model), buildTestWasm([
      { name: TELORA_SECTION_NAME, payload: SYNTHETIC_TELORA_JSON },
    ])),
    writeFile(join(cwd, "corrupt.wasm"), Uint8Array.of(0x00, 0x01, 0x02)),
  ]);
});

after(async () => {
  if (cwd) await rm(cwd, { recursive: true, force: true });
});

function inspect(args, status = 0) {
  const result = spawnSync(cli, ["inspect", ...args], {
    cwd,
    encoding: "utf8",
    timeout: 10_000,
  });
  assert.ifError(result.error);
  assert.equal(result.signal, null);
  assert.equal(result.status, status, result.stderr);
  return result;
}

test("reports observed inventory and partial coverage in terminal and JSON", () => {
  const terminal = inspect([model]);
  assert.equal(terminal.stderr, "");
  assert.match(terminal.stdout, /Datasets: 2 observed.*partial/i);
  assert.match(terminal.stdout, /Relations: 1 observed.*partial/i);
  assert.match(terminal.stdout, /Links: 0 observed.*partial/i);

  const json = inspect([model, "--json"]);
  assert.equal(json.stderr, "");
  const report = JSON.parse(json.stdout);
  assert.equal(report.kind, "overview");
  assert.match(report.source.sha256, /^[a-f0-9]{64}$/);
  assert.deepEqual(report.datasets.items, [["dataset", "alarm"], ["dataset", "device"]]);
  assert.deepEqual(report.relations.items, [["relation", "alarm_main_device"]]);
  assert.deepEqual(report.links.items, []);
  for (const listing of [report.datasets, report.relations, report.links]) {
    assert.equal(listing.count, listing.items.length);
    assert.equal(listing.coverage, "partial");
  }
});

test("reports entity members and relation directions with their own coverage", () => {
  const terminal = inspect([model, "--entity", "device"]);
  assert.equal(terminal.stderr, "");
  assert.match(terminal.stdout, /Entity device.*found/i);
  assert.match(terminal.stdout, /Fields: 3 observed.*partial/i);
  assert.match(terminal.stdout, /Incoming: 1 observed.*partial/i);
  assert.match(terminal.stdout, /Outgoing: 0 observed.*partial/i);

  const json = inspect([model, "--entity", "device", "--json"]);
  assert.equal(json.stderr, "");
  const report = JSON.parse(json.stdout);
  assert.equal(report.status, "found");
  assert.deepEqual(report.record.id, ["dataset", "device"]);
  assert.deepEqual(report.fields.items, [
    ["field", "device", "id"],
    ["field", "device", "serial_identity"],
    ["field", "device", "tenant_id"],
  ]);
  assert.equal(report.fields.coverage, "partial");
  assert.match(report.fields.at[0], /\/fields$/);
  assert.deepEqual(report.incoming.items, [["relation", "alarm_main_device"]]);
  assert.equal(report.incoming.coverage, "partial");
  assert.deepEqual(report.outgoing.items, []);
  assert.equal(report.outgoing.coverage, "partial");
});

test("reports sample declarations with zero published measures", async () => {
  const fixture = structuredClone(metadata);
  const instructions = fixture.entries["ontology.knowledge"].data.instructions;
  const device = instructions.find(([tag, value]) => tag === "dataset" && value.id === "device")[1];
  device.group_identity = { fields: ["tenant_id", "id"], attributes: [] };
  device.samples = [{
    field: "cpu_usage",
    definition: { name: "cpu_utilization", primary: "Mean", summaries: ["Latest", "Min", "Max"] },
    names: [],
    nullable: true,
  }];
  device.fields[0].key = true;
  device.fields[0].time = null;
  device.fields[1].key = false;
  device.fields.push(
    { name: "cpu_usage", type: "Float", nullable: true },
    { name: "ts", type: "DateTimeUtc", nullable: false, time: { encoding: "Rfc3339Text", semantics: "Utc" } },
  );
  instructions.find(([tag]) => tag === "capabilities")[1].measures = [];
  const sampleModel = "samples.wasm";
  await writeFile(join(cwd, sampleModel), buildTestWasm([
    { name: TELORA_SECTION_NAME, payload: JSON.stringify(fixture) },
  ]));

  const args = [sampleModel, "--entity", "device"];
  const terminal = inspect(args).stdout;
  assert.match(terminal, /Group identity: .*tenant_id/);
  assert.match(terminal, /Samples:\n.*"summaries":\["Latest","Min","Max"\]/);
  assert.match(terminal, /Key: false/);
  assert.match(terminal, /Time: .*Rfc3339Text/);
  assert.match(terminal, /Measures: 0 observed/);

  const { record, measures } = JSON.parse(inspect([...args, "--json"]).stdout);
  assert.equal(measures.count, 0);
  const fields = Object.fromEntries(record.fields.items.map((field) => [field.id.at(-1), field]));
  for (const [fact, value] of [
    [record.group_identity, device.group_identity],
    [record.samples, device.samples],
    [fields.id.key, true],
    [fields.id.time, null],
    [fields.serial_identity.key, false],
    [fields.ts.time, device.fields.at(-1).time],
  ]) {
    assert.equal(fact.state, "known");
    assert.deepEqual(fact.value?.raw ?? fact.value, value);
    assert.deepEqual(resolveJsonPointer(fixture, fact.at[0]), value);
  }
  assert.equal(fields.serial_identity.time.reason, "omitted");
  assert.equal(fields.tenant_id.key.reason, "omitted");
});

test("reports relation cardinalities, guard, ordered Prefer branches and provenance", () => {
  const args = [model, "--relation", "alarm_main_device"];
  const terminal = inspect(args);
  assert.equal(terminal.stderr, "");
  assert.match(terminal.stdout, /Relation alarm_main_device.*found/i);
  assert.match(terminal.stdout, /From cardinality:\s+zero_or_more/i);
  assert.match(terminal.stdout, /To cardinality:\s+zero_or_one/i);
  assert.match(terminal.stdout, /Guard:\s+[^\n]*NetworkElement/i);
  assert.match(terminal.stdout, /prefer/i);
  assert.match(terminal.stdout, /tenant_id/);

  const json = inspect([...args, "--json"]);
  const repeated = inspect([...args, "--json"]);
  assert.equal(json.stderr, "");
  assert.equal(repeated.stderr, "");
  assert.equal(repeated.stdout, json.stdout);
  const report = JSON.parse(json.stdout);
  assert.equal(report.status, "found");
  const relation = report.record;
  assert.deepEqual(relation.from.value, ["dataset", "alarm"]);
  assert.deepEqual(relation.to.value, ["dataset", "device"]);
  assert.equal(relation.from_cardinality.value, "zero_or_more");
  assert.equal(relation.to_cardinality.value, "zero_or_one");
  assert.deepEqual(relation.guard.value, {
    op: "comparison",
    operand: ["field", "alarm", "mecategory"],
    operator: "Eq",
    input: { kind: "string", value: "NetworkElement" },
  });
  assert.deepEqual(relation.key.value, {
    op: "prefer",
    inputs: ["id", "serial_identity"].map((target) => ({
      op: "and",
      inputs: [
        { op: "eq", from: ["field", "alarm", "res_id"], to: ["field", "device", target] },
        { op: "eq", from: ["field", "alarm", "tenant_id"], to: ["field", "device", "tenant_id"] },
      ],
    })),
  });
  const keyPointer = relation.key.at[0];
  assert.equal(resolveJsonPointer(metadata, keyPointer).op, "prefer");
  assert.ok(terminal.stdout.includes(keyPointer), terminal.stdout);
  assert.equal(resolveJsonPointer(metadata, relation.guard.at[0]).input.Text, "NetworkElement");
});

test("reports missing IDs as unobserved when inventory is partial", () => {
  for (const [selector, kind] of [["--entity", "entity"], ["--relation", "relation"]]) {
    const args = [model, selector, "not_in_fixture"];
    const terminal = inspect(args, 4);
    assert.equal(terminal.stderr, "");
    assert.match(terminal.stdout, /not_in_fixture.*unobserved/i);

    const json = inspect([...args, "--json"], 4);
    assert.equal(json.stderr, "");
    const result = JSON.parse(json.stdout);
    assert.equal(result.kind, kind);
    assert.equal(result.status, "unobserved");
    assert.equal(result.coverage, "partial");
    assert.ok(result.reason);
  }
});

test("sends usage and stage-specific errors to stderr", () => {
  const conflicts = inspect([model, "--entity", "device", "--relation", "alarm_main_device", "--json"], 2);
  assert.equal(conflicts.stdout, "");
  assert.match(conflicts.stderr, /Usage: ontolens inspect/);

  const unknown = inspect([model, "--unknown"], 2);
  assert.equal(unknown.stdout, "");
  assert.match(unknown.stderr, /--unknown/);

  const missing = inspect(["missing.wasm", "--json"], 1);
  assert.equal(missing.stdout, "");
  assert.match(missing.stderr, /read error.*ENOENT/i);

  const corrupt = inspect(["corrupt.wasm", "--json"], 1);
  assert.equal(corrupt.stdout, "");
  assert.match(corrupt.stderr, /extract error.*invalid_wasm/i);
});
