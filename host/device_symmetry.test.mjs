import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test, { after, before } from "node:test";
import { fileURLToPath } from "node:url";
import {
  INVENTORY_SCHEMA,
  inventoryFromTeloraMetadata,
  inventoryFromWasmBytes,
} from "../conformance/device_inventory.mjs";
import {
  applyFcProducerRename,
  buildFiveFamilyTeloraMetadata,
  FIVE_DEVICE_FAMILIES,
  reverseAzKeys,
} from "./device_symmetry_fixture.mjs";
import { buildTestWasm, resolveJsonPointer } from "./telora_fixture.mjs";
import { extractTeloraSection, lintTeloraWasm, TELORA_SECTION_NAME } from "./telora_host.mjs";

const cli = fileURLToPath(new URL("../bin/ontolens", import.meta.url));
const symmetryContractPath = fileURLToPath(
  new URL("../examples/ic-device-symmetry.contract.json", import.meta.url),
);
const legacyContractPath = fileURLToPath(
  new URL("../examples/ic.contract.json", import.meta.url),
);

const symmetryContractText = await readFile(symmetryContractPath, "utf8");
const symmetryContract = JSON.parse(symmetryContractText);
const legacyContractText = await readFile(legacyContractPath, "utf8");
const icWasmPath = process.env.ONTOLENS_IC_WASM;

const icMissingAttachedByDigest = new Map([
  ["1ff8caadd2738062e0307e336cb16e7872f807c6e8b279d68adaf18eb29c2528", [
    "pon_device", "source_FCSwitchDevice", "storage_device", "port",
  ]],
  ["578d7e7da6c54e3c64114967eee14bf33473b63a0bdb0ecd3ee38cfbfb6399af", []],
  ["bc84521c32f85174af0cf129a4ebfaeb54af63827589ece61b2aa2e0b5e7514a", []],
]);

let cwd;

before(async () => {
  cwd = await mkdtemp(join(tmpdir(), "ontolens-device-symmetry-"));
});

after(async () => {
  if (cwd) await rm(cwd, { recursive: true, force: true });
});

function asWasm(metadata) {
  return buildTestWasm([
    { name: TELORA_SECTION_NAME, payload: JSON.stringify(metadata) },
  ]);
}

function collectInventoryCells(obj, out = []) {
  if (!obj || typeof obj !== "object") return out;
  if (obj.status === "resolved" || obj.status === "unresolved") {
    out.push(obj);
    return out;
  }
  for (const val of Object.values(obj)) {
    if (val && typeof val === "object") {
      collectInventoryCells(val, out);
    }
  }
  return out;
}

function findFinding(report, rule, subjectId) {
  return report.findings.find(
    (f) => f.rule === rule && f.subject?.[0] === "dataset" && f.subject?.[1] === subjectId,
  );
}

function assertEvidenceResolves(report, metadata, contractDoc) {
  for (const finding of report.findings) {
    for (const ev of finding.evidence) {
      const target = ev.source === "model" ? metadata : contractDoc;
      assert.notEqual(
        resolveJsonPointer(target, ev.path),
        undefined,
        `unresolvable ${ev.source} pointer ${ev.path} on ${finding.rule}/${JSON.stringify(finding.subject)}`,
      );
    }
  }
}

