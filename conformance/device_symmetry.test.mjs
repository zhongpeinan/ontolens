import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readFile } from "node:fs/promises";
import test from "node:test";
import { fileURLToPath } from "node:url";
import {
  buildFiveFamilyModelIr,
  FIVE_DEVICE_FAMILIES,
  reverseAzKeys,
} from "../host/device_symmetry_fixture.mjs";

const root = fileURLToPath(new URL("../", import.meta.url));
const symmetryContract = JSON.parse(
  await readFile(new URL("../examples/ic-device-symmetry.contract.json", import.meta.url), "utf8"),
);
const legacyContract = JSON.parse(
  await readFile(new URL("../examples/ic.contract.json", import.meta.url), "utf8"),
);

function verifyBothTargets(model, contract) {
  const args = ["ONTOLENS_FIXTURE", "verify", JSON.stringify(model), JSON.stringify(contract)];
  const run = (target) =>
    JSON.parse(
      execFileSync("moon", ["run", "--target", target, "conformance", "--", ...args], {
        cwd: root,
        encoding: "utf8",
      }),
    );
  const js = run("js");
  const wasm = run("wasm");
  assert.deepEqual(wasm, js);
  assert.equal(js.ok, true, JSON.stringify(js));
  return js;
}

function findFinding(report, rule, subjectId) {
  return report.findings.find(
    (f) => f.rule === rule && f.subject?.[0] === "dataset" && f.subject?.[1] === subjectId,
  );
}

test("JS and Wasm conformance agree on five-family baseline Model IR", () => {
  const model = buildFiveFamilyModelIr();
  const report = verifyBothTargets(model, symmetryContract);
  assert.equal(report.blocking, true);

  for (const family of ["network_device", "pon_device", "server_device", "storage_device"]) {
    for (const ruleId of [
      "01_device_identity",
      "03_manufacturer_property",
      "05_endpoint_binding",
      "06_attached_equivalence",
      "07_query_group_manufacturer",
      "08_query_incident_links",
    ]) {
      assert.equal(findFinding(report, ruleId, family).verdict, "pass", `${family}/${ruleId}`);
    }
  }

  assert.equal(findFinding(report, "01_device_identity", "source_FCSwitchDevice").verdict, "pass");
  assert.deepEqual(
    findFinding(report, "01_device_identity", "source_FCSwitchDevice").observed.advisories,
    ["noncanonical_local_name"],
  );
  assert.equal(
    findFinding(report, "02_device_identity_naming", "source_FCSwitchDevice").verdict,
    "fail",
  );
  assert.equal(
    findFinding(report, "02_device_identity_naming", "source_FCSwitchDevice").required,
    false,
  );
  assert.deepEqual(
    findFinding(report, "03_manufacturer_property", "source_FCSwitchDevice").observed.issues,
    ["not_groupable"],
  );
  assert.deepEqual(
    findFinding(report, "07_query_group_manufacturer", "source_FCSwitchDevice").observed.issues,
    ["not_groupable"],
  );
  assert.equal(
    findFinding(report, "07_query_group_manufacturer", "source_FCSwitchDevice").observed.evidence_kind,
    "static",
  );

  assert.equal(findFinding(report, "01_device_identity", "port").verdict, "not_applicable");
  assert.equal(findFinding(report, "port_endpoint_binding", "port").verdict, "pass");
  assert.equal(findFinding(report, "port_attached_equivalence", "port").verdict, "pass");
  assert.equal(findFinding(report, "port_query_incident_links", "port").verdict, "pass");
  assert.equal(findFinding(report, "network_peer_direction", "network_device").verdict, "pass");
  assert.equal(findFinding(report, "network_downstream_direction", "network_device").verdict, "pass");
});

