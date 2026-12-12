import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import crypto from "node:crypto";
import fs from "node:fs/promises";
import test from "node:test";
import { fileURLToPath } from "node:url";
import {
  TELORA_SECTION_NAME,
  adaptTeloraWasm,
} from "./telora_host.mjs";

import {
  buildTestWasm,
  resolveJsonPointer,
  SYNTHETIC_TELORA_JSON,
} from "./telora_fixture.mjs";

test("extracts and adapts valid synthetic Wasm without instantiating module", async () => {
  const wasmBytes = buildTestWasm([
    { name: TELORA_SECTION_NAME, payload: SYNTHETIC_TELORA_JSON },
  ]);
  const expectedSha = crypto.createHash("sha256").update(wasmBytes).digest("hex");

  const res = await adaptTeloraWasm(wasmBytes);
  assert.equal(res.ok, true);
  assert.equal(res.sha256, expectedSha);
  assert.equal(res.snapshot.source.sha256, expectedSha);
  assert.equal(res.snapshot.datasets.coverage, "partial");
  assert.equal(res.snapshot.relations.coverage, "partial");
  assert.equal(res.snapshot.relations.items.length, 1);

  const alarmDs = res.snapshot.datasets.items.find((d) => d.id[1] === "alarm");
  assert.deepEqual(alarmDs.subjects.value, [
    { entity: "Alarm", field: ["field", "alarm", "id"] },
  ]);

  const rel = res.snapshot.relations.items[0];
  assert.equal(rel.key.value.op, "prefer");
  assert.equal(rel.guard.value.op, "comparison");
  assert.equal(rel.from_role.value, "device");

  const rawInfo = JSON.parse(SYNTHETIC_TELORA_JSON);
  for (const ptr of rel.from_role.at) {
    assert.equal(resolveJsonPointer(rawInfo, ptr), "device");
  }
});

test("rejects numeric rounding before parsing the public snapshot", async () => {
  const guardPath = "/entries/ontology.knowledge/data/instructions/2/1/relations/0/guard/input";
  const adaptInput = (raw) => adaptTeloraWasm(buildTestWasm([{
    name: TELORA_SECTION_NAME,
    payload: SYNTHETIC_TELORA_JSON.replace('{"Text":"NetworkElement"}', raw),
  }]));
  const lossy = [
    "9007199254740993", "9007199254740993.0", "9007199254740993e0",
    "-9007199254740993", "-9007199254740993.0", "-9007199254740993e0",
    "1.0000000000000001", "-1.0000000000000001",
  ];
  for (const raw of lossy) {
    for (const [input, path] of [
      ['{"Number":' + raw + '}', guardPath + "/Number"],
      ['{"Opaque":{"a/b":[' + raw + ']}}', guardPath + "/Opaque/a~1b/0"],
    ]) {
      const result = await adaptInput(input);
      assert.equal(result.ok, false, input);
      assert.equal(result.diagnostics[0].stage, "adapt");
      assert.equal(result.diagnostics[0].code, "lossy_number");
      assert.equal(result.diagnostics[0].path, path);
    }
  }
  for (const [raw, value] of [
    ["9007199254740991", 9007199254740991],
    ["-9007199254740991", -9007199254740991],
    ["0.5", 0.5],
    ["1e0", 1],
  ]) {
    const result = await adaptInput('{"Number":' + raw + '}');
    assert.equal(result.ok, true, raw);
    assert.deepEqual(result.snapshot.relations.items[0].guard.value.input, {
      kind: "number", value,
    });
    const opaque = await adaptInput('{"Opaque":[' + raw + ']}');
    assert.equal(opaque.ok, true, raw);
    assert.deepEqual(opaque.snapshot.relations.items[0].guard.value.input.raw, {
      Opaque: [value],
    });
  }
  for (const value of ["9007199254740993", "9223372036854775807", "-9223372036854775808"]) {
    const result = await adaptInput(JSON.stringify({ Int: value }));
    assert.equal(result.ok, true, value);
    assert.deepEqual(result.snapshot.relations.items[0].guard.value.input, {
      kind: "int", value,
    });
  }
});