test("device_inventory generates five-family matrix with provenance, unresolved cells, and separate classifications", async () => {
  const metadata = buildFiveFamilyTeloraMetadata();
  const wasm = asWasm(metadata);
  const inv = await inventoryFromWasmBytes(wasm);

  assert.equal(inv.schema, INVENTORY_SCHEMA);
  assert.deepEqual(inv.population, [...FIVE_DEVICE_FAMILIES].sort());
  assert.equal(inv.summary.family_count, 5);
  assert.equal(inv.summary.endpoint_control_count, 1);
  // Four device families (pon, server, FC, storage) do not publish Link records in IC.
  assert.equal(inv.summary.unresolved_cells, 4);

  // port is isolated in endpoint_controls and excluded from device families
  assert.equal(Object.hasOwn(inv.families, "port"), false);
  assert.equal(inv.endpoint_controls.port.role_boundary, "separate_endpoint_control");
  assert.equal(inv.endpoint_controls.port.endpoints.a_hub_field.value, "a_port_dn");
  assert.equal(inv.endpoint_controls.port.endpoints.z_hub_field.value, "z_port_dn");
  assert.equal(inv.endpoint_controls.port.endpoints.link_direction.value, "Undirected");

  // network_device preserves both Peer (Undirected) and Downstream (Directed) links
  const netLinks = inv.families.network_device.endpoints.link_direction;
  assert.equal(netLinks.status, "resolved");
  assert.deepEqual(
    netLinks.links.map((l) => [l.id, l.direction]),
    [
      ["physical_link_downstream_device", "Directed"],
      ["physical_link_peer_device", "Undirected"],
    ],
  );

  // Every resolved cell provenance pointer resolves in metadata
  const baselineCells = collectInventoryCells({
    families: inv.families,
    endpoint_controls: inv.endpoint_controls,
  });
  const unresolvedCells = baselineCells.filter((c) => c.status === "unresolved");
  assert.equal(unresolvedCells.length, 4);
  for (const c of unresolvedCells) {
    assert.equal(c.reason, "missing_link");
  }
  for (const cell of baselineCells) {
    assert.ok(Array.isArray(cell.at) && cell.at.length > 0);
    for (const ptr of cell.at) {
      assert.notEqual(resolveJsonPointer(metadata, ptr), undefined, `inventory pointer ${ptr}`);
    }
  }

  // FC raw_id classified separately as advisory_naming_drift from missing_groupable capability_failure
  assert.equal(inv.summary.advisory_naming_drift_count, 9);
  assert.equal(inv.summary.capability_failure_count, 1);
  const drift = inv.classifications.find((c) => c.code === "noncanonical_identity_field_name");
  const capFail = inv.classifications.find((c) => c.category === "capability_failure");
  assert.ok(drift);
  assert.equal(drift.family, "source_FCSwitchDevice");
  assert.equal(drift.code, "noncanonical_identity_field_name");
  assert.equal(drift.blocking, false);
  assert.equal(drift.identity_domain_compatible, true);
  assert.ok(capFail);
  assert.equal(capFail.family, "source_FCSwitchDevice");
  assert.equal(capFail.code, "missing_groupable");
  assert.equal(capFail.blocking, true);

  // Omitting optional metadata yields explicit unresolved cells rather than inferred defaults
  const omitted = structuredClone(metadata);
  const caps = omitted.entries["ontology.knowledge"].data.instructions.find(
    ([tag]) => tag === "capabilities",
  )[1];
  const fcMfgDim = caps.dimensions.find(
    (d) => d.dataset === "source_FCSwitchDevice" && d.id === "manufacturer",
  );
  delete fcMfgDim.groupable;
  delete caps.links;

  const omittedInv = inventoryFromTeloraMetadata(omitted, "0".repeat(64));
  const omittedCells = collectInventoryCells({
    families: omittedInv.families,
    endpoint_controls: omittedInv.endpoint_controls,
  }).filter((c) => c.status === "unresolved");
  assert.ok(omittedCells.length > 0);
  assert.equal(omittedInv.summary.unresolved_cells, omittedCells.length);
  assert.equal(
    omittedInv.families.source_FCSwitchDevice.manufacturer.groupable.status,
    "unresolved",
  );
  assert.equal(
    omittedInv.families.source_FCSwitchDevice.manufacturer.groupable.reason,
    "omitted",
  );
  assert.equal(
    omittedInv.families.network_device.endpoints.link_direction.status,
    "unresolved",
  );
});

