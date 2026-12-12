import assert from "node:assert/strict";
import crypto from "node:crypto";
import fs from "node:fs/promises";
import test from "node:test";
import {
  TELORA_SECTION_NAME,
  adaptTeloraWasm,
  adaptTeloraWasmFile,
  extractTeloraSection,
} from "./telora_host.mjs";

function encodeU32Leb128(value) {
  const bytes = [];
  let v = value >>> 0;
  do {
    let byte = v & 0x7f;
    v >>>= 7;
    if (v !== 0) byte |= 0x80;
    bytes.push(byte);
  } while (v !== 0);
  return Uint8Array.from(bytes);
}

function buildTestWasm(customSections = []) {
  const chunks = [Uint8Array.from([0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00])];
  for (const { name, payload } of customSections) {
    const nameBytes = new TextEncoder().encode(name);
    const nameLen = encodeU32Leb128(nameBytes.length);
    const payloadBytes =
      payload instanceof Uint8Array
        ? payload
        : new TextEncoder().encode(payload);
    const secBodyLen = nameLen.length + nameBytes.length + payloadBytes.length;
    chunks.push(Uint8Array.from([0x00])); // custom section id
    chunks.push(encodeU32Leb128(secBodyLen));
    chunks.push(nameLen);
    chunks.push(nameBytes);
    chunks.push(payloadBytes);
  }
  const total = chunks.reduce((sum, c) => sum + c.length, 0);
  const out = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    out.set(chunk, offset);
    offset += chunk.length;
  }
  return out;
}

function resolveJsonPointer(doc, pointer) {
  if (pointer === "") return doc;
  const parts = pointer
    .slice(1)
    .split("/")
    .map((seg) => seg.replace(/~1/g, "/").replace(/~0/g, "~"));
  let cur = doc;
  for (const part of parts) {
    assert.ok(cur !== null && cur !== undefined, `unresolvable pointer ${pointer} at ${part}`);
    cur = Array.isArray(cur) ? cur[Number(part)] : cur[part];
  }
  return cur;
}

const SYNTHETIC_TELORA_JSON = JSON.stringify({
  version: 1,
  entries: {
    "ontology.knowledge": {
      knowledge_contract: "ontology-knowledge-javascript-v1",
      data: {
        revision: "synthetic-v1",
        instructions: [
          [
            "dataset",
            {
              id: "alarm",
              kind: "Event",
              source: "alarm_src",
              subjects: [{ entity: "Alarm", field: "id" }],
              grain: ["tenant_id", "id"],
              scope: [],
              clock: "ts",
              fields: [
                { name: "id", column: "id", type: "String", storage_type: "String", nullable: false, unit: null, roles: [] },
                { name: "res_id", column: "res_id", type: "String", storage_type: "String", nullable: true, unit: null, roles: [] },
                { name: "tenant_id", column: "tenant_id", type: "String", storage_type: "String", nullable: false, unit: null, roles: [] },
                { name: "mecategory", column: "mecategory", type: "String", storage_type: "String", nullable: true, unit: null, roles: [] },
              ],
            },
          ],
          [
            "dataset",
            {
              id: "device",
              kind: "Entity",
              source: "device_src",
              subjects: [{ entity: "Device", field: "id" }],
              grain: ["tenant_id", "id"],
              scope: [],
              clock: null,
              fields: [
                { name: "id", column: "id", type: "String", storage_type: "String", nullable: false, unit: null, roles: [] },
                { name: "serial_identity", column: "serial", type: "String", storage_type: "String", nullable: true, unit: null, roles: [] },
                { name: "tenant_id", column: "tenant_id", type: "String", storage_type: "String", nullable: false, unit: null, roles: [] },
              ],
            },
          ],
          [
            "capabilities",
            {
              dimensions: [],
              measures: [],
              relations: [
                {
                  id: "alarm_main_device",
                  from_dataset: "alarm",
                  to_dataset: "device",
                  cardinality: { from: "Many0", to: "Optional" },
                  guard: { field: "mecategory", op: "Eq", input: { Text: "NetworkElement" } },
                  key: {
                    op: "prefer",
                    inputs: [
                      {
                        op: "and",
                        inputs: [
                          { op: "eq", from: "res_id", to: "id" },
                          { op: "eq", from: "tenant_id", to: "tenant_id" },
                        ],
                      },
                      {
                        op: "and",
                        inputs: [
                          { op: "eq", from: "res_id", to: "serial_identity" },
                          { op: "eq", from: "tenant_id", to: "tenant_id" },
                        ],
                      },
                    ],
                  },
                },
              ],
              links: [],
            },
          ],
          [
            "relations",
            {
              relations: [
                {
                  id: "alarm_main_device",
                  from: { dataset: "alarm", role: "device" },
                  to: { dataset: "device", role: "id" },
                },
              ],
              alternatives: [],
            },
          ],
        ],
      },
    },
  },
});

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

