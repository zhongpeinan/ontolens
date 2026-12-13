import crypto from "node:crypto";
import fs from "node:fs/promises";
import { realpathSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { buildTestWasm } from "../host/telora_fixture.mjs";
import { extractTeloraSection, TELORA_SECTION_NAME } from "../host/telora_host.mjs";
import {
  buildFiveFamilyTeloraMetadata,
  FIVE_DEVICE_FAMILIES,
} from "../host/device_symmetry_fixture.mjs";

export const INVENTORY_SCHEMA = "ontolens/device-symmetry-inventory/v1";

const FAMILY_ENDPOINT_SPECS = Object.freeze({
  network_device: {
    hub: "physical_link",
    a_role: "a_device",
    z_role: "z_device",
    a_hub_field: "a_ne_res_id",
    z_hub_field: "z_ne_res_id",
  },
  pon_device: {
    hub: "physical_link",
    a_role: "a_pon",
    z_role: "z_pon",
    a_hub_field: "a_ne_res_id",
    z_hub_field: "z_ne_res_id",
  },
  server_device: {
    hub: "physical_link",
    a_role: "a_server",
    z_role: "z_server",
    a_hub_field: "a_ne_res_id",
    z_hub_field: "z_ne_res_id",
  },
  source_FCSwitchDevice: {
    hub: "physical_link",
    a_role: "fc_a_reference",
    z_role: "fc_z_reference",
    a_hub_field: "a_ne_res_id",
    z_hub_field: "z_ne_res_id",
  },
  storage_device: {
    hub: "physical_link",
    a_role: "a_storage",
    z_role: "z_storage",
    a_hub_field: "a_ne_res_id",
    z_hub_field: "z_ne_res_id",
  },
});

const PORT_ENDPOINT_SPEC = Object.freeze({
  hub: "physical_link",
  a_role: "a_port_dn",
  z_role: "z_port_dn",
  a_hub_field: "a_port_dn",
  z_hub_field: "z_port_dn",
});

function compareUtf8(a, b) {
  if (a === b) return 0;
  return a < b ? -1 : 1;
}

function resolved(value, at, extra = {}) {
  return {
    status: "resolved",
    value,
    ...extra,
    at: Array.isArray(at) ? [...at] : [at],
  };
}

function unresolved(reason, at, extra = {}) {
  return {
    status: "unresolved",
    reason,
    value: null,
    ...extra,
    at: Array.isArray(at) ? [...at] : [at],
  };
}

function indexTeloraMetadata(metadata) {
  const knowledge = metadata?.entries?.["ontology.knowledge"];
  const data = knowledge?.data;
  const instructions = data?.instructions;
  if (!Array.isArray(instructions)) {
    throw new Error(
      "invalid telora.build.information: missing entries['ontology.knowledge'].data.instructions",
    );
  }

  const instsPtr = "/entries/ontology.knowledge/data/instructions";
  const datasets = new Map();
  const dimensions = [];
  const relations = [];
  const links = [];
  const directDecls = new Map();
  const altDecls = new Map();

  let capsPtr = null;
  let dimsPtr = null;
  let capRelsPtr = null;
  let linksPtr = null;
  let relsInstPtr = null;

  for (let i = 0; i < instructions.length; i += 1) {
    const inst = instructions[i];
    if (!Array.isArray(inst) || inst.length !== 2) continue;
    const [tag, payload] = inst;
    const ptr = `${instsPtr}/${i}/1`;

    if (tag === "dataset" && payload && typeof payload === "object") {
      datasets.set(payload.id, { record: payload, ptr });
    } else if (tag === "capabilities" && payload && typeof payload === "object") {
      capsPtr = ptr;
      if (Array.isArray(payload.dimensions)) {
        dimsPtr = `${ptr}/dimensions`;
        payload.dimensions.forEach((dim, j) => {
          dimensions.push({ record: dim, ptr: `${dimsPtr}/${j}` });
        });
      }
      if (Array.isArray(payload.relations)) {
        capRelsPtr = `${ptr}/relations`;
        payload.relations.forEach((rel, j) => {
          relations.push({ record: rel, ptr: `${capRelsPtr}/${j}` });
        });
      }
      if (Array.isArray(payload.links)) {
        linksPtr = `${ptr}/links`;
        payload.links.forEach((lnk, j) => {
          links.push({ record: lnk, ptr: `${linksPtr}/${j}` });
        });
      }
    } else if (tag === "relations" && payload && typeof payload === "object") {
      relsInstPtr = ptr;
      if (Array.isArray(payload.relations)) {
        payload.relations.forEach((decl, j) => {
          const declPtr = `${ptr}/relations/${j}`;
          const list = directDecls.get(decl.id) ?? [];
          list.push({ record: decl, ptr: declPtr });
          directDecls.set(decl.id, list);
        });
      }
      if (Array.isArray(payload.alternatives)) {
        payload.alternatives.forEach((alt, j) => {
          const altPtr = `${ptr}/alternatives/${j}`;
          if (alt?.id) {
            altDecls.set(alt.id, { record: alt, ptr: altPtr });
          }
        });
      }
    }
  }

  return {
    revision: data.revision ?? null,
    knowledge_contract: knowledge.knowledge_contract ?? null,
    instsPtr,
    capsPtr,
    dimsPtr,
    capRelsPtr,
    linksPtr,
    relsInstPtr,
    datasets,
    dimensions,
    relations,
    links,
    directDecls,
    altDecls,
  };
}

function findFieldWithPtr(dsEntry, fieldName) {
  const fields = dsEntry?.record?.fields;
  if (!Array.isArray(fields)) return null;
  for (let i = 0; i < fields.length; i += 1) {
    if (fields[i]?.name === fieldName) {
      return { record: fields[i], ptr: `${dsEntry.ptr}/fields/${i}` };
    }
  }
  return null;
}

function selectPrimaryIdentityField(dsEntry) {
  const ds = dsEntry.record;
  if (Array.isArray(ds.subjects)) {
    for (const subj of ds.subjects) {
      if (subj && typeof subj === "object" && typeof subj.field === "string") {
        const found = findFieldWithPtr(dsEntry, subj.field);
        if (found) return found;
      }
    }
  }
  if (Array.isArray(ds.grain) && ds.grain.length === 1 && typeof ds.grain[0] === "string") {
    const found = findFieldWithPtr(dsEntry, ds.grain[0]);
    if (found) return found;
  }
  const fields = Array.isArray(ds.fields) ? ds.fields : [];
  for (let i = 0; i < fields.length; i += 1) {
    const f = fields[i];
    if (f?.key === true || f?.roles?.includes?.("Key") || f?.name === "id" || f?.name === "raw_id") {
      return { record: f, ptr: `${dsEntry.ptr}/fields/${i}` };
    }
  }
  return null;
}

function inspectIdentity(index, datasetId) {
  const dsEntry = index.datasets.get(datasetId);
  if (!dsEntry) {
    const fallbackPtr = index.instsPtr;
    return {
      field: unresolved("missing_dataset", fallbackPtr),
      column: unresolved("missing_dataset", fallbackPtr),
      logical_type: unresolved("missing_dataset", fallbackPtr),
      nullable: unresolved("missing_dataset", fallbackPtr),
      key_flag: unresolved("missing_dataset", fallbackPtr),
      grain_arity: unresolved("missing_dataset", fallbackPtr),
      subject_anchor: unresolved("missing_dataset", fallbackPtr),
      filter_dimension: unresolved("missing_dataset", fallbackPtr),
    };
  }

  const ds = dsEntry.record;
  const dsPtr = dsEntry.ptr;
  const idFieldEntry = selectPrimaryIdentityField(dsEntry);

  const grain_arity = Array.isArray(ds.grain)
    ? resolved(ds.grain.length, `${dsPtr}/grain`, { grain: [...ds.grain] })
    : unresolved("omitted", dsPtr);

  const subject_anchor = Array.isArray(ds.subjects)
    ? resolved(
        ds.subjects.map((s) =>
          typeof s === "string"
            ? { entity: s, field: null }
            : { entity: s.entity, field: s.field ?? null },
        ),
        `${dsPtr}/subjects`,
      )
    : unresolved("omitted", dsPtr);

  let fieldCell;
  let columnCell;
  let logicalTypeCell;
  let nullableCell;
  let keyFlagCell;

  if (!idFieldEntry) {
    const missingPtr = Array.isArray(ds.fields) ? `${dsPtr}/fields` : dsPtr;
    fieldCell = unresolved("missing_field", missingPtr);
    columnCell = unresolved("missing_field", missingPtr);
    logicalTypeCell = unresolved("missing_field", missingPtr);
    nullableCell = unresolved("missing_field", missingPtr);
    keyFlagCell = unresolved("missing_field", missingPtr);
  } else {
    const { record: f, ptr: fPtr } = idFieldEntry;
    fieldCell = resolved(f.name, `${fPtr}/name`);
    columnCell =
      typeof f.column === "string"
        ? resolved(f.column, `${fPtr}/column`)
        : unresolved("omitted", fPtr);
    logicalTypeCell =
      f.type !== undefined
        ? resolved(f.type, `${fPtr}/type`)
        : unresolved("omitted", fPtr);
    nullableCell =
      typeof f.nullable === "boolean"
        ? resolved(f.nullable, `${fPtr}/nullable`)
        : unresolved("omitted", fPtr);
    keyFlagCell =
      typeof f.key === "boolean"
        ? resolved(f.key, `${fPtr}/key`)
        : unresolved("omitted", fPtr);
  }

  const dsDims = index.dimensions.filter((d) => d.record?.dataset === datasetId);
  const idDim =
    dsDims.find((d) => d.record.id === "id") ??
    (idFieldEntry
      ? dsDims.find(
          (d) =>
            d.record.field === idFieldEntry.record.name &&
            d.record.filterable === true,
        )
      : undefined);

  let filter_dimension;
  if (!index.dimsPtr) {
    filter_dimension = unresolved("omitted", index.capsPtr ?? dsPtr);
  } else if (!idDim) {
    filter_dimension = unresolved("missing_dimension", index.dimsPtr);
  } else {
    const d = idDim.record;
    filter_dimension = resolved(
      {
        id: d.id,
        source_field: d.field ?? null,
        filterable: typeof d.filterable === "boolean" ? d.filterable : null,
        output_type: d.output_type ?? null,
        operators: Array.isArray(d.ops) ? [...new Set(d.ops)].sort(compareUtf8) : null,
      },
      idDim.ptr,
    );
  }

  return {
    field: fieldCell,
    column: columnCell,
    logical_type: logicalTypeCell,
    nullable: nullableCell,
    key_flag: keyFlagCell,
    grain_arity,
    subject_anchor,
    filter_dimension,
  };
}

function inspectManufacturer(index, datasetId) {
  const dsEntry = index.datasets.get(datasetId);
  const dsDims = index.dimensions.filter((d) => d.record?.dataset === datasetId);
  const mfgDim =
    dsDims.find((d) => d.record.id === "device_manufacturer") ??
    dsDims.find((d) => d.record.id === "manufacturer") ??
    dsDims.find((d) => d.record.field === "manufacturer") ??
    dsDims.find((d) => typeof d.record.id === "string" && d.record.id.endsWith("_manufacturer"));

  const mfgFieldName = mfgDim?.record?.field ?? "manufacturer";
  const mfgFieldEntry = dsEntry ? findFieldWithPtr(dsEntry, mfgFieldName) : null;

  const fieldCell = mfgDim?.record?.field
    ? resolved(mfgDim.record.field, `${mfgDim.ptr}/field`)
    : mfgFieldEntry
      ? resolved(mfgFieldEntry.record.name, `${mfgFieldEntry.ptr}/name`)
      : unresolved(dsEntry ? "missing_field" : "missing_dataset", dsEntry?.ptr ?? index.instsPtr);

  const columnCell = mfgFieldEntry
    ? typeof mfgFieldEntry.record.column === "string"
      ? resolved(mfgFieldEntry.record.column, `${mfgFieldEntry.ptr}/column`)
      : unresolved("omitted", mfgFieldEntry.ptr)
    : unresolved(dsEntry ? "missing_field" : "missing_dataset", dsEntry?.ptr ?? index.instsPtr);

  if (!mfgDim) {
    const dimPtr = index.dimsPtr ?? index.capsPtr ?? dsEntry?.ptr ?? index.instsPtr;
    const reason = index.dimsPtr ? "missing_dimension" : "omitted";
    return {
      field: fieldCell,
      column: columnCell,
      dimension_alias: unresolved(reason, dimPtr),
      output_type: unresolved(reason, dimPtr),
      groupable: unresolved(reason, dimPtr),
      filterable: unresolved(reason, dimPtr),
      projectable: unresolved(reason, dimPtr),
      operators: unresolved(reason, dimPtr),
    };
  }

  const d = mfgDim.record;
  const dPtr = mfgDim.ptr;
  return {
    field: fieldCell,
    column: columnCell,
    dimension_alias: resolved(d.id, `${dPtr}/id`),
    output_type:
      d.output_type !== undefined
        ? resolved(d.output_type, `${dPtr}/output_type`)
        : unresolved("omitted", dPtr),
    groupable:
      typeof d.groupable === "boolean"
        ? resolved(d.groupable, `${dPtr}/groupable`)
        : unresolved("omitted", dPtr),
    filterable:
      typeof d.filterable === "boolean"
        ? resolved(d.filterable, `${dPtr}/filterable`)
        : unresolved("omitted", dPtr),
    projectable:
      typeof d.projectable === "boolean"
        ? resolved(d.projectable, `${dPtr}/projectable`)
        : unresolved("omitted", dPtr),
    operators: Array.isArray(d.ops)
      ? resolved([...new Set(d.ops)].sort(compareUtf8), `${dPtr}/ops`)
      : unresolved("omitted", dPtr),
  };
}

function extractEqPair(key, fromDs, toDs, hub) {
  if (!key || typeof key !== "object") {
    return { ok: false, reason: "omitted" };
  }
  if (key.op === "eq" && typeof key.from === "string" && typeof key.to === "string") {
    if (fromDs === hub) {
      return { ok: true, hub_field: key.from, participant_field: key.to };
    }
    if (toDs === hub) {
      return { ok: true, hub_field: key.to, participant_field: key.from };
    }
    return { ok: false, reason: "unsupported" };
  }
  if (key.op === "and" && Array.isArray(key.inputs)) {
    const eqPairs = key.inputs
      .map((item) => extractEqPair(item, fromDs, toDs, hub))
      .filter((res) => res.ok);
    if (eqPairs.length === 1) return eqPairs[0];
    if (eqPairs.length > 1) {
      const nonTenant = eqPairs.filter(
        (p) => p.hub_field !== "tenant_id" && p.participant_field !== "tenant_id",
      );
      if (nonTenant.length === 1) return nonTenant[0];
      return { ok: false, reason: "ambiguous" };
    }
    return { ok: false, reason: "opaque_key" };
  }
  return { ok: false, reason: "opaque_key" };
}

function findDirectRoleRelations(index, hub, participant, roleName) {
  const byRelId = new Map();
  for (const relEntry of index.relations) {
    const rel = relEntry.record;
    const isHubFrom = rel.from_dataset === hub && rel.to_dataset === participant;
    const isHubTo = rel.from_dataset === participant && rel.to_dataset === hub;
    if (!isHubFrom && !isHubTo) continue;

    const decls = index.directDecls.get(rel.id) ?? [];
    for (const decl of decls) {
      const d = decl.record;
      const declRole =
        d.from?.dataset === hub
          ? d.from?.role
          : d.to?.dataset === hub
            ? d.to?.role
            : null;
      if (declRole === roleName) {
        const hubSide = d.from?.dataset === hub ? "from" : "to";
        const rolePtr = `${decl.ptr}/${hubSide}/role`;
        const existing = byRelId.get(rel.id);
        if (!existing) {
          byRelId.set(rel.id, {
            relEntry,
            declPtrs: [decl.ptr],
            rolePtrs: [rolePtr],
          });
        } else {
          existing.declPtrs.push(decl.ptr);
          existing.rolePtrs.push(rolePtr);
        }
      }
    }
  }
  return [...byRelId.values()].sort((a, b) =>
    compareUtf8(a.relEntry.record.id, b.relEntry.record.id),
  );
}

function inspectEndpoints(index, participant, spec) {
  const { hub, a_role, z_role } = spec;
  const hubExists = index.datasets.has(hub);
  const missingRelPtr = index.capRelsPtr ?? index.capsPtr ?? index.instsPtr;

  const aMatches = findDirectRoleRelations(index, hub, participant, a_role);
  const zMatches = findDirectRoleRelations(index, hub, participant, z_role);

  const resolveEdgeCell = (matches) => {
    if (matches.length === 1) {
      const [{ relEntry, declPtrs }] = matches;
      return resolved(relEntry.record.id, [relEntry.ptr, ...declPtrs]);
    }
    if (matches.length > 1) {
      return unresolved(
        "ambiguous",
        matches.map((m) => m.relEntry.ptr),
        { candidates: matches.map((m) => m.relEntry.record.id).sort(compareUtf8) },
      );
    }
    return unresolved("missing_relation", missingRelPtr);
  };

  const a_relation = resolveEdgeCell(aMatches);
  const z_relation = resolveEdgeCell(zMatches);

  const aRel = aMatches.length === 1 ? aMatches[0].relEntry : null;
  const zRel = zMatches.length === 1 ? zMatches[0].relEntry : null;

  const aKeyInfo = aRel
    ? extractEqPair(aRel.record.key, aRel.record.from_dataset, aRel.record.to_dataset, hub)
    : null;
  const zKeyInfo = zRel
    ? extractEqPair(zRel.record.key, zRel.record.from_dataset, zRel.record.to_dataset, hub)
    : null;

  const a_hub_field = !aRel
    ? unresolved(a_relation.reason, a_relation.at)
    : aKeyInfo.ok
      ? resolved(aKeyInfo.hub_field, `${aRel.ptr}/key`)
      : unresolved(aKeyInfo.reason, `${aRel.ptr}/key`);

  const z_hub_field = !zRel
    ? unresolved(z_relation.reason, z_relation.at)
    : zKeyInfo.ok
      ? resolved(zKeyInfo.hub_field, `${zRel.ptr}/key`)
      : unresolved(zKeyInfo.reason, `${zRel.ptr}/key`);

  const a_participant_field = !aRel
    ? unresolved(a_relation.reason, a_relation.at)
    : aKeyInfo.ok
      ? resolved(aKeyInfo.participant_field, `${aRel.ptr}/key`)
      : unresolved(aKeyInfo.reason, `${aRel.ptr}/key`);

  const z_participant_field = !zRel
    ? unresolved(z_relation.reason, z_relation.at)
    : zKeyInfo.ok
      ? resolved(zKeyInfo.participant_field, `${zRel.ptr}/key`)
      : unresolved(zKeyInfo.reason, `${zRel.ptr}/key`);

  let cardinalities;
  if (aRel && zRel && aRel.record.cardinality && zRel.record.cardinality) {
    cardinalities = resolved(
      {
        a: {
          from: aRel.record.cardinality.from ?? null,
          to: aRel.record.cardinality.to ?? null,
        },
        z: {
          from: zRel.record.cardinality.from ?? null,
          to: zRel.record.cardinality.to ?? null,
        },
      },
      [`${aRel.ptr}/cardinality`, `${zRel.ptr}/cardinality`],
    );
  } else {
    const ptrs = [
      aRel ? `${aRel.ptr}/cardinality` : missingRelPtr,
      zRel ? `${zRel.ptr}/cardinality` : missingRelPtr,
    ];
    cardinalities = unresolved(aRel && zRel ? "omitted" : "missing_relation", [...new Set(ptrs)]);
  }

  let guards;
  if (aRel && zRel) {
    const aOmitted = !Object.hasOwn(aRel.record, "guard");
    const zOmitted = !Object.hasOwn(zRel.record, "guard");
    const ptrs = [
      aOmitted ? aRel.ptr : `${aRel.ptr}/guard`,
      zOmitted ? zRel.ptr : `${zRel.ptr}/guard`,
    ];
    if (aOmitted || zOmitted) {
      guards = unresolved("omitted", ptrs, {
        partial: {
          a: aOmitted ? null : aRel.record.guard,
          z: zOmitted ? null : zRel.record.guard,
        },
      });
    } else {
      guards = resolved({ a: aRel.record.guard, z: zRel.record.guard }, ptrs);
    }
  } else {
    guards = unresolved("missing_relation", missingRelPtr);
  }

  // Attached relation (Or-merged / alternative relation)
  const directIds = new Set([
    ...aMatches.map((m) => m.relEntry.record.id),
    ...zMatches.map((m) => m.relEntry.record.id),
  ]);
  const attachedCandidates = index.relations.filter((relEntry) => {
    const rel = relEntry.record;
    if (directIds.has(rel.id)) return false;
    const connects =
      (rel.from_dataset === hub && rel.to_dataset === participant) ||
      (rel.from_dataset === participant && rel.to_dataset === hub);
    if (!connects) return false;
    return index.altDecls.has(rel.id) || rel.key?.op === "or";
  });

  let attached_relation;
  let attached_branches;
  if (attachedCandidates.length === 1) {
    const att = attachedCandidates[0];
    const altDecl = index.altDecls.get(att.record.id);
    const attAt = altDecl ? [att.ptr, altDecl.ptr] : [att.ptr];
    attached_relation = resolved(att.record.id, attAt);

    if (att.record.key?.op === "or" && Array.isArray(att.record.key.inputs)) {
      const branches = att.record.key.inputs.map((branch) => {
        const pair = extractEqPair(
          branch,
          att.record.from_dataset,
          att.record.to_dataset,
          hub,
        );
        return pair.ok
          ? { op: "eq", hub_field: pair.hub_field, participant_field: pair.participant_field }
          : { op: branch?.op ?? "opaque", raw: branch };
      });
      branches.sort((x, y) =>
        compareUtf8(
          `${x.hub_field ?? ""}:${x.participant_field ?? ""}`,
          `${y.hub_field ?? ""}:${y.participant_field ?? ""}`,
        ),
      );
      const choices = Array.isArray(altDecl?.record?.choices)
        ? altDecl.record.choices
            .map((c) => ({
              hub_role: c.from?.dataset === hub ? c.from.role : c.to?.role ?? null,
              participant_role: c.from?.dataset === participant ? c.from.role : c.to?.role ?? null,
            }))
            .sort((x, y) => compareUtf8(x.hub_role ?? "", y.hub_role ?? ""))
        : null;
      const branchAt = altDecl
        ? [`${att.ptr}/key`, `${altDecl.ptr}/choices`]
        : [`${att.ptr}/key`];
      attached_branches = resolved(
        {
          op: "or",
          branches,
          choices,
        },
        branchAt,
      );
    } else {
      attached_branches = unresolved("opaque_key", `${att.ptr}/key`);
    }
  } else if (attachedCandidates.length > 1) {
    const ptrs = attachedCandidates.map((c) => c.ptr);
    attached_relation = unresolved("ambiguous", ptrs, {
      candidates: attachedCandidates.map((c) => c.record.id).sort(compareUtf8),
    });
    attached_branches = unresolved("ambiguous", ptrs);
  } else {
    attached_relation = unresolved("missing_relation", missingRelPtr);
    attached_branches = unresolved("missing_relation", missingRelPtr);
  }

  // Link direction from capabilities.links
  const linkMatches = index.links.filter(
    (l) => l.record?.hub === hub && l.record?.participant === participant,
  );
  let link_direction;
  if (!index.linksPtr) {
    link_direction = unresolved("omitted", index.capsPtr ?? index.instsPtr);
  } else if (linkMatches.length === 1) {
    const lnk = linkMatches[0];
    link_direction = resolved(lnk.record.direction, `${lnk.ptr}/direction`, {
      link_id: lnk.record.id,
      a_relation: lnk.record.a_relation ?? null,
      z_relation: lnk.record.z_relation ?? null,
    });
  } else if (linkMatches.length > 1) {
    const sortedLinks = [...linkMatches].sort((a, b) =>
      compareUtf8(a.record.id, b.record.id),
    );
    link_direction = resolved(
      sortedLinks.map((l) => l.record.direction),
      sortedLinks.map((l) => `${l.ptr}/direction`),
      {
        links: sortedLinks.map((l) => ({
          id: l.record.id,
          direction: l.record.direction,
          guard: l.record.guard ?? null,
          a_relation: l.record.a_relation ?? null,
          z_relation: l.record.z_relation ?? null,
        })),
      },
    );
  } else {
    link_direction = unresolved("missing_link", index.linksPtr);
  }

  const hubDsEntry = index.datasets.get(hub);
  return {
    hub: hubExists
      ? resolved(hub, `${hubDsEntry.ptr}/id`)
      : unresolved("missing_dataset", index.instsPtr),
    a_role: aMatches.length === 1
      ? resolved(a_role, aMatches[0].rolePtrs)
      : unresolved(a_relation.reason, a_relation.at, { expected: a_role }),
    z_role: zMatches.length === 1
      ? resolved(z_role, zMatches[0].rolePtrs)
      : unresolved(z_relation.reason, z_relation.at, { expected: z_role }),
    a_relation,
    z_relation,
    a_hub_field,
    z_hub_field,
    a_participant_field,
    z_participant_field,
    cardinalities,
    guards,
    attached_relation,
    attached_branches,
    link_direction,
  };
}

function inspectExtensions(index, family) {
  const extensions = [];
  for (const relEntry of index.relations) {
    const rel = relEntry.record;
    if (rel.from_dataset === "physical_link" || rel.to_dataset === "physical_link") {
      continue;
    }
    if (rel.from_dataset !== family && rel.to_dataset !== family) {
      continue;
    }
    const extDataset = rel.from_dataset === family ? rel.to_dataset : rel.from_dataset;
    const extDsEntry = index.datasets.get(extDataset);
    const decls = index.directDecls.get(rel.id) ?? [];
    const at = [relEntry.ptr];
    if (extDsEntry) at.push(extDsEntry.ptr);
    if (decls.length > 0) at.push(decls[0].ptr);
    extensions.push({
      dataset: extDataset,
      relation: rel.id,
      from_dataset: rel.from_dataset,
      to_dataset: rel.to_dataset,
      from_role: decls[0]?.record?.from?.role ?? null,
      to_role: decls[0]?.record?.to?.role ?? null,
      key: rel.key ?? null,
      outside_common_projection: true,
      at,
    });
  }
  extensions.sort((a, b) =>
    compareUtf8(`${a.relation}:${a.dataset}`, `${b.relation}:${b.dataset}`),
  );
  return extensions;
}

function classifyFamily(family, entry) {
  const findings = [];
  const { identity, manufacturer, endpoints } = entry;
  const spec = FAMILY_ENDPOINT_SPECS[family];

  // 1. Advisory naming drift vs identity domain/reference compatibility
  if (identity.field.status === "resolved" && identity.field.value !== "id") {
    const identityDomainCompatible =
      identity.logical_type.status === "resolved" &&
      typeof identity.logical_type.value === "string" &&
      identity.logical_type.value.length > 0 &&
      identity.nullable.value === false &&
      identity.grain_arity.value === 1 &&
      identity.column.value === "id";

    findings.push({
      family,
      category: "advisory_naming_drift",
      code: "noncanonical_identity_field_name",
      severity: "advisory",
      blocking: false,
      identity_domain_compatible: identityDomainCompatible,
      expected: { field: "id", column: "id" },
      observed: {
        field: identity.field.value,
        column: identity.column.value,
        logical_type: identity.logical_type.value,
        filter_dimension: identity.filter_dimension.value?.id ?? null,
      },
      at: identity.field.at,
    });
  }

  // Local field names and public dimension aliases migrate independently.
  for (const [code, cell, actual, canonical] of [
    ["identity_filter", identity.filter_dimension, identity.filter_dimension.value?.id, "id"],
    ["manufacturer_field", manufacturer.field, manufacturer.field.value, "manufacturer"],
    ["manufacturer_dimension", manufacturer.dimension_alias, manufacturer.dimension_alias.value, "manufacturer"],
  ]) {
    if (cell.status !== "resolved" || !actual || actual === canonical) continue;
    findings.push({
      family, category: "advisory_naming_drift", code: "noncanonical_" + code,
      severity: "advisory", blocking: false, expected: { name: canonical },
      observed: { name: actual }, at: cell.at,
    });
  }

  // 2. Identity filterability capability
  if (
    identity.filter_dimension.status === "resolved" &&
    identity.filter_dimension.value?.filterable === false
  ) {
    findings.push({
      family,
      category: "capability_failure",
      code: "identity_not_filterable",
      severity: "error",
      blocking: true,
      expected: { dimension: identity.filter_dimension.value.id, filterable: true },
      observed: {
        dimension: identity.filter_dimension.value.id,
        filterable: false,
      },
      at: identity.filter_dimension.at,
    });
  }

  // 3. Manufacturer grouping capability
  if (manufacturer.groupable.status === "resolved" && manufacturer.groupable.value === false) {
    findings.push({
      family,
      category: "capability_failure",
      code: "missing_groupable",
      severity: "error",
      blocking: true,
      expected: { dimension_role: "manufacturer", groupable: true },
      observed: {
        dimension_alias: manufacturer.dimension_alias.value,
        groupable: false,
      },
      at: manufacturer.groupable.at,
    });
  } else if (manufacturer.groupable.status === "unresolved") {
    findings.push({
      family,
      category: "capability_unknown",
      code: "unresolved_groupable",
      severity: "warning",
      blocking: false,
      expected: { dimension_role: "manufacturer", groupable: true },
      observed: {
        dimension_alias: manufacturer.dimension_alias.value,
        groupable: null,
        reason: manufacturer.groupable.reason,
      },
      at: manufacturer.groupable.at,
    });
  }

  // 3. Endpoint anchor symmetry check (catches reverseAzKeys involution)
  if (
    endpoints.a_hub_field.status === "resolved" &&
    endpoints.z_hub_field.status === "resolved" &&
    (endpoints.a_hub_field.value !== spec.a_hub_field ||
      endpoints.z_hub_field.value !== spec.z_hub_field)
  ) {
    findings.push({
      family,
      category: "endpoint_anchor_mismatch",
      code: "reversed_or_mismatched_az_keys",
      severity: "error",
      blocking: true,
      expected: {
        a_role: spec.a_role,
        a_hub_field: spec.a_hub_field,
        z_role: spec.z_role,
        z_hub_field: spec.z_hub_field,
      },
      observed: {
        a_hub_field: endpoints.a_hub_field.value,
        z_hub_field: endpoints.z_hub_field.value,
      },
      at: [...endpoints.a_hub_field.at, ...endpoints.z_hub_field.at],
    });
  }

  return findings;
}

function countCellStates(obj, counts = { resolved: 0, unresolved: 0 }) {
  if (!obj || typeof obj !== "object") return counts;
  if (obj.status === "resolved") {
    counts.resolved += 1;
    return counts;
  }
  if (obj.status === "unresolved") {
    counts.unresolved += 1;
    return counts;
  }
  for (const value of Object.values(obj)) {
    if (value && typeof value === "object") {
      countCellStates(value, counts);
    }
  }
  return counts;
}

/**
 * Produces a deterministic, digest-scoped five-family device symmetry
 * inventory from decoded `telora.build.information` JSON metadata.
 */
export function inventoryFromTeloraMetadata(metadata, sha256) {
  if (typeof sha256 !== "string" || !/^[0-9a-f]{64}$/.test(sha256)) {
    throw new Error(`expected 64-char lowercase hex sha256, got ${JSON.stringify(sha256)}`);
  }

  const index = indexTeloraMetadata(metadata);
  const families = {};
  const classifications = [];

  for (const family of [...FIVE_DEVICE_FAMILIES].sort(compareUtf8)) {
    const spec = FAMILY_ENDPOINT_SPECS[family];
    const entry = {
      identity: inspectIdentity(index, family),
      manufacturer: inspectManufacturer(index, family),
      endpoints: inspectEndpoints(index, family, spec),
      extensions: inspectExtensions(index, family),
    };
    families[family] = entry;
    classifications.push(...classifyFamily(family, entry));
  }

  classifications.sort((a, b) =>
    compareUtf8(
      `${a.family}:${a.category}:${a.code}`,
      `${b.family}:${b.category}:${b.code}`,
    ),
  );

  const endpoint_controls = {
    port: {
      dataset: "port",
      role_boundary: "separate_endpoint_control",
      reason: "Port link keys join on port DN (a_port_dn/z_port_dn) rather than device resource ID.",
      identity: inspectIdentity(index, "port"),
      endpoints: inspectEndpoints(index, "port", PORT_ENDPOINT_SPEC),
    },
  };

  const cellCounts = countCellStates({ families, endpoint_controls });

  return {
    schema: INVENTORY_SCHEMA,
    source: {
      sha256,
      profile: "telora/ontology-knowledge-javascript-v1",
      revision: index.revision,
      knowledge_contract: index.knowledge_contract,
    },
    population: [...FIVE_DEVICE_FAMILIES].sort(compareUtf8),
    endpoint_controls,
    families,
    classifications,
    summary: {
      family_count: FIVE_DEVICE_FAMILIES.length,
      endpoint_control_count: 1,
      resolved_cells: cellCounts.resolved,
      unresolved_cells: cellCounts.unresolved,
      advisory_naming_drift_count: classifications.filter(
        (c) => c.category === "advisory_naming_drift",
      ).length,
      capability_failure_count: classifications.filter(
        (c) => c.category === "capability_failure",
      ).length,
      endpoint_anchor_mismatch_count: classifications.filter(
        (c) => c.category === "endpoint_anchor_mismatch",
      ).length,
    },
  };
}

function cellLabel(cell) {
  if (!cell || typeof cell !== "object") return "n/a";
  if (cell.status === "unresolved") return `unresolved (${cell.reason})`;
  const v = cell.value;
  if (v === null) return "null";
  if (typeof v === "boolean" || typeof v === "number") return String(v);
  if (typeof v === "string") return `\`${v}\``;
  if (Array.isArray(v)) return v.map((item) => `\`${item}\``).join(", ");
  return `\`${JSON.stringify(v)}\``;
}

/**
 * Formats an inventory object produced by `inventoryFromTeloraMetadata()` as a
 * deterministic Markdown report.
 */
export function formatInventoryMarkdown(inventory) {
  const lines = [
    "# Five-Family Device Symmetry Inventory",
    "",
    `- **Schema**: \`${inventory.schema}\``,
    `- **Source SHA-256**: \`${inventory.source.sha256}\``,
    `- **Revision**: \`${inventory.source.revision ?? "null"}\``,
    `- **Families**: ${inventory.population.map((f) => `\`${f}\``).join(", ")}`,
    `- **Resolved / Unresolved Cells**: ${inventory.summary.resolved_cells} resolved, ${inventory.summary.unresolved_cells} unresolved`,
    "",
    "## Identity Matrix",
    "",
    "| Family | Field | Column | Logical Type | Nullable | Key Flag | Grain Arity | Filter Dimension |",
    "| --- | --- | --- | --- | --- | --- | --- | --- |",
  ];

  for (const family of inventory.population) {
    const id = inventory.families[family].identity;
    const filterDim =
      id.filter_dimension.status === "resolved"
        ? `\`${id.filter_dimension.value.id}\` (source: \`${id.filter_dimension.value.source_field}\`, filterable: ${id.filter_dimension.value.filterable})`
        : `unresolved (${id.filter_dimension.reason})`;
    lines.push(
      `| \`${family}\` | ${cellLabel(id.field)} | ${cellLabel(id.column)} | ${cellLabel(id.logical_type)} | ${cellLabel(id.nullable)} | ${cellLabel(id.key_flag)} | ${cellLabel(id.grain_arity)} | ${filterDim} |`,
    );
  }

  lines.push(
    "",
    "## Manufacturer Matrix",
    "",
    "| Family | Field | Column | Dimension Alias | Output Type | Groupable | Filterable | Projectable | Operators |",
    "| --- | --- | --- | --- | --- | --- | --- | --- | --- |",
  );

  for (const family of inventory.population) {
    const mfg = inventory.families[family].manufacturer;
    lines.push(
      `| \`${family}\` | ${cellLabel(mfg.field)} | ${cellLabel(mfg.column)} | ${cellLabel(mfg.dimension_alias)} | ${cellLabel(mfg.output_type)} | ${cellLabel(mfg.groupable)} | ${cellLabel(mfg.filterable)} | ${cellLabel(mfg.projectable)} | ${cellLabel(mfg.operators)} |`,
    );
  }

  lines.push(
    "",
    "## Physical Link Endpoints & Extensions",
    "",
    "| Family | Hub | A Role / Hub Field | Z Role / Hub Field | Attached Relation | Link Direction | Extensions |",
    "| --- | --- | --- | --- | --- | --- | --- |",
  );

  for (const family of inventory.population) {
    const { endpoints: ep, extensions } = inventory.families[family];
    const extText =
      extensions.length === 0
        ? "none"
        : extensions.map((e) => `\`${e.dataset}\` (\`${e.relation}\`)`).join(", ");
    const dirText =
      ep.link_direction.status === "resolved" && Array.isArray(ep.link_direction.links)
        ? ep.link_direction.links
            .map((l) => `\`${l.id}\` (\`${l.direction}\`)`)
            .join(", ")
        : cellLabel(ep.link_direction);
    lines.push(
      `| \`${family}\` | ${cellLabel(ep.hub)} | ${cellLabel(ep.a_role)} / ${cellLabel(ep.a_hub_field)} | ${cellLabel(ep.z_role)} / ${cellLabel(ep.z_hub_field)} | ${cellLabel(ep.attached_relation)} | ${dirText} | ${extText} |`,
    );
  }

  const port = inventory.endpoint_controls.port;
  lines.push(
    "",
    "## Separate Endpoint Controls (`port`)",
    "",
    `- **Boundary**: \`${port.role_boundary}\` — ${port.reason}`,
    `- **Identity**: field ${cellLabel(port.identity.field)}, column ${cellLabel(port.identity.column)}, type ${cellLabel(port.identity.logical_type)}`,
    `- **Endpoints**: hub ${cellLabel(port.endpoints.hub)}, A ${cellLabel(port.endpoints.a_role)} / ${cellLabel(port.endpoints.a_hub_field)}, Z ${cellLabel(port.endpoints.z_role)} / ${cellLabel(port.endpoints.z_hub_field)}, attached ${cellLabel(port.endpoints.attached_relation)}, direction ${cellLabel(port.endpoints.link_direction)}`,
    "",
    "## Classifications",
    "",
    "| Family | Category | Code | Severity | Blocking | Summary | Evidence Pointers |",
    "| --- | --- | --- | --- | --- | --- | --- |",
  );

  if (inventory.classifications.length === 0) {
    lines.push("| (none) | — | — | — | — | No drift or capability failures observed | — |");
  } else {
    for (const c of inventory.classifications) {
      const summary =
        c.observed.name && c.expected?.name
          ? `\`${c.observed.name}\` → \`${c.expected.name}\``
          : c.category === "advisory_naming_drift"
          ? `field \`${c.observed.field}\` != \`${c.expected.field}\` (domain compatible: ${c.identity_domain_compatible})`
          : c.code === "identity_not_filterable"
            ? `\`${c.observed.dimension}\` filterable=${c.observed.filterable} (expected ${c.expected.filterable})`
            : c.category === "capability_failure"
              ? `\`${c.observed.dimension_alias}\` groupable=${c.observed.groupable} (expected ${c.expected.groupable})`
              : JSON.stringify(c.observed);
      lines.push(
        `| \`${c.family}\` | \`${c.category}\` | \`${c.code}\` | ${c.severity} | ${c.blocking} | ${summary} | ${c.at.map((p) => `\`${p}\``).join(", ")} |`,
      );
    }
  }

  return `${lines.join("\n")}\n`;
}

export async function inventoryFromWasmBytes(wasmBytes) {
  const extracted = extractTeloraSection(wasmBytes);
  if (!extracted.ok) {
    const diag = extracted.diagnostics[0];
    throw new Error(`extract error [${diag.code}]: ${diag.message}`);
  }
  const jsonText = new TextDecoder("utf-8", { fatal: true }).decode(
    extracted.sectionBytes,
  );
  const metadata = JSON.parse(jsonText);
  return inventoryFromTeloraMetadata(metadata, extracted.sha256);
}

export function inventoryFromSyntheticFixture() {
  const metadata = buildFiveFamilyTeloraMetadata();
  const wasmBytes = buildTestWasm([
    { name: TELORA_SECTION_NAME, payload: JSON.stringify(metadata) },
  ]);
  const sha256 = crypto.createHash("sha256").update(wasmBytes).digest("hex");
  const extracted = extractTeloraSection(wasmBytes);
  if (!extracted.ok) {
    const diag = extracted.diagnostics[0];
    throw new Error(`synthetic extract error [${diag.code}]: ${diag.message}`);
  }
  const decoded = JSON.parse(
    new TextDecoder("utf-8", { fatal: true }).decode(extracted.sectionBytes),
  );
  return inventoryFromTeloraMetadata(decoded, sha256);
}

function parseCliArgs(argv) {
  let synthetic = false;
  let wasmPath = null;
  let format = null;

  for (const arg of argv) {
    if (arg === "--synthetic") {
      synthetic = true;
    } else if (arg === "--json") {
      if (format === "markdown") throw new Error("choose at most one of --json or --markdown");
      format = "json";
    } else if (arg === "--markdown") {
      if (format === "json") throw new Error("choose at most one of --json or --markdown");
      format = "markdown";
    } else if (arg.startsWith("-")) {
      throw new Error(`unknown option: ${arg}`);
    } else {
      if (wasmPath !== null) throw new Error("expected at most one <model.wasm> path");
      wasmPath = arg;
    }
  }

  if (synthetic && wasmPath !== null) {
    throw new Error("cannot pass both --synthetic and <model.wasm>");
  }
  if (!synthetic && wasmPath === null) {
    throw new Error("usage: node conformance/device_inventory.mjs (--synthetic | <model.wasm>) [--json | --markdown]");
  }

  return {
    synthetic,
    wasmPath,
    format: format ?? "markdown",
  };
}

async function main(argv) {
  const { synthetic, wasmPath, format } = parseCliArgs(argv);
  const inventory = synthetic
    ? inventoryFromSyntheticFixture()
    : await inventoryFromWasmBytes(await fs.readFile(wasmPath));

  if (format === "json") {
    process.stdout.write(`${JSON.stringify(inventory, null, 2)}\n`);
  } else {
    process.stdout.write(formatInventoryMarkdown(inventory));
  }
}

function isDirectExecution() {
  if (!process.argv[1]) return false;
  try {
    return (
      realpathSync(path.resolve(process.argv[1])) ===
      realpathSync(fileURLToPath(import.meta.url))
    );
  } catch {
    return path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
  }
}

if (isDirectExecution()) {
  main(process.argv.slice(2)).catch((err) => {
    process.stderr.write(`${err instanceof Error ? err.message : String(err)}\n`);
    process.exitCode = 1;
  });
}
