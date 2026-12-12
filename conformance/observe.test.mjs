import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import test from "node:test";
import { fileURLToPath } from "node:url";
import { SYNTHETIC_TELORA_JSON, resolveJsonPointer } from "../host/telora_fixture.mjs";

const root = fileURLToPath(new URL("../", import.meta.url));
const golden = JSON.parse(readFileSync(new URL("../schema/golden/v1-complete.snapshot.json", import.meta.url)));
const relation = (snapshot) => snapshot.relations.items[0];
const dimension = (snapshot) => snapshot.datasets.items[0].dimensions.items[0];
const rawFixture = () => JSON.parse(SYNTHETIC_TELORA_JSON);
const instructions = (raw) => raw.entries["ontology.knowledge"].data.instructions;

function observe(mode, input, baseline) {
  const args = ["ONTOLENS_FIXTURE", mode, JSON.stringify(input)];
  if (baseline !== undefined) args.push(JSON.stringify(baseline));
  const run = (target) => JSON.parse(execFileSync(
    "moon", ["run", "--target", target, "conformance", "--", ...args],
    { cwd: root, encoding: "utf8" },
  ));
  const js = run("js");
  assert.deepEqual(run("wasm"), js);
  if (js.ok) assert.deepEqual(js.roundTrip, { equal: true, sameObservation: true });
  return js;
}

function diagnosis(result, stage, code, path) {
  assert.equal(result.ok, false);
  assert.ok(
    result.diagnostics.some((diag) => diag.stage === stage && diag.code === code && diag.path === path),
    JSON.stringify(result.diagnostics),
  );
}

function assertKeyComparison(result, equal) {
  assert.equal(result.ok, true);
  assert.equal(result.comparison.relationKeysComparable, equal !== null);
  assert.equal(result.comparison.sameRelationKeys, equal);
}

const tenant = {
  op: "eq", from: ["field", "alarm", "tenant_id"], to: ["field", "device", "tenant_id"],
};
const guard = {
  op: "comparison", operand: ["field", "alarm", "mecategory"], operator: "Eq",
  input: { kind: "string", value: "NetworkElement" },
};
function expectedBranch(target) {
  return {
    op: "and",
    inputs: [{ op: "eq", from: ["field", "alarm", "res_id"], to: ["field", "device", target] }, tenant],
  };
}

test("the independent golden text covers all six record families", () => {
  const output = observe("ir", golden);
  assert.equal(output.ok, true);
  assert.deepEqual(output.snapshot, golden);
});

test("Prefer differs from Or and both tenant predicates and the guard survive", () => {
  const original = rawFixture();
  const changed = rawFixture();
  instructions(changed)[2][1].relations[0].key.op = "or";
  for (const [op, input] of [["prefer", original], ["or", changed]]) {
    const output = observe("telora", input, original);
    assertKeyComparison(output, op === "prefer");
    const rel = relation(output.snapshot);
    assert.deepEqual(rel.key.value, { op, inputs: [expectedBranch("id"), expectedBranch("serial_identity")] });
    assert.deepEqual(rel.guard.value, guard);
  }
});

test("swapping Prefer branches changes their ordered comparison", () => {
  const changed = rawFixture();
  instructions(changed)[2][1].relations[0].key.inputs.reverse();
  const output = observe("telora", changed, rawFixture());
  assertKeyComparison(output, false);
  assert.deepEqual(relation(output.snapshot).key.value.inputs, [expectedBranch("serial_identity"), expectedBranch("id")]);
});

test("an unknown child preserves its parent and makes key comparison unknown", () => {
  const changed = rawFixture();
  const unknown = { op: "vendor_match", parameters: { weight: 0.5 } };
  instructions(changed)[2][1].relations[0].key.inputs[1] = unknown;
  const output = observe("telora", changed, rawFixture());
  assertKeyComparison(output, null);
  const key = relation(output.snapshot).key.value;
  assert.equal(key.op, "prefer");
  assert.deepEqual(key.inputs[0], expectedBranch("id"));
  assert.equal(key.inputs[1].op, "opaque");
  assert.deepEqual(key.inputs[1].raw, unknown);
});

test("Prefer with one operand produces a diagnostic at the expression path", () => {
  const changed = structuredClone(golden);
  relation(changed).key.value.inputs.pop();
  diagnosis(observe("ir", changed), "decode", "invalid_arity", "/relations/items/0/key/value/inputs");
});

test("a deleted endpoint is absent under complete coverage and unobserved under partial coverage", () => {
  const complete = structuredClone(golden);
  const endpoint = structuredClone(complete.datasets.items[1]);
  endpoint.id = ["dataset", "Z"];
  endpoint.grain.value = [];
  endpoint.fields.items = [];
  complete.datasets.items.unshift(endpoint);
  assert.equal(observe("ir", complete).index.missingDataset.status, "found");
  complete.datasets.items.shift();
  const partial = structuredClone(complete);
  Object.assign(partial.datasets, { coverage: "partial", reason: "redacted" });
  const absent = observe("ir", complete).index.missingDataset;
  const unobserved = observe("ir", partial).index.missingDataset;
  assert.equal(absent.status, "absent");
  assert.equal(absent.coverage, "complete");
  assert.equal(unobserved.status, "unobserved");
  assert.equal(unobserved.coverage, "partial");
  assert.equal(unobserved.reason, "redacted");
});

function endpointEdges() {
  const snapshot = structuredClone(golden);
  const a = relation(snapshot);
  const z = structuredClone(a);
  z.id = ["relation", "z_edge"];
  a.key.value = { op: "eq", from: ["field", "hub", "id"], to: ["field", "participant", "id"] };
  z.key.value = { op: "eq", from: ["field", "hub", "alt_key"], to: ["field", "participant", "serial"] };
  delete a.key.origins;
  delete z.key.origins;
  snapshot.relations.items.push(z);
  snapshot.links.items[0].z_relation.value = z.id;
  return snapshot;
}

