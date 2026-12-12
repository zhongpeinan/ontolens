import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import { buildTestWasm, resolveJsonPointer, SYNTHETIC_TELORA_JSON } from "./telora_fixture.mjs";
import { extractTeloraSection, lintTeloraWasm, TELORA_SECTION_NAME } from "./telora_host.mjs";

const contract = JSON.parse(await readFile(new URL("../examples/ic.contract.json", import.meta.url), "utf8"));
const endpointRules = contract.rules.filter(({ id }) => id === "endpoint_coverage" || id === "endpoint_parity");
const portContract = {
  ...contract,
  roles: contract.roles.filter(({ id }) => id === "link_participants"),
  rules: endpointRules,
};
const modelScopeContract = {
  ...portContract,
  rules: endpointRules.map(({ scope, ...rule }) => rule),
};
const icWasmPath = process.env.ONTOLENS_IC_WASM;

function instruction(metadata, tag) {
  return metadata.entries["ontology.knowledge"].data.instructions.find(([kind]) => kind === tag)[1];
}

function syntheticMetadata() {
  const metadata = JSON.parse(SYNTHETIC_TELORA_JSON);
  const { instructions } = metadata.entries["ontology.knowledge"].data;
  const capabilities = instruction(metadata, "capabilities");
  const declarations = instruction(metadata, "relations");
  for (const [id, fields] of [["port", ["id", "alias"]], ["physical_link", ["id", "a_port_dn", "z_port_dn"]]]) {
    instructions.push(["dataset", {
      id, kind: "Entity", source: id, subjects: [{ entity: id, field: "id" }], grain: ["id"],
      scope: [], clock: null,
      fields: fields.map(name => ({ name, column: name, type: "String", nullable: false })),
    }]);
  }
  for (const [side, role] of [["a", "a_port_dn"], ["z", "z_port_dn"]]) {
    const id = `port_${side}_physical_link`;
    capabilities.relations.push({
      id, from_dataset: "port", to_dataset: "physical_link",
      cardinality: { from: "Optional", to: "Many0" },
      key: { op: "eq", from: "id", to: role }, guard: null,
    });
    declarations.relations.push({ id, from: { dataset: "port", role: "id" }, to: { dataset: "physical_link", role } });
  }
  const id = "network_port_attached_link";
  const roles = ["a_port_dn", "z_port_dn"];
  capabilities.relations.push({
    id, from_dataset: "physical_link", to_dataset: "port",
    cardinality: { from: "Many0", to: "Many0" }, guard: null,
    key: { op: "or", inputs: roles.map(from => ({ op: "eq", from, to: "id" })) },
  });
  declarations.alternatives.push({
    id,
    choices: roles.map(role => ({ from: { dataset: "physical_link", role }, to: { dataset: "port", role: "id" } })),
  });
  return metadata;
}

function asWasm(metadata) {
  return buildTestWasm([{ name: TELORA_SECTION_NAME, payload: JSON.stringify(metadata) }]);
}

function portEdges(metadata) {
  const capabilities = instruction(metadata, "capabilities");
  const declarations = instruction(metadata, "relations");
  const [a, z] = ["a_port_dn", "z_port_dn"].map(role => {
    const declaration = declarations.relations.find(relation =>
      relation.from.dataset === "port" && relation.to.dataset === "physical_link" && relation.to.role === role);
    assert.ok(declaration, role);
    const edge = capabilities.relations.find(({ id }) => id === declaration.id);
    assert.ok(edge, declaration.id);
    return edge;
  });
  return { a, z, capabilities, declarations };
}

