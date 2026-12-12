import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import test from "node:test";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("../", import.meta.url));
const known = (value, path) => ({ state: "known", value, at: [path] });
const complete = (items, path) => ({ coverage: "complete", items, at: [path] });

function field(owner, id) {
  const path = `/fields/${owner}/${id}`;
  return {
    id: ["field", owner, id],
    at: [path],
    persistent_id: known(null, path),
    physical_column: known(id, path),
    logical_type: known(id === "time" ? "ontology/scalars::DateTimeUtc" : "string", path),
    storage_type: known(null, path),
    nullable: known(false, path),
    unit: known(null, path),
    declared_roles: known([], path),
  };
}

function dimension(id, source, grouping, operators) {
  const path = `/dimensions/node/${id}`;
  return {
    id: ["dimension", "node", id],
    at: [path],
    persistent_id: known(null, path),
    symbol: known(id, path),
    source_field: known(["field", "node", source], path),
    output_type: known(source === "time" ? "Text" : "string", path),
    groupable: known(grouping, `${path}/groupable`),
    filterable: known(true, path),
    projectable: known(true, path),
    operators: known(operators, `${path}/operators`),
    utc_bucket: known(null, path),
    computed: known(false, path),
  };
}

function dataset(id, fields, dimensions = [], clock = null) {
  const path = `/datasets/${id}`;
  return {
    id: ["dataset", id],
    at: [path],
    persistent_id: known(null, path),
    symbol: known(id, path),
    kind: known("entity", path),
    source: known(null, path),
    subjects: known([], path),
    grain: known([], path),
    scope: known(null, path),
    parent: known(null, path),
    clock: known(clock, `${path}/clock`),
    fields: complete(fields.map((name) => field(id, name)), `${path}/fields`),
    dimensions: complete(dimensions, `${path}/dimensions`),
    measures: complete([], `${path}/measures`),
  };
}

function edge(side) {
  const path = `/relations/${side}`;
  return {
    id: ["relation", side],
    at: [path],
    persistent_id: known(null, path),
    from: known(["dataset", "cable"], path),
    to: known(["dataset", "node"], path),
    from_cardinality: known("one", path),
    to_cardinality: known("zero_or_more", path),
    from_role: known(`${side}_end`, path),
    to_role: known("participant", path),
    key: known({
      op: "eq",
      from: ["field", "cable", `${side}_id`],
      to: ["field", "node", "id"],
    }, `${path}/key`),
    guard: known(null, path),
  };
}

function goodModel() {
  return {
    format: "ontolens/model-ir",
    version: { major: 1, minor: 0 },
    requires: [],
    source: {
      sha256: "0".repeat(64),
      profile: "conformance",
      revision: null,
      adapter: "test",
    },
    datasets: complete([
      dataset("cable", ["a_id", "z_id"]),
      dataset("node", ["id", "vendor", "time"], [
        dimension("manufacturer", "vendor", true, ["eq"]),
        dimension("sample_time", "time", false, ["eq", "gte"]),
      ], { profile: "telora/ontology-knowledge-javascript-v1", raw: "time" }),
    ], "/datasets"),
    relations: complete([edge("a"), edge("z")], "/relations"),
    links: complete([], "/links"),
  };
}

const contract = {
  format: "ontolens.contract",
  version: 1,
  roles: [{
    id: "nodes",
    required_subjects: ["node"],
    bindings: [{ dataset: "node", vendor_dimension: "manufacturer", clock_dimension: "sample_time" }],
  }],
  rules: [
    { id: "vendor", role: "nodes", kind: "vendor_groupable" },
    { id: "clock", role: "nodes", kind: "kpi_clock", required_operators: ["eq", "gte"] },
    { id: "presence", role: "nodes", kind: "az_coverage", hub: "cable", a_role: "a_end", z_role: "z_end" },
    {
      id: "parity", role: "nodes", kind: "az_parity", hub: "cable", a_role: "a_end", z_role: "z_end",
      field_pairs: [{ a: "a_id", z: "z_id" }],
    },
  ],
};