test("rejects corrupt wasm, missing section, duplicate section, oversized section, and invalid UTF-8", async () => {
  const corrupt = await adaptTeloraWasm(Uint8Array.from([0x00, 0x01, 0x02]));
  assert.equal(corrupt.ok, false);
  assert.equal(corrupt.diagnostics[0].stage, "extract");
  assert.equal(corrupt.diagnostics[0].code, "invalid_wasm");

  const missing = await adaptTeloraWasm(buildTestWasm([]));
  assert.equal(missing.ok, false);
  assert.equal(missing.diagnostics[0].stage, "extract");
  assert.equal(missing.diagnostics[0].code, "missing_custom_section");

  const duplicate = await adaptTeloraWasm(
    buildTestWasm([
      { name: TELORA_SECTION_NAME, payload: "{}" },
      { name: TELORA_SECTION_NAME, payload: "{}" },
    ]),
  );
  assert.equal(duplicate.ok, false);
  assert.equal(duplicate.diagnostics[0].stage, "extract");
  assert.equal(duplicate.diagnostics[0].code, "ambiguous_custom_section");

  const oversized = await adaptTeloraWasm(
    buildTestWasm([{ name: TELORA_SECTION_NAME, payload: SYNTHETIC_TELORA_JSON }]),
    { limits: { maxSectionBytes: 32 } },
  );
  assert.equal(oversized.ok, false);
  assert.equal(oversized.diagnostics[0].stage, "extract");
  assert.equal(oversized.diagnostics[0].code, "resource_limit_exceeded");

  const badUtf8 = await adaptTeloraWasm(
    buildTestWasm([
      { name: TELORA_SECTION_NAME, payload: Uint8Array.from([0xff, 0xfe]) },
    ]),
  );
  assert.equal(badUtf8.ok, false);
  assert.equal(badUtf8.diagnostics[0].stage, "utf8");
  assert.equal(badUtf8.diagnostics[0].code, "invalid_utf8");
});

const IC_WASM_PATH = process.env.ONTOLENS_IC_WASM;
const PINNED_IC_SHA =
  "1ff8caadd2738062e0307e336cb16e7872f807c6e8b279d68adaf18eb29c2528";

const cli = fileURLToPath(new URL("../bin/ontolens", import.meta.url));

function inspectIC(...selectors) {
  return JSON.parse(execFileSync(process.execPath, [
    cli, "inspect", "--json", ...selectors, "--", IC_WASM_PATH,
  ], { encoding: "utf8" }));
}

function assertIds(inspection, expected, label) {
  assert.equal(inspection.count, inspection.items.length, label);
  const reported = new Set(inspection.items.map((id) => JSON.stringify(id)));
  assert.equal(reported.size, inspection.count, label);
  assert.deepEqual(reported, new Set(expected.map((id) => JSON.stringify(id))), label);
}

function locateRelation(instructions, tag, id) {
  const instructionIndex = instructions.findIndex(([instructionTag, record]) =>
    instructionTag === tag && record.relations.some((relation) => relation.id === id),
  );
  assert.notEqual(instructionIndex, -1, id);
  const relations = instructions[instructionIndex][1].relations;
  const relationIndex = relations.findIndex((relation) => relation.id === id);
  return {
    record: relations[relationIndex],
    pointer: `/entries/ontology.knowledge/data/instructions/${instructionIndex}/1/relations/${relationIndex}`,
  };
}

function assertEvidence(rawInfo, fact, path, value) {
  assert.equal(fact.state, "known", path);
  assert.deepEqual(fact.at, [path]);
  assert.deepEqual(resolveJsonPointer(rawInfo, path), value);
}

function assertKey(actual, raw, fromDataset, toDataset) {
  assert.equal(actual.op, raw.op);
  if (raw.op === "eq") {
    assert.deepEqual(actual.from, ["field", fromDataset, raw.from]);
    assert.deepEqual(actual.to, ["field", toDataset, raw.to]);
    return;
  }
  assert.equal(actual.inputs.length, raw.inputs.length);
  for (const [index, input] of raw.inputs.entries()) {
    assertKey(actual.inputs[index], input, fromDataset, toDataset);
  }
}