test(
  "opt-in IC integration test verifies IDs, evidence pointers, guards, Prefer order, and merged link key",
  { skip: !IC_WASM_PATH },
  async () => {
    const wasmBytes = await fs.readFile(IC_WASM_PATH);
    const extracted = extractTeloraSection(wasmBytes);
    assert.equal(extracted.ok, true);
    const rawInfo = JSON.parse(
      new TextDecoder("utf-8", { fatal: true }).decode(extracted.sectionBytes),
    );

    const res = await adaptTeloraWasmFile(IC_WASM_PATH);
    assert.equal(res.ok, true, JSON.stringify(res.diagnostics));

    const snap = res.snapshot;
    assert.equal(snap.datasets.coverage, "partial");
    assert.equal(snap.relations.coverage, "partial");
    assert.equal(snap.links.coverage, "partial");

    // Independently enumerate IDs from raw telora.build.information
    const insts = rawInfo.entries["ontology.knowledge"].data.instructions;
    const rawDatasetIds = new Set(
      insts.filter((x) => x[0] === "dataset").map((x) => x[1].id),
    );
    const rawCaps = insts.find((x) => x[0] === "capabilities")[1];
    const rawRelationIds = new Set(rawCaps.relations.map((r) => r.id));
    const rawLinkIds = new Set(rawCaps.links.map((l) => l.id));
    const rawDimKeys = new Set(
      rawCaps.dimensions.map((d) => `${d.dataset}::${d.id}`),
    );
    const rawMeasKeys = new Set(
      rawCaps.measures.map((m) => `${m.dataset}::${m.id}`),
    );

    const snapDatasetIds = new Set(snap.datasets.items.map((d) => d.id[1]));
    const snapRelationIds = new Set(snap.relations.items.map((r) => r.id[1]));
    const snapLinkIds = new Set(snap.links.items.map((l) => l.id[1]));
    const snapDimKeys = new Set(
      snap.datasets.items.flatMap((d) =>
        d.dimensions.items.map((dim) => `${dim.id[1]}::${dim.id[2]}`),
      ),
    );
    const snapMeasKeys = new Set(
      snap.datasets.items.flatMap((d) =>
        d.measures.items.map((m) => `${m.id[1]}::${m.id[2]}`),
      ),
    );

    assert.deepEqual(snapDatasetIds, rawDatasetIds);
    assert.deepEqual(snapRelationIds, rawRelationIds);
    assert.deepEqual(snapLinkIds, rawLinkIds);
    assert.deepEqual(snapDimKeys, rawDimKeys);
    assert.deepEqual(snapMeasKeys, rawMeasKeys);

    const netDev = snap.datasets.items.find((d) => d.id[1] === "network_device");
    assert.ok(netDev);
    assert.deepEqual(netDev.subjects.value, [
      { entity: "Device", field: ["field", "network_device", "id"] },
    ]);

    // Check alarm_main_network_device
    const alarmRel = snap.relations.items.find(
      (r) => r.id[1] === "alarm_main_network_device",
    );
    assert.ok(alarmRel);
    assert.equal(alarmRel.key.value.op, "prefer");
    assert.deepEqual(alarmRel.key.value.inputs[0], {
      op: "and",
      inputs: [
        {
          op: "eq",
          from: ["field", "current_alarm", "res_id"],
          to: ["field", "network_device", "id"],
        },
        {
          op: "eq",
          from: ["field", "current_alarm", "tenant_id"],
          to: ["field", "network_device", "tenant_id"],
        },
      ],
    });
    assert.deepEqual(alarmRel.key.value.inputs[1], {
      op: "and",
      inputs: [
        {
          op: "eq",
          from: ["field", "current_alarm", "res_id"],
          to: ["field", "network_device", "serial_identity"],
        },
        {
          op: "eq",
          from: ["field", "current_alarm", "tenant_id"],
          to: ["field", "network_device", "tenant_id"],
        },
      ],
    });
    assert.deepEqual(alarmRel.guard.value, {
      op: "comparison",
      operand: ["field", "current_alarm", "mecategory"],
      operator: "Eq",
      input: { kind: "string", value: "NetworkElement" },
    });
    assert.equal(alarmRel.from_role.value, "device");
    assert.equal(alarmRel.to_role.value, "id");

    // Verify all evidence pointers resolve cleanly against raw metadata
    assert.ok(resolveJsonPointer(rawInfo, alarmRel.key.at[0]).op === "prefer");
    assert.equal(resolveJsonPointer(rawInfo, alarmRel.from_role.at[0]), "device");
    if (res.sha256 === PINNED_IC_SHA) {
      assert.deepEqual(alarmRel.key.at, [
        "/entries/ontology.knowledge/data/instructions/88/1/relations/31/key",
      ]);
      assert.deepEqual(alarmRel.from_role.at, [
        "/entries/ontology.knowledge/data/instructions/89/1/relations/31/from/role",
      ]);
    }

    // Check physical_link_attached_device merged Or key
    const mergedLinkRel = snap.relations.items.find(
      (r) => r.id[1] === "physical_link_attached_device",
    );
    assert.ok(mergedLinkRel);
    assert.deepEqual(mergedLinkRel.key.value, {
      op: "or",
      inputs: [
        {
          op: "eq",
          from: ["field", "physical_link", "a_ne_res_id"],
          to: ["field", "network_device", "id"],
        },
        {
          op: "eq",
          from: ["field", "physical_link", "z_ne_res_id"],
          to: ["field", "network_device", "id"],
        },
      ],
    });

    // Check compound Any + to-side guard
    const apGuardRel = snap.relations.items.find(
      (r) => r.id[1] === "ap_ssid_kpi_of_device",
    );
    assert.ok(apGuardRel);
    assert.equal(apGuardRel.guard.value.op, "any");
    assert.deepEqual(apGuardRel.guard.value.inputs[0].operand, [
      "field",
      "network_device",
      "classification",
    ]);
  },
);