test("JS and Wasm agree on shared operator defect across all five families", () => {
  const model = buildFiveFamilyModelIr();
  for (const ds of model.datasets.items) {
    if (!FIVE_DEVICE_FAMILIES.includes(ds.id[1])) continue;
    const mfgDim = ds.dimensions.items.find(
      (d) =>
        d.id[2] === "manufacturer" ||
        d.id[2] === "device_manufacturer" ||
        d.id[2] === "server_manufacturer",
    );
    mfgDim.operators.value = ["Eq"];
  }

  const report = verifyBothTargets(model, symmetryContract);
  assert.equal(report.blocking, true);
  for (const family of FIVE_DEVICE_FAMILIES) {
    const prop = findFinding(report, "03_manufacturer_property", family);
    assert.equal(prop.verdict, "fail");
    assert.ok(prop.observed.issues.includes("missing_operators"), `${family} missing_operators`);
    assert.deepEqual(prop.observed.missing_operators, [
      "Contains",
      "EndsWith",
      "Ne",
      "NotContains",
      "StartsWith",
    ]);

    const qs = findFinding(report, "07_query_group_manufacturer", family);
    assert.equal(qs.verdict, "fail");
    assert.ok(qs.observed.issues.includes("missing_operators"), `${family} qs missing_operators`);
  }
});

test("JS and Wasm separate FC broken identity reference from raw_id naming drift", () => {
  const brokenSubjectModel = buildFiveFamilyModelIr();
  const fcDs = brokenSubjectModel.datasets.items.find((d) => d.id[1] === "source_FCSwitchDevice");
  fcDs.subjects.value[0].field = ["field", "source_FCSwitchDevice", "raw_manufacturer"];
  const fcARel = brokenSubjectModel.relations.items.find(
    (r) => r.id[1] === "source_FCSwitchDevice_EnterprisePhysicalLink_a",
  );
  fcARel.key.value.from = ["field", "source_FCSwitchDevice", "raw_manufacturer"];

  const report = verifyBothTargets(brokenSubjectModel, symmetryContract);
  const fcId = findFinding(report, "01_device_identity", "source_FCSwitchDevice");
  assert.equal(fcId.verdict, "fail");
  assert.deepEqual(fcId.observed.advisories, ["noncanonical_local_name"]);
  assert.deepEqual(fcId.observed.issues, ["subject_field_mismatch"]);

  const fcEp = findFinding(report, "05_endpoint_binding", "source_FCSwitchDevice");
  assert.equal(fcEp.verdict, "fail");
  assert.ok(fcEp.observed.issues.includes("a_participant_field_mismatch"));

  const fcQs = findFinding(report, "08_query_incident_links", "source_FCSwitchDevice");
  assert.equal(fcQs.verdict, "fail");
  assert.ok(fcQs.observed.issues.includes("a_identity_field_mismatch"));
});

test("JS and Wasm catch jointly reversed A/Z keys on network_device while legacy az_parity stays pass", () => {
  const reversed = reverseAzKeys(buildFiveFamilyModelIr(), "network_device");

  const legacyReport = verifyBothTargets(reversed, legacyContract);
  assert.equal(
    findFinding(legacyReport, "network_endpoint_parity", "network_device").verdict,
    "pass",
  );

  const symReport = verifyBothTargets(reversed, symmetryContract);
  const ep = findFinding(symReport, "05_endpoint_binding", "network_device");
  assert.equal(ep.verdict, "fail");
  assert.deepEqual(ep.observed.issues, ["a_hub_field_mismatch", "z_hub_field_mismatch"]);
});