const mutationCases = [
  {
    name: "matching A and Z", counts: [1, 1], verdicts: ["pass", "pass"],
    mutate() {},
  },
  {
    name: "both direct edges missing", counts: [0, 0], verdicts: ["fail", "pass"],
    mutate({ a, z, capabilities }) {
      capabilities.relations = capabilities.relations.filter(relation => relation !== a && relation !== z);
    },
  },
  {
    name: "Z missing", counts: [1, 0], verdicts: ["pass", "fail"],
    mutate({ z, capabilities }) {
      capabilities.relations = capabilities.relations.filter(relation => relation !== z);
    },
  },
  {
    name: "wrong Z key", counts: [1, 1], verdicts: ["pass", "fail"],
    mutate({ a, z }) { z.key = structuredClone(a.key); },
  },
  {
    name: "wrong Z cardinality", counts: [1, 1], verdicts: ["pass", "fail"],
    mutate({ z }) { z.cardinality.from = "Many0"; },
  },
  {
    name: "duplicate Z signature", counts: [1, 2], verdicts: ["pass", "fail"],
    mutate({ z, capabilities, declarations }) {
      const id = z.id + "_duplicate";
      capabilities.relations.push({ ...structuredClone(z), id });
      const declaration = declarations.relations.find(relation => relation.id === z.id);
      declarations.relations.push({ ...structuredClone(declaration), id });
    },
  },
  {
    name: "unresolved Z role", counts: [1, 0], verdicts: ["pass", "unknown"], coverage: "partial",
    mutate({ z, declarations }) {
      declarations.relations = declarations.relations.filter(relation => relation.id !== z.id);
    },
  },
];

async function assertPortFindings(wasm, metadata, appliedContract, counts, verdicts, coverage) {
  const result = await lintTeloraWasm(wasm, JSON.stringify(appliedContract));
  assert.equal(result.ok, true, JSON.stringify(result.diagnostics));
  const findings = result.report.findings.filter(({ rule }) => endpointRules.some(({ id }) => id === rule));
  assert.deepEqual(findings.map(({ rule }) => rule), ["endpoint_coverage", "endpoint_parity"]);
  for (const finding of findings) {
    assert.deepEqual(finding.subject, ["dataset", "port"]);
    assert.equal(finding.coverage, coverage);
    assert.deepEqual([finding.observed.a_count, finding.observed.z_count], counts);
    for (const { source, path } of finding.evidence) {
      assert.notEqual(resolveJsonPointer(source === "model" ? metadata : appliedContract, path), undefined, path);
    }
  }
  assert.deepEqual(findings.map(({ verdict }) => verdict), verdicts);
  return result.report;
}

async function runMutationCases(t, original, appliedContract) {
  for (const { name, counts, verdicts, coverage = "complete", mutate } of mutationCases) {
    await t.test(name, async () => {
      const metadata = structuredClone(original);
      mutate(portEdges(metadata));
      const report = await assertPortFindings(asWasm(metadata), metadata, appliedContract, counts, verdicts, coverage);
      if (appliedContract === portContract) {
        assert.equal(report.blocking, verdicts.some(verdict => verdict !== "pass"));
      }
    });
  }
}

test("lints published direct port relations in synthetic Telora Wasm", async t => {
  await runMutationCases(t, syntheticMetadata(), portContract);
});

test("uses partial model coverage when the A/Z rules omit scope", async () => {
  const metadata = syntheticMetadata();
  await assertPortFindings(asWasm(metadata), metadata, modelScopeContract, [1, 1], ["pass", "unknown"], "partial");
  mutationCases.find(({ name }) => name === "both direct edges missing").mutate(portEdges(metadata));
  await assertPortFindings(asWasm(metadata), metadata, modelScopeContract, [0, 0], ["unknown", "unknown"], "partial");
});

test("lints original IC Wasm and mutations of its Telora metadata", {
  skip: icWasmPath ? false : "set ONTOLENS_IC_WASM to an explicit artifact path",
}, async t => {
  const wasm = await readFile(icWasmPath);
  const extracted = extractTeloraSection(wasm);
  assert.equal(extracted.ok, true, JSON.stringify(extracted.diagnostics));
  const metadata = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(extracted.sectionBytes));
  const report = await assertPortFindings(wasm, metadata, contract, [1, 1], ["pass", "pass"], "complete");
  const participants = ["network_device", "pon_device", "port", "server_device", "source_FCSwitchDevice", "storage_device"];
  for (const kind of ["az_coverage", "az_parity"]) {
    const ids = new Set(contract.rules.filter(rule => rule.kind === kind).map(rule => rule.id));
    const results = report.findings.filter(finding => ids.has(finding.rule));
    assert.deepEqual(results.map(finding => finding.subject[1]).sort(), participants);
    for (const finding of results) {
      assert.equal(finding.expected.scope, "published");
      assert.equal(finding.verdict, "pass", finding.rule);
      assert.equal(finding.coverage, "complete", finding.rule);
      assert.deepEqual([finding.observed.a_count, finding.observed.z_count], [1, 1], finding.rule);
    }
  }
  await runMutationCases(t, metadata, contract);
});