function verify(model, nonPassing = []) {
  const args = ["ONTOLENS_FIXTURE", "verify", JSON.stringify(model), JSON.stringify(contract)];
  const run = (target) => JSON.parse(execFileSync(
    "moon", ["run", "--target", target, "conformance", "--", ...args],
    { cwd: root, encoding: "utf8" },
  ));
  const js = run("js");
  assert.deepEqual(run("wasm"), js);
  assert.equal(js.ok, true, JSON.stringify(js));
  assert.deepEqual(js.findings.map((finding) => finding.rule), ["clock", "parity", "presence", "vendor"]);
  assert.deepEqual(
    js.findings.filter((finding) => finding.verdict !== "pass")
      .map(({ rule, subject, verdict, required }) => ({ rule, subject, verdict, required })),
    nonPassing.map(([rule, verdict]) => ({ rule, verdict, subject: ["dataset", "node"], required: true })),
  );
  assert.equal(js.blocking, nonPassing.length !== 0);
  return js.findings;
}

function assertEvidence(finding, path, reason) {
  const evidence = { source: "model", path };
  if (reason !== undefined) evidence.reason = reason;
  const actual = finding.evidence.find((item) => item.source === "model" && item.path === path && item.reason === reason);
  assert.deepEqual(actual, evidence);
}

test("complete reference model satisfies every obligation", () => {
  verify(goodModel());
});

test("deleting Z fails parity for the required participant", () => {
  const model = goodModel();
  model.relations.items.pop();
  const [, parity, presence] = verify(model, [["parity", "fail"]]);
  assert.deepEqual(presence.observed, { a_count: 1, z_count: 0 });
  assert.equal(parity.coverage, "complete");
  assert.deepEqual(parity.expected.missing_z, [{
    a_relation: "a",
    expected_z: {
      from: ["dataset", "cable"], to: ["dataset", "node"],
      from_role: "z_end", to_role: "participant",
      from_cardinality: "one", to_cardinality: "zero_or_more",
      key: { op: "eq", from: ["field", "cable", "z_id"], to: ["field", "node", "id"] },
      guard: null,
    },
  }]);
  assertEvidence(parity, "/relations/a/key");
});

test("removing vendor grouping fails the vendor rule for its bound dimension", () => {
  const model = goodModel();
  model.datasets.items[1].dimensions.items[0].groupable.value = false;
  const [, , , vendor] = verify(model, [["vendor", "fail"]]);
  assert.deepEqual(vendor.expected, { dimension: "manufacturer", groupable: true });
  assert.deepEqual(vendor.observed, { status: "present", groupable: false });
  assertEvidence(vendor, "/dimensions/node/manufacturer/groupable");
});

test("clock identity and raw temporal evidence precede operator checks", () => {
  for (const [property, value, verdict, status] of [
    ["source_field", ["field", "node", "vendor"], "fail", "clock_source_mismatch"],
    ["utc_bucket", "Day", "fail", "bucketed_clock"],
    ["computed", true, "fail", "computed_clock"],
    ["output_type", "Integer", "fail", "clock_type_mismatch"],
    ["filterable", false, "fail", "clock_not_filterable"],
    ["source_field", undefined, "unknown", "source_unobserved"],
    ["computed", undefined, "unknown", "computed_unobserved"],
  ]) {
    const model = goodModel();
    const dim = model.datasets.items[1].dimensions.items[1];
    if (value !== undefined) dim[property].value = value;
    else if (property === "computed") delete dim.computed;
    else dim[property] = { state: "unavailable", reason: "redacted", at: ["/source"] };
    const [finding] = verify(model, [["clock", verdict]]);
    assert.equal(finding.observed.status, status);
  }
  const model = goodModel();
  model.datasets.items[1].fields.items[2].logical_type.value = "Integer";
  assert.equal(verify(model, [["clock", "fail"]])[0].observed.status, "clock_type_mismatch");
});

test("dropping an operator fails the clock rule for its bound dimension", () => {
  const model = goodModel();
  model.datasets.items[1].dimensions.items[1].operators.value = ["eq"];
  const [clock] = verify(model, [["clock", "fail"]]);
  assert.deepEqual(clock.expected, { dimension: "sample_time", required_operators: ["eq", "gte"] });
  assert.deepEqual(clock.observed, { status: "present", operators: ["eq"], missing_operators: ["gte"] });
  assertEvidence(clock, "/dimensions/node/sample_time/operators");
});

test("hiding Z produces a blocking unknown with a known A witness", () => {
  const model = goodModel();
  // The observer suppresses Z and declares the remaining inventory partial.
  model.relations = {
    coverage: "partial",
    items: model.relations.items.slice(0, 1),
    at: ["/relations"],
    reason: "redacted",
  };
  const [, parity, presence] = verify(model, [["parity", "unknown"]]);
  assert.equal(parity.coverage, "partial");
  assert.deepEqual(presence.observed, { a_count: 1, z_count: 0 });
  assertEvidence(parity, "/relations", "redacted");
});