test("JS and Wasm agree on attached_equivalence and direction mutations", () => {
  // 1. Missing Z branch in physical_link_attached_device
  const missingZ = buildFiveFamilyModelIr();
  const netAttMissing = missingZ.relations.items.find(
    (r) => r.id[1] === "physical_link_attached_device",
  );
  netAttMissing.key.value.inputs = [netAttMissing.key.value.inputs[0]];
  const missingReport = verifyBothTargets(missingZ, symmetryContract);
  const attMissing = findFinding(missingReport, "06_attached_equivalence", "network_device");
  assert.equal(attMissing.verdict, "fail");
  assert.equal(attMissing.observed.branch_set_equal, false);
  assert.ok(attMissing.observed.issues.includes("branch_set_mismatch"));
  assert.equal(attMissing.observed.missing_branches.length, 1);
  const incidentMissing = findFinding(missingReport, "08_query_incident_links", "network_device");
  assert.equal(incidentMissing.verdict, "fail");
  assert.equal(incidentMissing.observed.valid, false);
  assert.deepEqual(incidentMissing.observed.issues, ["branch_set_mismatch"]);

  // 2. Duplicate branch when forbid_duplicate_branches: true
  const dupBranch = buildFiveFamilyModelIr();
  const netAttDup = dupBranch.relations.items.find(
    (r) => r.id[1] === "physical_link_attached_device",
  );
  netAttDup.key.value.inputs.push(structuredClone(netAttDup.key.value.inputs[0]));
  const dupReport = verifyBothTargets(dupBranch, symmetryContract);
  const attDup = findFinding(dupReport, "06_attached_equivalence", "network_device");
  assert.equal(attDup.verdict, "fail");
  assert.ok(attDup.observed.issues.includes("duplicate_branches"));
  assert.equal(attDup.observed.duplicate_branches.length, 1);

  // 3. Opaque key/guard produces unknown with partial coverage
  const opaqueModel = buildFiveFamilyModelIr();
  const netAttOpaque = opaqueModel.relations.items.find(
    (r) => r.id[1] === "physical_link_attached_device",
  );
  netAttOpaque.key.value = { op: "opaque", profile: "test/ext", raw: "custom_or" };
  netAttOpaque.guard.value = { op: "opaque", profile: "test/ext", raw: "custom_guard" };
  const opaqueReport = verifyBothTargets(opaqueModel, symmetryContract);
  const attOpaque = findFinding(opaqueReport, "06_attached_equivalence", "network_device");
  assert.equal(attOpaque.verdict, "unknown");
  assert.equal(attOpaque.coverage, "partial");

  // 4. Directed link reversal fails with directed_traversal_not_reversible
  const directedPort = buildFiveFamilyModelIr();
  const portLink = directedPort.links.items.find((l) => l.id[1] === "port_physical_link");
  portLink.direction.value = "a_to_z";
  const directedContract = structuredClone(symmetryContract);
  directedContract.roles
    .find((r) => r.id === "port_endpoint_control")
    .bindings.find((b) => b.dataset === "port").endpoints.link_id = "port_physical_link";
  const dirReport = verifyBothTargets(directedPort, directedContract);
  const portEp = findFinding(dirReport, "port_endpoint_binding", "port");
  assert.equal(portEp.verdict, "fail");
  assert.ok(portEp.observed.issues.includes("directed_traversal_not_reversible"));
  const portAtt = findFinding(dirReport, "port_attached_equivalence", "port");
  assert.equal(portAtt.verdict, "fail");
  assert.ok(portAtt.observed.issues.includes("directed_traversal_not_reversible"));
});

test("JS and Wasm check Link relation references and selection guards independently of direction", () => {
  const model = buildFiveFamilyModelIr();
  const peer = model.links.items.find((l) => l.id[1] === "physical_link_peer_device");
  [peer.a_relation.value, peer.z_relation.value] = [peer.z_relation.value, peer.a_relation.value];
  const downstream = model.links.items.find((l) => l.id[1] === "physical_link_downstream_device");
  downstream.guard.value.input.value = "bidirectional";

  const report = verifyBothTargets(model, symmetryContract);
  const peerFinding = findFinding(report, "network_peer_direction", "network_device");
  assert.equal(peerFinding.verdict, "fail");
  assert.deepEqual(peerFinding.observed.issues, ["link_a_relation_mismatch", "link_z_relation_mismatch"]);

  const downstreamFinding = findFinding(report, "network_downstream_direction", "network_device");
  assert.equal(downstreamFinding.verdict, "fail");
  assert.deepEqual(downstreamFinding.observed.issues, ["link_guard_mismatch"]);
});

