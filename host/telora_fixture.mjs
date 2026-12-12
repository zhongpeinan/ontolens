import assert from "node:assert/strict";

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

export function buildTestWasm(customSections = []) {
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

export function resolveJsonPointer(doc, pointer) {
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

export const SYNTHETIC_TELORA_JSON = JSON.stringify({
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