test("lintTeloraWasm and ontolens CLI evaluate synthetic five-family baseline against ic-device-symmetry.contract.json", async () => {
  const metadata = buildFiveFamilyTeloraMetadata();
  const wasm = asWasm(metadata);
  const result = await lintTeloraWasm(wasm, symmetryContractText);
  assert.equal(result.ok, true, JSON.stringify(result.diagnostics));

  const { report } = result;
  assert.equal(report.blocking, true);
  assertEvidenceResolves(report, metadata, symmetryContract);

  // source_FCSwitchDevice findings
  const fcId = findFinding(report, "01_device_identity", "source_FCSwitchDevice");
  assert.equal(fcId.verdict, "pass");
  assert.equal(fcId.required, true);
  assert.deepEqual(fcId.observed.advisories, ["noncanonical_local_name"]);

  const fcIdNaming = findFinding(report, "02_device_identity_naming", "source_FCSwitchDevice");
  assert.equal(fcIdNaming.verdict, "fail");
  assert.equal(fcIdNaming.required, false);
  assert.deepEqual(fcIdNaming.observed.issues, ["noncanonical_local_name"]);

  const fcMfg = findFinding(report, "03_manufacturer_property", "source_FCSwitchDevice");
  assert.equal(fcMfg.verdict, "fail");
  assert.equal(fcMfg.required, true);
  assert.deepEqual(fcMfg.observed.issues, ["not_groupable"]);

  const fcQueryMfg = findFinding(report, "07_query_group_manufacturer", "source_FCSwitchDevice");
  assert.equal(fcQueryMfg.verdict, "fail");
  assert.equal(fcQueryMfg.required, true);
  assert.deepEqual(fcQueryMfg.observed.issues, ["not_groupable"]);

  for (const ruleId of ["05_endpoint_binding", "06_attached_equivalence", "08_query_incident_links"]) {
    assert.equal(
      findFinding(report, ruleId, "source_FCSwitchDevice").verdict,
      "pass",
      `expected FC to pass ${ruleId}`,
    );
  }

  // Other 4 families pass all required rules
  const goodFamilies = ["network_device", "pon_device", "storage_device", "server_device"];
  const requiredDeviceRules = [
    "01_device_identity",
    "03_manufacturer_property",
    "05_endpoint_binding",
    "06_attached_equivalence",
    "07_query_group_manufacturer",
    "08_query_incident_links",
  ];
  for (const family of goodFamilies) {
    for (const ruleId of requiredDeviceRules) {
      const f = findFinding(report, ruleId, family);
      assert.equal(f.verdict, "pass", `${family} should pass ${ruleId}: ${JSON.stringify(f.observed)}`);
    }
  }
  // network_device noncanonical dimension name triggers advisory on 03 and nonblocking fail on 04
  const netProp = findFinding(report, "03_manufacturer_property", "network_device");
  assert.deepEqual(netProp.observed.advisories, ["noncanonical_dimension_name"]);
  const netPropNaming = findFinding(report, "04_manufacturer_naming", "network_device");
  assert.equal(netPropNaming.verdict, "fail");
  assert.equal(netPropNaming.required, false);

  // port is not_applicable in device_families, and passes in port_endpoint_control
  for (const ruleId of requiredDeviceRules) {
    assert.equal(findFinding(report, ruleId, "port").verdict, "not_applicable");
  }
  for (const ruleId of [
    "port_endpoint_binding",
    "port_attached_equivalence",
    "port_query_incident_links",
  ]) {
    const f = findFinding(report, ruleId, "port");
    assert.equal(f.verdict, "pass", `port should pass ${ruleId}: ${JSON.stringify(f.observed)}`);
  }
  assert.equal(findFinding(report, "network_peer_direction", "network_device").verdict, "pass");
  assert.equal(findFinding(report, "network_downstream_direction", "network_device").verdict, "pass");

  // Verify bin/ontolens lint CLI matches lintTeloraWasm
  const wasmFile = join(cwd, "five-family.wasm");
  await writeFile(wasmFile, wasm);
  const cliRes = spawnSync(
    cli,
    ["lint", wasmFile, "--contract", symmetryContractPath, "--json"],
    { cwd, encoding: "utf8", timeout: 10_000 },
  );
  assert.ifError(cliRes.error);
  assert.equal(cliRes.status, 1, cliRes.stderr);
  assert.equal(cliRes.stderr, "");
  assert.deepEqual(JSON.parse(cliRes.stdout), report);
});