test("JS and Wasm agree on query_substitution failures", () => {
  const model = buildFiveFamilyModelIr();
  const netDs = model.datasets.items.find((d) => d.id[1] === "network_device");
  netDs.dimensions.items.find((d) => d.id[2] === "device_manufacturer").groupable.value = false;
  model.relations.items = model.relations.items.filter(
    (r) => r.id[1] !== "physical_link_attached_device",
  );

  const report = verifyBothTargets(model, symmetryContract);
  const qg = findFinding(report, "07_query_group_manufacturer", "network_device");
  assert.equal(qg.verdict, "fail");
  assert.equal(qg.observed.evidence_kind, "static");
  assert.equal(qg.observed.valid, false);
  assert.deepEqual(qg.observed.issues, ["not_groupable"]);

  const qi = findFinding(report, "08_query_incident_links", "network_device");
  assert.equal(qi.verdict, "fail");
  assert.equal(qi.observed.evidence_kind, "static");
  assert.equal(qi.observed.valid, false);
  assert.deepEqual(qi.observed.issues, ["attached_relation_absent"]);
});

test("reordering Model IR listings and Contract roles/bindings/rules leaves findings invariant", () => {
  const baselineModel = buildFiveFamilyModelIr();
  const baselineReport = verifyBothTargets(baselineModel, symmetryContract);

  // 1. Reordering Model IR listings leaves findings byte-for-byte identical (including evidence)
  const reorderedModel = structuredClone(baselineModel);
  reorderedModel.datasets.items.reverse();
  for (const ds of reorderedModel.datasets.items) {
    ds.fields.items.reverse();
    ds.dimensions.items.reverse();
  }
  reorderedModel.relations.items.reverse();
  reorderedModel.links.items.reverse();

  const reorderedModelReport = verifyBothTargets(reorderedModel, symmetryContract);
  assert.deepEqual(reorderedModelReport.findings, baselineReport.findings);
  assert.equal(reorderedModelReport.blocking, baselineReport.blocking);

  // 2. Reordering both Model IR and Contract roles/required_subjects/bindings/rules preserves
  // exact finding ordering, verdicts, expected/observed, coverage, and model evidence,
  // while contract evidence pointers track the new contract array indices.
  const reorderedContract = structuredClone(symmetryContract);
  reorderedContract.roles.reverse();
  for (const role of reorderedContract.roles) {
    role.required_subjects.reverse();
    role.bindings.reverse();
    for (const binding of role.bindings) {
      if (Array.isArray(binding.properties)) {
        binding.properties.reverse();
      }
    }
  }
  reorderedContract.rules.reverse();

  const reorderedBothReport = verifyBothTargets(reorderedModel, reorderedContract);
  const stripContractEvidencePaths = (findings) =>
    findings.map(({ evidence, ...rest }) => ({
      ...rest,
      modelEvidence: evidence.filter((e) => e.source === "model"),
      contractEvidenceCount: evidence.filter((e) => e.source === "contract").length,
    }));
  assert.deepEqual(
    stripContractEvidencePaths(reorderedBothReport.findings),
    stripContractEvidencePaths(baselineReport.findings),
  );
  assert.equal(reorderedBothReport.blocking, baselineReport.blocking);
});