test("complete endpoint inventory survives identical A and Z keys, while key comparison detects the change", () => {
  const original = endpointEdges();
  const changed = structuredClone(original);
  changed.relations.items[1].key.value = relation(changed).key.value;
  const output = observe("ir", changed, original);
  assertKeyComparison(output, false);
  assert.equal(output.index.relations.coverage, "complete");
  assert.deepEqual(output.index.relations.items, [["relation", "hub_primary_participant"], ["relation", "z_edge"]]);
  assert.deepEqual(output.snapshot.links.items[0].a_relation.value, ["relation", "hub_primary_participant"]);
  assert.deepEqual(output.snapshot.links.items[0].z_relation.value, ["relation", "z_edge"]);
});

test("parallel edges have distinct IDs and a self-loop appears in both directions", () => {
  const changed = endpointEdges();
  const loop = structuredClone(relation(changed));
  loop.id = ["relation", "loop"];
  loop.to.value = loop.from.value;
  loop.key.value.to = ["field", "hub", "id"];
  loop.guard.value = null;
  changed.relations.items.push(loop);
  const output = observe("ir", changed);
  assert.equal(output.ok, true);
  const { entities, relations } = output.index;
  assert.deepEqual(relations.items, [["relation", "hub_primary_participant"], ["relation", "loop"], ["relation", "z_edge"]]);
  assert.deepEqual(entities.hub.incoming.items, [["relation", "loop"]]);
  assert.deepEqual(entities.hub.outgoing.items, relations.items);
  assert.deepEqual(entities.participant.incoming.items, [["relation", "hub_primary_participant"], ["relation", "z_edge"]]);
});

test("false, omitted, and redacted groupability survive encode and decode as distinct facts", () => {
  for (const expected of [
    { state: "known", value: false, at: ["/datasets/0"] },
    { state: "unavailable", reason: "omitted", at: ["/datasets/0"] },
    { state: "unavailable", reason: "redacted", at: ["/datasets/0"] },
  ]) {
    const changed = structuredClone(golden);
    dimension(changed).groupable = expected;
    const output = observe("ir", changed);
    assert.equal(output.ok, true);
    assert.deepEqual(dimension(output.snapshot).groupable, expected);
  }
});

test("symbol edits keep the local ID while an ID change moves the observed record", () => {
  const changed = structuredClone(golden);
  const participant = changed.datasets.items[1];
  participant.symbol.value = "Renamed participant";
  const renamed = observe("ir", changed, golden);
  assert.equal(renamed.comparison.sameObservation, false);
  assert.deepEqual(renamed.index.datasets.items, [["dataset", "hub"], ["dataset", "participant"]]);
  assert.equal(renamed.snapshot.datasets.items[1].symbol.value, "Renamed participant");

  const newId = JSON.parse(JSON.stringify(changed, (_key, value) => value === "participant" ? "Z" : value));
  const rekeyed = observe("ir", newId, changed);
  assert.equal(rekeyed.comparison.sameObservation, false);
  assert.deepEqual(rekeyed.index.datasets.items, [["dataset", "Z"], ["dataset", "hub"]]);
  assert.equal(rekeyed.index.missingDataset.status, "found");

  // Validate explicit correspondence against the observed IDs in this test.
  const checkAlignment = ([oldId, newId]) => {
    assert.ok(Object.hasOwn(renamed.index.entities, oldId), "stale source ID");
    assert.ok(Object.hasOwn(rekeyed.index.entities, newId), "stale target ID");
  };
  checkAlignment(["participant", "Z"]);
  assert.throws(() => checkAlignment(["participant", "participant"]), /stale target ID/);
});

test("shifting instruction positions changes provenance but preserves semantic observations", () => {
  const original = rawFixture();
  const moved = rawFixture();
  const input = instructions(moved);
  [input[0], input[1]] = [input[1], input[0]];
  const before = observe("telora", original);
  const after = observe("telora", moved, original);
  assert.equal(after.comparison.sameObservation, true);
  for (const [raw, output, expected] of [
    [original, before, "/entries/ontology.knowledge/data/instructions/0/1"],
    [moved, after, "/entries/ontology.knowledge/data/instructions/1/1"],
  ]) {
    const alarm = output.snapshot.datasets.items.find(({ id }) => id[1] === "alarm");
    assert.deepEqual(alarm.at, [expected]);
    assert.equal(resolveJsonPointer(raw, expected).id, "alarm");
  }
});

test("optional annotations are accepted and unknown required features are rejected", () => {
  const changed = structuredClone(golden);
  changed.documentation_hint = "optional producer annotation";
  const output = observe("ir", changed);
  assert.equal(output.ok, true);
  assert.deepEqual(output.snapshot, golden);
  changed.requires.push("vendor/unsupported");
  diagnosis(observe("ir", changed), "version", "unsupported_required_feature", "/requires/1");
});

test("duplicate IDs and wrong field owners fail validation", () => {
  const duplicate = structuredClone(golden);
  duplicate.datasets.items.push(structuredClone(duplicate.datasets.items[0]));
  diagnosis(observe("ir", duplicate), "validate", "duplicate_id", "/datasets/items/2/id");
  const wrongOwner = structuredClone(golden);
  wrongOwner.datasets.items[0].fields.items[0].id[1] = "participant";
  diagnosis(observe("ir", wrongOwner), "validate", "invalid_owner", "/datasets/items/0/fields/items/0/id");
});