test("FC producer rename clears 02_device_identity_naming while manufacturer grouping remains blocking", async () => {
  const renamedMetadata = applyFcProducerRename(buildFiveFamilyTeloraMetadata());
  const renamedWasm = asWasm(renamedMetadata);

  // Consumer binding updated for migrated producer field raw_id -> id
  const migratedContract = structuredClone(symmetryContract);
  const fcBinding = migratedContract.roles
    .find((r) => r.id === "device_families")
    .bindings.find((b) => b.dataset === "source_FCSwitchDevice");
  fcBinding.identity.field = "id";

  const result = await lintTeloraWasm(renamedWasm, JSON.stringify(migratedContract));
  assert.equal(result.ok, true, JSON.stringify(result.diagnostics));
  const { report } = result;
  assertEvidenceResolves(report, renamedMetadata, migratedContract);

  const fcId = findFinding(report, "01_device_identity", "source_FCSwitchDevice");
  assert.equal(fcId.verdict, "pass");
  assert.deepEqual(fcId.observed.advisories, []);

  const fcIdNaming = findFinding(report, "02_device_identity_naming", "source_FCSwitchDevice");
  assert.equal(fcIdNaming.verdict, "pass");
  assert.deepEqual(fcIdNaming.observed.advisories, []);

  const fcMfg = findFinding(report, "03_manufacturer_property", "source_FCSwitchDevice");
  assert.equal(fcMfg.verdict, "fail");
  assert.deepEqual(fcMfg.observed.issues, ["not_groupable"]);

  const fcQueryMfg = findFinding(report, "07_query_group_manufacturer", "source_FCSwitchDevice");
  assert.equal(fcQueryMfg.verdict, "fail");
  assert.deepEqual(fcQueryMfg.observed.issues, ["not_groupable"]);

  assert.equal(report.blocking, true);

  // Also check CLI with migrated contract
  const wasmFile = join(cwd, "fc-renamed.wasm");
  const contractFile = join(cwd, "fc-migrated.contract.json");
  await Promise.all([
    writeFile(wasmFile, renamedWasm),
    writeFile(contractFile, JSON.stringify(migratedContract)),
  ]);
  const cliRes = spawnSync(
    cli,
    ["lint", wasmFile, "--contract", contractFile, "--json"],
    { cwd, encoding: "utf8", timeout: 10_000 },
  );
  assert.ifError(cliRes.error);
  assert.equal(cliRes.status, 1, cliRes.stderr);
  assert.equal(JSON.parse(cliRes.stdout).blocking, true);
});

test("jointly reversed A/Z keys stay pass under legacy ic.contract.json parity but fail 05_endpoint_binding", async () => {
  const reversedMetadata = reverseAzKeys(buildFiveFamilyTeloraMetadata(), "network_device");
  const reversedWasm = asWasm(reversedMetadata);

  const legacyRes = await lintTeloraWasm(reversedWasm, legacyContractText);
  assert.equal(legacyRes.ok, true, JSON.stringify(legacyRes.diagnostics));
  const legacyParity = findFinding(
    legacyRes.report,
    "network_endpoint_parity",
    "network_device",
  );
  assert.equal(legacyParity.verdict, "pass");

  const symRes = await lintTeloraWasm(reversedWasm, symmetryContractText);
  assert.equal(symRes.ok, true, JSON.stringify(symRes.diagnostics));
  const epFinding = findFinding(
    symRes.report,
    "05_endpoint_binding",
    "network_device",
  );
  assert.equal(epFinding.verdict, "fail");
  assert.deepEqual(epFinding.observed.issues, [
    "a_hub_field_mismatch",
    "z_hub_field_mismatch",
  ]);
  assertEvidenceResolves(symRes.report, reversedMetadata, symmetryContract);
});