test("controlled relabeled metamorphic execution (evidence_kind: execution) commutes across S_2 x S_5 and catches A/Z reversal", () => {
  // Build a repaired Model IR where source_FCSwitchDevice manufacturer is groupable=true
  // so static query substitution passes across all 5 families before execution.
  const repairedIr = buildFiveFamilyModelIr();
  const fcDs = repairedIr.datasets.items.find((d) => d.id[1] === "source_FCSwitchDevice");
  fcDs.dimensions.items.find((d) => d.id[2] === "manufacturer").groupable.value = true;
  const staticRepaired = verifyBothTargets(repairedIr, symmetryContract);
  for (const family of FIVE_DEVICE_FAMILIES) {
    assert.equal(
      findFinding(staticRepaired, "07_query_group_manufacturer", family).verdict,
      "pass",
    );
    assert.equal(
      findFinding(staticRepaired, "08_query_incident_links", family).verdict,
      "pass",
    );
  }

  // Known bijection phi: canonical device index k (0..2) <-> family-local ID & rows
  const canonicalDevices = [
    { key: "k0", manufacturer: "VendorA" },
    { key: "k1", manufacturer: "VendorB" },
    { key: "k2", manufacturer: "VendorA" },
  ];
  const canonicalLinks = [
    { linkId: "L1", a: "k0", z: "k1" },
    { linkId: "L2", a: "k1", z: "k2" },
  ];

  const phiId = (family, k) => `${family}:${k}`;
  const invPhiId = (localId) => localId.split(":")[1];

  function buildControlledRowStore(irDoc, { swapLinkEndpoints = false } = {}) {
    const devRole = symmetryContract.roles.find((r) => r.id === "device_families");
    const tables = {};
    const irDsMap = new Map(irDoc.datasets.items.map((d) => [d.id[1], d]));
    const irRelMap = new Map(irDoc.relations.items.map((r) => [r.id[1], r]));

    for (const family of FIVE_DEVICE_FAMILIES) {
      const binding = devRole.bindings.find((b) => b.dataset === family);
      const idField = binding.identity.field;
      const mfgProp = binding.properties.find((p) => p.role === "manufacturer");
      const dsIr = irDsMap.get(family);
      const dimIr = dsIr.dimensions.items.find((d) => d.id[2] === mfgProp.dimension);

      const deviceRows = canonicalDevices.map((c) => ({
        [idField]: phiId(family, c.key),
        [mfgProp.field]: c.manufacturer,
      }));

      const aRel = irRelMap.get(binding.endpoints.a_relation);
      const zRel = irRelMap.get(binding.endpoints.z_relation);
      const aHubField =
        aRel.key.value.from[1] === "physical_link" ? aRel.key.value.from[2] : aRel.key.value.to[2];
      const zHubField =
        zRel.key.value.from[1] === "physical_link" ? zRel.key.value.from[2] : zRel.key.value.to[2];

      const linkRows = canonicalLinks.map((lnk) => ({
        id: `${family}:${lnk.linkId}`,
        [swapLinkEndpoints ? "z_ne_res_id" : "a_ne_res_id"]: phiId(family, lnk.a),
        [swapLinkEndpoints ? "a_ne_res_id" : "z_ne_res_id"]: phiId(family, lnk.z),
      }));

      tables[family] = {
        binding,
        idField,
        mfgDim: dimIr,
        deviceRows,
        linkRows,
        aHubField,
        zHubField,
      };
    }
    return tables;
  }

  function execGroupByManufacturer(store, family) {
    const entry = store[family];
    if (entry.mfgDim.groupable.value !== true) {
      return {
        evidence_kind: "execution",
        ok: false,
        error: "not_groupable",
        family,
      };
    }
    const counts = new Map();
    for (const row of entry.deviceRows) {
      const key = row[entry.binding.properties.find((p) => p.role === "manufacturer").field];
      counts.set(key, (counts.get(key) ?? 0) + 1);
    }
    const rows = [...counts.entries()]
      .sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0))
      .map(([manufacturer, count]) => ({ manufacturer, count }));
    return {
      evidence_kind: "execution",
      ok: true,
      family,
      rows,
    };
  }

  function execIncidentLinks(store, family, { swapRoles = false } = {}) {
    const entry = store[family];
    const aField = swapRoles ? entry.zHubField : entry.aHubField;
    const zField = swapRoles ? entry.aHubField : entry.zHubField;

    const results = entry.deviceRows
      .map((dev) => {
        const devId = dev[entry.idField];
        const aLinks = entry.linkRows
          .filter((l) => l[aField] === devId)
          .map((l) => l.id.split(":")[1])
          .sort();
        const zLinks = entry.linkRows
          .filter((l) => l[zField] === devId)
          .map((l) => l.id.split(":")[1])
          .sort();
        const attached = [...new Set([...aLinks, ...zLinks])].sort();
        return {
          device_key: invPhiId(devId),
          a_links: aLinks,
          z_links: zLinks,
          attached_links: attached,
        };
      })
      .sort((x, y) => (x.device_key < y.device_key ? -1 : x.device_key > y.device_key ? 1 : 0));

    return {
      evidence_kind: "execution",
      ok: true,
      family,
      results,
    };
  }

  const swapIncidentResult = (execRes) => ({
    ...execRes,
    results: execRes.results.map((r) => ({
      device_key: r.device_key,
      a_links: r.z_links,
      z_links: r.a_links,
      attached_links: r.attached_links,
    })),
  });

  const repairedStore = buildControlledRowStore(repairedIr);
  const referenceGroup = execGroupByManufacturer(repairedStore, "network_device");
  const referenceLinks = execIncidentLinks(repairedStore, "network_device");
  assert.equal(referenceGroup.evidence_kind, "execution");
  assert.equal(referenceLinks.evidence_kind, "execution");
  assert.deepEqual(referenceGroup.rows, [
    { manufacturer: "VendorA", count: 2 },
    { manufacturer: "VendorB", count: 1 },
  ]);

  // 1. S_5 permutation equivalence under phi for both query templates
  for (const family of FIVE_DEVICE_FAMILIES) {
    const g = execGroupByManufacturer(repairedStore, family);
    assert.equal(g.evidence_kind, "execution");
    assert.equal(g.ok, true);
    assert.deepEqual(g.rows, referenceGroup.rows);

    const inc = execIncidentLinks(repairedStore, family);
    assert.equal(inc.evidence_kind, "execution");
    assert.deepEqual(inc.results, referenceLinks.results);
  }

  // 2. S_2 x S_5 commutation: tau(exec(Q_pi(d))) == pi(exec(Q_tau(d)))
  const tauStore = buildControlledRowStore(repairedIr, { swapLinkEndpoints: true });
  const baselineTau = execIncidentLinks(tauStore, "network_device");
  for (const family of FIVE_DEVICE_FAMILIES) {
    const piThenTau = swapIncidentResult(execIncidentLinks(repairedStore, family));
    const tauThenPi = execIncidentLinks(repairedStore, family, { swapRoles: true });
    assert.deepEqual(piThenTau.results, tauThenPi.results);
    assert.deepEqual(tauThenPi.results, baselineTau.results);
  }

  // 3. Unaligned population test: differing row counts across families preserve normalized schema
  const unalignedStore = buildControlledRowStore(repairedIr);
  unalignedStore.pon_device.deviceRows.push({ id: "pon_device:k3", raw_manufacturer: "VendorC" });
  const ponUnaligned = execGroupByManufacturer(unalignedStore, "pon_device");
  assert.equal(ponUnaligned.evidence_kind, "execution");
  assert.equal(ponUnaligned.ok, true);
  assert.deepEqual(
    Object.keys(ponUnaligned.rows[0]),
    Object.keys(referenceGroup.rows[0]),
  );
  assert.notDeepEqual(ponUnaligned.rows, referenceGroup.rows);

  // 4. Execution divergence on baseline (FC groupable=false) and reversed A/Z keys
  const baselineIr = buildFiveFamilyModelIr();
  const baselineStore = buildControlledRowStore(baselineIr);
  const fcBlockedExec = execGroupByManufacturer(baselineStore, "source_FCSwitchDevice");
  assert.equal(fcBlockedExec.evidence_kind, "execution");
  assert.equal(fcBlockedExec.ok, false);
  assert.equal(fcBlockedExec.error, "not_groupable");

  const reversedIr = reverseAzKeys(repairedIr, "network_device");
  const reversedStore = buildControlledRowStore(reversedIr);
  const reversedExec = execIncidentLinks(reversedStore, "network_device");
  assert.equal(reversedExec.evidence_kind, "execution");
  assert.notDeepEqual(reversedExec.results, referenceLinks.results);
});