test(
  "reconciles IC inspection JSON against the artifact supplied via ONTOLENS_IC_WASM",
  { skip: IC_WASM_PATH ? false : "set ONTOLENS_IC_WASM to an explicit artifact path" },
  async () => {
    const wasmBytes = await fs.readFile(IC_WASM_PATH);
    const sha256 = crypto.createHash("sha256").update(wasmBytes).digest("hex");
    const sections = WebAssembly.Module.customSections(
      new WebAssembly.Module(wasmBytes), "telora.build.information",
    );
    assert.equal(sections.length, 1);
    const rawInfo = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(sections[0]));
    const instructions = rawInfo.entries["ontology.knowledge"].data.instructions;
    const datasets = instructions
      .filter(([tag]) => tag === "dataset").map(([, value]) => value);
    const capabilities = instructions
      .filter(([tag]) => tag === "capabilities").map(([, value]) => value);
    const rawRelations = capabilities.flatMap((cap) => cap.relations);

    const overview = inspectIC();
    assert.equal(overview.source.sha256, sha256);
    assertIds(overview.datasets, datasets.map(({ id }) => ["dataset", id]), "datasets");
    assertIds(overview.relations, rawRelations.map(({ id }) => ["relation", id]), "relations");
    assertIds(overview.links, capabilities.flatMap((cap) =>
      cap.links.map(({ id }) => ["link", id])), "links");
    for (const listing of [overview.datasets, overview.relations, overview.links]) {
      assert.equal(listing.coverage, "partial");
    }

    const deviceId = "network_device";
    const rawDevice = datasets.find(({ id }) => id === deviceId);
    assert.ok(rawDevice);
    const device = inspectIC("--entity", deviceId);
    assert.equal(device.status, "found");
    assert.equal(device.source.sha256, sha256);
    assert.deepEqual(device.record.subjects.value, rawDevice.subjects.map(({ entity, field }) => ({
      entity, field: ["field", deviceId, field],
    })));
    for (const [collection, kind] of [["dimensions", "dimension"], ["measures", "measure"]]) {
      const members = capabilities.flatMap((cap) => cap[collection]);
      assertIds(device[collection], members.filter(({ dataset }) => dataset === deviceId)
        .map(({ id }) => [kind, deviceId, id]), collection);
    }
    for (const [direction, endpoint] of [["incoming", "to_dataset"], ["outgoing", "from_dataset"]]) {
      assertIds(device[direction], rawRelations.filter((raw) => raw[endpoint] === deviceId)
        .map(({ id }) => ["relation", id]), direction);
    }

    const alarmId = "alarm_main_network_device";
    const alarm = inspectIC("--relation", alarmId);
    assert.equal(alarm.status, "found");
    assert.equal(alarm.source.sha256, sha256);
    const { record: rawAlarm, pointer: alarmPath } = locateRelation(instructions, "capabilities", alarmId);
    const { record: declaration, pointer: declarationPath } =
      locateRelation(instructions, "relations", alarmId);
    const { record: relation } = alarm;

    assert.deepEqual(relation.from.value, ["dataset", rawAlarm.from_dataset]);
    assert.deepEqual(relation.to.value, ["dataset", rawAlarm.to_dataset]);
    assertEvidence(rawInfo, relation.from_role, declarationPath + "/from/role", declaration.from.role);
    assertEvidence(rawInfo, relation.to_role, declarationPath + "/to/role", declaration.to.role);
    assert.equal(relation.from_role.value, declaration.from.role);
    assert.equal(relation.to_role.value, declaration.to.role);
    assertEvidence(rawInfo, relation.guard, alarmPath + "/guard", rawAlarm.guard);
    assert.deepEqual(relation.guard.value, {
      op: "comparison",
      operand: ["field", rawAlarm.from_dataset, rawAlarm.guard.field],
      operator: rawAlarm.guard.op,
      input: { kind: "string", value: rawAlarm.guard.input.Text },
    });

    assertEvidence(rawInfo, relation.key, alarmPath + "/key", rawAlarm.key);
    assertKey(relation.key.value, rawAlarm.key, rawAlarm.from_dataset, rawAlarm.to_dataset);
    assert.equal(rawAlarm.key.op, "prefer");
    assert.equal(rawAlarm.key.inputs.length, 2);
    for (const branch of rawAlarm.key.inputs) {
      assert.equal(branch.op, "and");
      assert.ok(branch.inputs.some(({ op, from, to }) =>
        op === "eq" && from === "tenant_id" && to === "tenant_id",
      ));
    }
    if (sha256 === PINNED_IC_SHA) {
      assert.deepEqual(relation.key.at, [
        "/entries/ontology.knowledge/data/instructions/88/1/relations/31/key",
      ]);
      assert.deepEqual(relation.from_role.at, [
        "/entries/ontology.knowledge/data/instructions/89/1/relations/31/from/role",
      ]);
    }

    const mergedId = "physical_link_attached_device";
    const merged = inspectIC("--relation", mergedId);
    assert.equal(merged.status, "found");
    const { record: rawMerged, pointer: mergedPath } =
      locateRelation(instructions, "capabilities", mergedId);
    assert.equal(rawMerged.key.op, "or");
    assert.equal(rawMerged.key.inputs.length, 2);
    assertEvidence(rawInfo, merged.record.key, mergedPath + "/key", rawMerged.key);
    assertKey(merged.record.key.value, rawMerged.key, rawMerged.from_dataset, rawMerged.to_dataset);

    const compound = inspectIC("--relation", "ap_ssid_kpi_of_device");
    assert.equal(compound.status, "found");
    assert.equal(compound.record.guard.value.op, "any");
    assert.deepEqual(compound.record.guard.value.inputs[0].operand, [
      "field", "network_device", "classification",
    ]);
  },
);