test("digest-scoped replay on local IC Wasm artifact", {
  skip: icWasmPath ? false : "set ONTOLENS_IC_WASM to an explicit artifact path",
}, async () => {
  const wasm = await readFile(icWasmPath);
  const inv = await inventoryFromWasmBytes(wasm);
  assert.equal(inv.schema, INVENTORY_SCHEMA);
  const { sha256 } = inv.source;
  const missingAttached = icMissingAttachedByDigest.get(sha256);
  assert.ok(missingAttached, `No IC replay expectations recorded for SHA-256 ${sha256}`);
  assert.deepEqual(inv.population, [...FIVE_DEVICE_FAMILIES].sort());

  // Verify real IC inventory fixes: network_device has no false ambiguous roles and preserves Peer+Downstream links
  assert.equal(inv.families.network_device.endpoints.a_role.value, "a_device");
  assert.equal(inv.families.network_device.endpoints.z_role.value, "z_device");
  assert.equal(inv.families.network_device.endpoints.a_hub_field.value, "a_ne_res_id");
  assert.equal(inv.families.network_device.endpoints.z_hub_field.value, "z_ne_res_id");
  assert.deepEqual(
    inv.families.network_device.endpoints.link_direction.links.map((l) => [l.id, l.direction]),
    [
      ["physical_link_downstream_device", "Directed"],
      ["physical_link_peer_device", "Undirected"],
    ],
  );
  assert.equal(inv.summary.advisory_naming_drift_count, 9);
  assert.deepEqual(
    inv.classifications
      .filter((c) => c.category === "capability_failure")
      .map((c) => [c.family, c.code]),
    [
      ["pon_device", "missing_groupable"],
      ["server_device", "identity_not_filterable"],
      ["source_FCSwitchDevice", "missing_groupable"],
    ],
  );

  // Verify lint findings against real IC Wasm
  const res = await lintTeloraWasm(wasm, symmetryContractText);
  assert.equal(res.ok, true, JSON.stringify(res.diagnostics));
  const { report } = res;
  assert.equal(report.source.sha256, sha256);
  assert.equal(report.blocking, true);

  // All 5 device families and port pass endpoint_binding (including reversed orientations on 4 devices + port)
  for (const family of FIVE_DEVICE_FAMILIES) {
    const ep = findFinding(report, "05_endpoint_binding", family);
    assert.equal(ep.verdict, "pass", `IC ${family} 05_endpoint_binding: ${JSON.stringify(ep.observed)}`);
  }
  assert.equal(findFinding(report, "port_endpoint_binding", "port").verdict, "pass");
  assert.equal(findFinding(report, "network_peer_direction", "network_device").verdict, "pass");
  assert.equal(findFinding(report, "network_downstream_direction", "network_device").verdict, "pass");

  for (const [subject, relation] of [
    ["network_device", "physical_link_attached_device"],
    ["pon_device", "pon_device_attached_link"],
    ["server_device", "physical_link_attached_server"],
    ["source_FCSwitchDevice", "fc_switch_attached_link"],
    ["storage_device", "storage_device_attached_link"],
    ["port", "network_port_attached_link"],
  ]) {
    const inventoryEntry = subject === "port" ? inv.endpoint_controls.port : inv.families[subject];
    const cell = inventoryEntry.endpoints.attached_relation;
    const isMissing = missingAttached.includes(subject);
    if (isMissing) {
      assert.equal(cell.status, "unresolved", subject);
      assert.equal(cell.reason, "missing_relation", subject);
    } else {
      assert.equal(cell.status, "resolved", subject);
      assert.equal(cell.value, relation, subject);
    }

    const rules = subject === "port"
      ? ["port_attached_equivalence", "port_query_incident_links"]
      : ["06_attached_equivalence", "08_query_incident_links"];
    for (const rule of rules) {
      const { verdict, observed } = findFinding(report, rule, subject);
      assert.equal(verdict, isMissing ? "fail" : "pass", `${sha256} ${subject}/${rule}`);
      assert.deepEqual(observed.issues, isMissing ? ["attached_relation_absent"] : []);
    }
  }

  // Identity & manufacturer capability verdicts on real IC
  assert.equal(findFinding(report, "01_device_identity", "network_device").verdict, "pass");
  assert.equal(findFinding(report, "01_device_identity", "pon_device").verdict, "pass");
  assert.equal(findFinding(report, "01_device_identity", "storage_device").verdict, "pass");
  const icFcId = findFinding(report, "01_device_identity", "source_FCSwitchDevice");
  assert.equal(icFcId.verdict, "pass");
  assert.deepEqual(icFcId.observed.advisories, ["noncanonical_local_name"]);
  const icServerId = findFinding(report, "01_device_identity", "server_device");
  assert.equal(icServerId.verdict, "fail");
  assert.deepEqual(icServerId.observed.issues, ["filter_not_filterable"]);

  for (const family of ["network_device", "server_device", "storage_device"]) {
    assert.equal(findFinding(report, "03_manufacturer_property", family).verdict, "pass");
    assert.equal(findFinding(report, "07_query_group_manufacturer", family).verdict, "pass");
  }
  for (const family of ["pon_device", "source_FCSwitchDevice"]) {
    const mfg = findFinding(report, "03_manufacturer_property", family);
    assert.equal(mfg.verdict, "fail");
    assert.deepEqual(mfg.observed.issues, ["not_groupable"]);
  }

  // Live in-memory mutations against real IC metadata
  const extracted = extractTeloraSection(wasm);
  const icMetadata = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(extracted.sectionBytes));
  assertEvidenceResolves(report, icMetadata, symmetryContract);

  assert.equal(findFinding(report, "02_device_identity_naming", "server_device").verdict, "pass");
  // Mutate each business obligation independently, leaving direction enums unchanged.
  async function mutateCapabilities(change) {
    const copy = structuredClone(icMetadata);
    change(copy.entries["ontology.knowledge"].data.instructions.find(([tag]) => tag === "capabilities")[1]);
    const outcome = await lintTeloraWasm(asWasm(copy), symmetryContractText);
    assert.equal(outcome.ok, true, JSON.stringify(outcome.diagnostics));
    assertEvidenceResolves(outcome.report, copy, symmetryContract);
    return (rule) => findFinding(outcome.report, rule, "network_device");
  }
  const swapped = await mutateCapabilities(({ links }) => {
    const link = links.find(item => item.id === "physical_link_downstream_device");
    [link.a_relation, link.z_relation] = [link.z_relation, link.a_relation];
  });
  assert.deepEqual(swapped("network_downstream_direction").observed.issues,
    ["link_a_relation_mismatch", "link_z_relation_mismatch"]);
  const guard = await mutateCapabilities(({ links }) => {
    links.find(item => item.id === "physical_link_downstream_device").guard.input.Text = "bidirectional";
  });
  assert.deepEqual(guard("network_downstream_direction").observed.issues, ["link_guard_mismatch"]);
  const incomplete = await mutateCapabilities(({ relations }) => {
    const edge = relations.find(item => item.id === "physical_link_attached_device");
    edge.key = edge.key.inputs[0];
  });
  for (const rule of ["06_attached_equivalence", "08_query_incident_links"]) {
    assert.equal(incomplete(rule).verdict, "fail");
    assert.ok(incomplete(rule).observed.issues.includes("branch_set_mismatch"));
  }

  // Mutation 1: Jointly reverse A/Z keys on real IC network_device -> legacy parity passes, 05_endpoint_binding fails
  const reversedIcWasm = asWasm(reverseAzKeys(icMetadata, "network_device"));
  const legacyRev = await lintTeloraWasm(reversedIcWasm, legacyContractText);
  assert.equal(findFinding(legacyRev.report, "network_endpoint_parity", "network_device").verdict, "pass");
  const symRev = await lintTeloraWasm(reversedIcWasm, symmetryContractText);
  const revEp = findFinding(symRev.report, "05_endpoint_binding", "network_device");
  assert.equal(revEp.verdict, "fail");
  assert.deepEqual(revEp.observed.issues, ["a_hub_field_mismatch", "z_hub_field_mismatch"]);

  // Mutation 2: Apply FC producer rename on real IC -> naming drift clears while manufacturer not_groupable persists
  const renamedIcWasm = asWasm(applyFcProducerRename(icMetadata));
  const migratedContract = structuredClone(symmetryContract);
  migratedContract.roles
    .find((r) => r.id === "device_families")
    .bindings.find((b) => b.dataset === "source_FCSwitchDevice").identity.field = "id";
  const renamedRes = await lintTeloraWasm(renamedIcWasm, JSON.stringify(migratedContract));
  assert.equal(findFinding(renamedRes.report, "02_device_identity_naming", "source_FCSwitchDevice").verdict, "pass");
  assert.deepEqual(
    findFinding(renamedRes.report, "03_manufacturer_property", "source_FCSwitchDevice").observed.issues,
    ["not_groupable"],
  );
});
