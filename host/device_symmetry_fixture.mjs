import crypto from "node:crypto";

export const FIVE_DEVICE_FAMILIES = Object.freeze([
  "network_device",
  "pon_device",
  "server_device",
  "source_FCSwitchDevice",
  "storage_device",
]);

const IC_HUB_DEVICE_KEY_TYPE = "[\"ontology/semantic_model::Reference\",[\"String\"]]";
const IC_HUB_PORT_KEY_TYPE = "[\"ontology/semantic_model::Reference\",[\"icloud_model/typed/port::PortById\"]]";
const IC_MANUFACTURER_OPS = ["Contains", "EndsWith", "Eq", "Ne", "NotContains", "StartsWith"];

const DEVICE_FAMILY_SPECS = [
  {
    id: "network_device",
    entity: "Device",
    identityField: "id",
    identityType: "icloud_model/typed/inventory::NetworkDeviceById",
    filterDimId: "device_id",
    manufacturerField: "manufacturer",
    manufacturerDimId: "device_manufacturer",
    manufacturerGroupable: true,
    aRole: "a_device",
    zRole: "z_device",
    aRelationId: "physical_link_a_device",
    zRelationId: "physical_link_z_device",
    attachedRelationId: "physical_link_attached_device",
    canonicalOrientation: true,
    links: [
      { id: "physical_link_peer_device", direction: "Undirected", directionValue: "bidirectional" },
      { id: "physical_link_downstream_device", direction: "Directed", directionValue: "unidirectional" },
    ],
  },
  {
    id: "pon_device",
    entity: "PonElement",
    identityField: "id",
    identityType: "icloud_model/typed/pon_device::PonElementById",
    filterDimId: "pon_id",
    manufacturerField: "raw_manufacturer",
    manufacturerDimId: "manufacturer",
    manufacturerGroupable: true,
    aRole: "a_pon",
    zRole: "z_pon",
    aRelationId: "source_EntPonElementAssociationEnterprisePhysicalLink_a",
    zRelationId: "source_EntPonElementAssociationEnterprisePhysicalLink_z",
    attachedRelationId: "pon_device_attached_link",
    canonicalOrientation: false,
    links: [],
  },
  {
    id: "server_device",
    entity: "Server",
    identityField: "id",
    identityType: "icloud_model/typed/server::ServerById",
    filterDimId: "id",
    manufacturerField: "manufacturer",
    manufacturerDimId: "server_manufacturer",
    manufacturerGroupable: true,
    aRole: "a_server",
    zRole: "z_server",
    aRelationId: "source_PhysicalServer_EnterprisePhysicalLink_a",
    zRelationId: "source_PhysicalServer_EnterprisePhysicalLink_z",
    attachedRelationId: "physical_link_attached_server",
    canonicalOrientation: false,
    links: [],
  },
  {
    id: "source_FCSwitchDevice",
    entity: "FcSwitch",
    identityField: "raw_id",
    identityType: "icloud_model/typed/fc_switch::FcSwitchById",
    filterDimId: "id",
    manufacturerField: "raw_manufacturer",
    manufacturerDimId: "manufacturer",
    manufacturerGroupable: false,
    aRole: "fc_a_reference",
    zRole: "fc_z_reference",
    aRelationId: "source_FCSwitchDevice_EnterprisePhysicalLink_a",
    zRelationId: "source_FCSwitchDevice_EnterprisePhysicalLink_z",
    attachedRelationId: "fc_switch_attached_link",
    canonicalOrientation: false,
    links: [],
  },
  {
    id: "storage_device",
    entity: "StorageDevice",
    identityField: "id",
    identityType: "icloud_model/typed/storage::StorageById",
    filterDimId: "storage_device_id",
    manufacturerField: "raw_manufacturer",
    manufacturerDimId: "manufacturer",
    manufacturerGroupable: true,
    aRole: "a_storage",
    zRole: "z_storage",
    aRelationId: "source_HuaweiStorageDevice_EnterprisePhysicalLink_a",
    zRelationId: "source_HuaweiStorageDevice_EnterprisePhysicalLink_z",
    attachedRelationId: "storage_device_attached_link",
    canonicalOrientation: false,
    links: [],
  },
];

function makeField({
  name,
  column = name,
  type = "String",
  storage_type = "String",
  nullable = false,
  unit = null,
  roles = [],
  key = false,
}) {
  return { name, column, type, storage_type, nullable, unit, roles, key };
}

function makeDimension({
  dataset,
  id,
  field,
  output_type,
  groupable,
  filterable = true,
  projectable = true,
  ops = ["Eq", "In"],
  utc_bucket = null,
}) {
  return {
    dataset,
    id,
    field,
    output_type,
    groupable,
    filterable,
    projectable,
    ops,
    utc_bucket,
  };
}

/**
 * Builds synthetic `telora.build.information` metadata covering all five IC
 * device families, the `physical_link` hub, `port` as a separate endpoint
 * control, and the `storage_pool` family extension.
 */
export function buildFiveFamilyTeloraMetadata() {
  const datasets = [
    {
      id: "physical_link",
      kind: "Entity",
      source: "physical_link",
      subjects: [{ entity: "PhysicalLink", field: "id" }],
      grain: ["id"],
      scope: [],
      clock: null,
      fields: [
        makeField({
          name: "id",
          type: "icloud_model/typed/physical_link::PhysicalLinkById",
          roles: ["Key"],
          key: true,
        }),
        makeField({ name: "a_port_dn", type: IC_HUB_PORT_KEY_TYPE }),
        makeField({ name: "z_port_dn", type: IC_HUB_PORT_KEY_TYPE }),
        makeField({ name: "a_ne_res_id", type: IC_HUB_DEVICE_KEY_TYPE }),
        makeField({ name: "z_ne_res_id", type: IC_HUB_DEVICE_KEY_TYPE }),
        makeField({ name: "direction" }),
      ],
    },
    {
      id: "port",
      kind: "Entity",
      source: "port",
      subjects: [{ entity: "Port", field: "id" }],
      grain: ["id"],
      scope: [],
      clock: null,
      fields: [
        makeField({
          name: "id",
          type: "icloud_model/typed/port::PortById",
          roles: ["Key"],
          key: true,
        }),
      ],
    },
  ];

  const dimensions = [
    makeDimension({
      dataset: "port",
      id: "port_id",
      field: "id",
      output_type: "Text",
      groupable: false,
      filterable: true,
      projectable: true,
      ops: ["Eq"],
    }),
  ];

  const capabilityRelations = [
    {
      id: "source_EnterpriseNetworkLTP_EnterprisePhysicalLink_a",
      from_dataset: "port",
      to_dataset: "physical_link",
      cardinality: { from: "Optional", to: "Many0" },
      guard: null,
      key: { op: "eq", from: "id", to: "a_port_dn" },
    },
    {
      id: "source_EnterpriseNetworkLTP_EnterprisePhysicalLink_z",
      from_dataset: "port",
      to_dataset: "physical_link",
      cardinality: { from: "Optional", to: "Many0" },
      guard: null,
      key: { op: "eq", from: "id", to: "z_port_dn" },
    },
    {
      id: "network_port_attached_link",
      from_dataset: "physical_link",
      to_dataset: "port",
      cardinality: { from: "Many0", to: "Many0" },
      guard: null,
      key: {
        op: "or",
        inputs: [
          { op: "eq", from: "a_port_dn", to: "id" },
          { op: "eq", from: "z_port_dn", to: "id" },
        ],
      },
    },
  ];

  const directDeclarations = [
    {
      id: "source_EnterpriseNetworkLTP_EnterprisePhysicalLink_a",
      from: { dataset: "port", role: "id" },
      to: { dataset: "physical_link", role: "a_port_dn" },
    },
    {
      id: "source_EnterpriseNetworkLTP_EnterprisePhysicalLink_z",
      from: { dataset: "port", role: "id" },
      to: { dataset: "physical_link", role: "z_port_dn" },
    },
  ];

  const alternativeDeclarations = [
    {
      id: "network_port_attached_link",
      choices: [
        {
          from: { dataset: "physical_link", role: "a_port_dn" },
          to: { dataset: "port", role: "id" },
        },
        {
          from: { dataset: "physical_link", role: "z_port_dn" },
          to: { dataset: "port", role: "id" },
        },
      ],
    },
  ];

  const links = [
    {
      id: "port_physical_link",
      hub: "physical_link",
      participant: "port",
      a_relation: "source_EnterpriseNetworkLTP_EnterprisePhysicalLink_a",
      z_relation: "source_EnterpriseNetworkLTP_EnterprisePhysicalLink_z",
      direction: "Undirected",
      guard: null,
    },
  ];

  for (const spec of DEVICE_FAMILY_SPECS) {
    datasets.push({
      id: spec.id,
      kind: "Entity",
      source: spec.id,
      subjects: [{ entity: spec.entity, field: spec.identityField }],
      grain: [spec.identityField],
      scope: [],
      clock: null,
      fields: [
        makeField({
          name: spec.identityField,
          column: "id",
          type: spec.identityType,
          storage_type: "String",
          nullable: false,
          roles: ["Key"],
          key: true,
        }),
        makeField({
          name: spec.manufacturerField,
          column: "manufacturer",
          type: "String",
          storage_type: "String",
          nullable: true,
          roles: [],
          key: false,
        }),
      ],
    });

    dimensions.push(
      makeDimension({
        dataset: spec.id,
        id: spec.filterDimId,
        field: spec.identityField,
        output_type: "Text",
        groupable: false,
        filterable: true,
        projectable: true,
        ops: ["Eq"],
      }),
      makeDimension({
        dataset: spec.id,
        id: spec.manufacturerDimId,
        field: spec.manufacturerField,
        output_type: "Text",
        groupable: spec.manufacturerGroupable,
        filterable: true,
        projectable: true,
        ops: IC_MANUFACTURER_OPS,
      }),
    );

    if (spec.canonicalOrientation) {
      capabilityRelations.push(
        {
          id: spec.aRelationId,
          from_dataset: "physical_link",
          to_dataset: spec.id,
          cardinality: { from: "Many0", to: "Optional" },
          guard: null,
          key: { op: "eq", from: "a_ne_res_id", to: spec.identityField },
        },
        {
          id: spec.zRelationId,
          from_dataset: "physical_link",
          to_dataset: spec.id,
          cardinality: { from: "Many0", to: "Optional" },
          guard: null,
          key: { op: "eq", from: "z_ne_res_id", to: spec.identityField },
        },
      );
      directDeclarations.push(
        {
          id: spec.aRelationId,
          from: { dataset: "physical_link", role: spec.aRole },
          to: { dataset: spec.id, role: spec.identityField },
        },
        {
          id: spec.zRelationId,
          from: { dataset: "physical_link", role: spec.zRole },
          to: { dataset: spec.id, role: spec.identityField },
        },
      );
    } else {
      capabilityRelations.push(
        {
          id: spec.aRelationId,
          from_dataset: spec.id,
          to_dataset: "physical_link",
          cardinality: { from: "Optional", to: "Many0" },
          guard: null,
          key: { op: "eq", from: spec.identityField, to: "a_ne_res_id" },
        },
        {
          id: spec.zRelationId,
          from_dataset: spec.id,
          to_dataset: "physical_link",
          cardinality: { from: "Optional", to: "Many0" },
          guard: null,
          key: { op: "eq", from: spec.identityField, to: "z_ne_res_id" },
        },
      );
      directDeclarations.push(
        {
          id: spec.aRelationId,
          from: { dataset: spec.id, role: spec.identityField },
          to: { dataset: "physical_link", role: spec.aRole },
        },
        {
          id: spec.zRelationId,
          from: { dataset: spec.id, role: spec.identityField },
          to: { dataset: "physical_link", role: spec.zRole },
        },
      );
    }

    capabilityRelations.push({
      id: spec.attachedRelationId,
      from_dataset: "physical_link",
      to_dataset: spec.id,
      cardinality: { from: "Many0", to: "Many0" },
      guard: null,
      key: {
        op: "or",
        inputs: [
          { op: "eq", from: "a_ne_res_id", to: spec.identityField },
          { op: "eq", from: "z_ne_res_id", to: spec.identityField },
        ],
      },
    });

    alternativeDeclarations.push({
      id: spec.attachedRelationId,
      choices: [
        {
          from: { dataset: "physical_link", role: spec.aRole },
          to: { dataset: spec.id, role: spec.identityField },
        },
        {
          from: { dataset: "physical_link", role: spec.zRole },
          to: { dataset: spec.id, role: spec.identityField },
        },
      ],
    });

    for (const lnk of spec.links) {
      links.push({
        id: lnk.id,
        hub: "physical_link",
        participant: spec.id,
        a_relation: spec.aRelationId,
        z_relation: spec.zRelationId,
        direction: lnk.direction,
        guard: { field: "direction", op: "Eq", input: { Text: lnk.directionValue } },
      });
    }
  }

  // Family-specific extension outside the common five-family projection.
  datasets.push({
    id: "storage_pool",
    kind: "Entity",
    source: "storage_pool",
    subjects: [{ entity: "StoragePool", field: "id" }],
    grain: ["id"],
    scope: [],
    clock: null,
    fields: [
      makeField({ name: "id", roles: ["Key"], key: true }),
      makeField({ name: "storage_device_id" }),
    ],
  });
  capabilityRelations.push({
    id: "storage_device_storage_pool",
    from_dataset: "storage_pool",
    to_dataset: "storage_device",
    cardinality: { from: "Many0", to: "Optional" },
    guard: null,
    key: { op: "eq", from: "storage_device_id", to: "id" },
  });
  directDeclarations.push({
    id: "storage_device_storage_pool",
    from: { dataset: "storage_pool", role: "storage_device" },
    to: { dataset: "storage_device", role: "id" },
  });

  return {
    version: 1,
    entries: {
      "ontology.knowledge": {
        knowledge_contract: "ontology-knowledge-javascript-v1",
        data: {
          revision: "device-symmetry-synthetic-v1",
          instructions: [
            ...datasets.map((dataset) => ["dataset", dataset]),
            [
              "capabilities",
              {
                dimensions,
                measures: [],
                relations: capabilityRelations,
                links,
              },
            ],
            [
              "relations",
              {
                relations: directDeclarations,
                alternatives: alternativeDeclarations,
              },
            ],
          ],
        },
      },
    },
  };
}

function compareUtf8(a, b) {
  if (a === b) return 0;
  return a < b ? -1 : 1;
}

function sortedTokens(tokens) {
  return [...new Set(tokens)].sort(compareUtf8);
}

function lowerCardinality(card) {
  switch (card) {
    case "Optional":
      return "zero_or_one";
    case "One":
    case "Required":
    case "ExactlyOne":
      return "one";
    case "Many0":
    case "Many":
    case "ZeroOrMore":
      return "zero_or_more";
    case "Many1":
    case "OneOrMore":
      return "one_or_more";
    default:
      return { profile: "telora/ontology-knowledge-javascript-v1", raw: card };
  }
}

function lowerLinkDirection(dir) {
  switch (dir) {
    case "Undirected":
      return "undirected";
    case "Directed":
      return "a_to_z";
    case "Bidirectional":
      return "bidirectional";
    default:
      return { profile: "telora/ontology-knowledge-javascript-v1", raw: dir };
  }
}

function lowerLinkGuard(guard, hub) {
  if (guard === null) return null;
  return {
    op: "comparison",
    operand: ["field", hub, guard.field],
    operator: guard.op,
    input: { kind: "string", value: guard.input.Text },
  };
}

function lowerMatchKey(key, fromDs, toDs) {
  if (key.op === "eq") {
    return {
      op: "eq",
      from: ["field", fromDs, key.from],
      to: ["field", toDs, key.to],
    };
  }
  if (key.op === "and" || key.op === "or") {
    return {
      op: key.op,
      inputs: key.inputs.map((input) => lowerMatchKey(input, fromDs, toDs)),
    };
  }
  if (key.op === "prefer") {
    return {
      op: "prefer",
      inputs: [
        lowerMatchKey(key.inputs[0], fromDs, toDs),
        lowerMatchKey(key.inputs[1], fromDs, toDs),
      ],
    };
  }
  return {
    op: "opaque",
    profile: "telora/ontology-knowledge-javascript-v1",
    raw: key,
  };
}

function knownFact(value, pointer) {
  return { state: "known", value, at: [pointer] };
}

function unavailableOmitted(pointer) {
  return { state: "unavailable", reason: "omitted", at: [pointer] };
}

/**
 * Builds the `ontolens/model-ir` v1.0 snapshot corresponding to
 * `buildFiveFamilyTeloraMetadata()`.
 */
export function buildFiveFamilyModelIr(options = {}) {
  const metadata = options.metadata ?? buildFiveFamilyTeloraMetadata();
  const sha256 =
    options.sha256 ??
    crypto.createHash("sha256").update(JSON.stringify(metadata)).digest("hex");

  const data = metadata.entries["ontology.knowledge"].data;
  const instructions = data.instructions;
  const instsPtr = "/entries/ontology.knowledge/data/instructions";

  const datasetEntries = [];
  let capsEntry = null;
  let relsEntry = null;

  instructions.forEach(([tag, payload], idx) => {
    const ptr = `${instsPtr}/${idx}/1`;
    if (tag === "dataset") datasetEntries.push([ptr, payload]);
    else if (tag === "capabilities") capsEntry = [ptr, payload];
    else if (tag === "relations") relsEntry = [ptr, payload];
  });

  const [capsPtr, caps] = capsEntry;
  const dimsPtr = `${capsPtr}/dimensions`;
  const measPtr = `${capsPtr}/measures`;
  const capRelsPtr = `${capsPtr}/relations`;
  const linksPtr = `${capsPtr}/links`;

  const dimsByDs = new Map();
  caps.dimensions.forEach((dim, idx) => {
    const dimPtr = `${dimsPtr}/${idx}`;
    const record = {
      id: ["dimension", dim.dataset, dim.id],
      persistent_id: unavailableOmitted(dimPtr),
      at: [dimPtr],
      symbol: knownFact(dim.id, `${dimPtr}/id`),
      source_field: knownFact(["field", dim.dataset, dim.field], `${dimPtr}/field`),
      output_type: knownFact(dim.output_type, `${dimPtr}/output_type`),
      groupable: knownFact(dim.groupable, `${dimPtr}/groupable`),
      filterable: knownFact(dim.filterable, `${dimPtr}/filterable`),
      projectable: knownFact(dim.projectable, `${dimPtr}/projectable`),
      operators: knownFact(sortedTokens(dim.ops), `${dimPtr}/ops`),
      utc_bucket: knownFact(dim.utc_bucket, `${dimPtr}/utc_bucket`),
    };
    const list = dimsByDs.get(dim.dataset) ?? [];
    list.push(record);
    dimsByDs.set(dim.dataset, list);
  });

  const directDecls = new Map();
  const altDecls = new Map();
  if (relsEntry) {
    const [relsPtr, rels] = relsEntry;
    (rels.relations ?? []).forEach((decl, idx) => {
      const declPtr = `${relsPtr}/relations/${idx}`;
      const list = directDecls.get(decl.id) ?? [];
      list.push({ decl, declPtr });
      directDecls.set(decl.id, list);
    });
    (rels.alternatives ?? []).forEach((alt, idx) => {
      const choicesPtr = `${relsPtr}/alternatives/${idx}/choices`;
      altDecls.set(alt.id, { alt, choicesPtr });
    });
  }

  const datasets = datasetEntries
    .map(([dsPtr, ds]) => {
      const fieldsPtr = `${dsPtr}/fields`;
      const fields = ds.fields
        .map((field, fIdx) => {
          const fPtr = `${fieldsPtr}/${fIdx}`;
          return {
            id: ["field", ds.id, field.name],
            persistent_id: unavailableOmitted(fPtr),
            at: [fPtr],
            physical_column: knownFact(field.column, `${fPtr}/column`),
            logical_type: knownFact(field.type, `${fPtr}/type`),
            storage_type: knownFact(field.storage_type, `${fPtr}/storage_type`),
            nullable: knownFact(field.nullable, `${fPtr}/nullable`),
            unit: knownFact(field.unit, `${fPtr}/unit`),
            declared_roles: knownFact(sortedTokens(field.roles), `${fPtr}/roles`),
            key: knownFact(field.key, `${fPtr}/key`),
            time: unavailableOmitted(fPtr),
          };
        })
        .sort((a, b) => compareUtf8(a.id[2], b.id[2]));

      const dsDims = (dimsByDs.get(ds.id) ?? []).sort((a, b) =>
        compareUtf8(a.id[2], b.id[2]),
      );

      return {
        id: ["dataset", ds.id],
        persistent_id: unavailableOmitted(dsPtr),
        at: [dsPtr],
        symbol: knownFact(ds.id, `${dsPtr}/id`),
        kind: knownFact(ds.kind, `${dsPtr}/kind`),
        source: knownFact(ds.source, `${dsPtr}/source`),
        subjects: knownFact(
          ds.subjects.map((s) => ({
            entity: s.entity,
            field: ["field", ds.id, s.field],
          })),
          `${dsPtr}/subjects`,
        ),
        grain: knownFact(
          ds.grain.map((fname) => ["field", ds.id, fname]),
          `${dsPtr}/grain`,
        ),
        scope: knownFact(null, `${dsPtr}/scope`),
        parent: unavailableOmitted(dsPtr),
        clock: knownFact(ds.clock, `${dsPtr}/clock`),
        group_identity: unavailableOmitted(dsPtr),
        samples: unavailableOmitted(dsPtr),
        fields: {
          coverage: "partial",
          items: fields,
          reason: "unsupported",
          at: [fieldsPtr],
        },
        dimensions: {
          coverage: "partial",
          items: dsDims,
          reason: "unsupported",
          at: [dimsPtr],
        },
        measures: {
          coverage: "partial",
          items: [],
          reason: "unsupported",
          at: [measPtr],
        },
      };
    })
    .sort((a, b) => compareUtf8(a.id[1], b.id[1]));

  const relations = caps.relations
    .map((rel, idx) => {
      const relPtr = `${capRelsPtr}/${idx}`;
      const direct = directDecls.get(rel.id);
      const alt = altDecls.get(rel.id);
      let fromRole;
      let toRole;
      if (direct && direct.length > 0) {
        fromRole = {
          state: "known",
          value: direct[0].decl.from.role,
          at: direct.map((d) => `${d.declPtr}/from/role`),
        };
        toRole = {
          state: "known",
          value: direct[0].decl.to.role,
          at: direct.map((d) => `${d.declPtr}/to/role`),
        };
      } else if (alt) {
        fromRole = knownFact(null, alt.choicesPtr);
        toRole = knownFact(null, alt.choicesPtr);
      } else {
        fromRole = unavailableOmitted(relPtr);
        toRole = unavailableOmitted(relPtr);
      }

      return {
        id: ["relation", rel.id],
        persistent_id: unavailableOmitted(relPtr),
        at: [relPtr],
        from: knownFact(["dataset", rel.from_dataset], `${relPtr}/from_dataset`),
        to: knownFact(["dataset", rel.to_dataset], `${relPtr}/to_dataset`),
        from_cardinality: knownFact(
          lowerCardinality(rel.cardinality.from),
          `${relPtr}/cardinality/from`,
        ),
        to_cardinality: knownFact(
          lowerCardinality(rel.cardinality.to),
          `${relPtr}/cardinality/to`,
        ),
        key: knownFact(
          lowerMatchKey(rel.key, rel.from_dataset, rel.to_dataset),
          `${relPtr}/key`,
        ),
        guard: knownFact(rel.guard, `${relPtr}/guard`),
        from_role: fromRole,
        to_role: toRole,
      };
    })
    .sort((a, b) => compareUtf8(a.id[1], b.id[1]));

  const links = caps.links
    .map((lnk, idx) => {
      const lnkPtr = `${linksPtr}/${idx}`;
      return {
        id: ["link", lnk.id],
        persistent_id: unavailableOmitted(lnkPtr),
        at: [lnkPtr],
        hub: knownFact(["dataset", lnk.hub], `${lnkPtr}/hub`),
        participant: knownFact(
          ["dataset", lnk.participant],
          `${lnkPtr}/participant`,
        ),
        a_relation: knownFact(
          ["relation", lnk.a_relation],
          `${lnkPtr}/a_relation`,
        ),
        z_relation: knownFact(
          ["relation", lnk.z_relation],
          `${lnkPtr}/z_relation`,
        ),
        direction: knownFact(
          lowerLinkDirection(lnk.direction),
          `${lnkPtr}/direction`,
        ),
        guard: knownFact(lowerLinkGuard(lnk.guard, lnk.hub), `${lnkPtr}/guard`),
      };
    })
    .sort((a, b) => compareUtf8(a.id[1], b.id[1]));

  return {
    format: "ontolens/model-ir",
    version: { major: 1, minor: 0 },
    requires: [],
    source: {
      sha256,
      profile: "telora/ontology-knowledge-javascript-v1",
      revision: data.revision ?? null,
      adapter: "ontolens/telora-adapter/1.0",
    },
    datasets: {
      coverage: "partial",
      items: datasets,
      reason: "unsupported",
      at: [instsPtr],
    },
    relations: {
      coverage: "partial",
      items: relations,
      reason: "unsupported",
      at: [capRelsPtr],
    },
    links: {
      coverage: "partial",
      items: links,
      reason: "unsupported",
      at: [linksPtr],
    },
  };
}

function isModelIr(doc) {
  return doc && typeof doc === "object" && doc.format === "ontolens/model-ir";
}

function renameFieldInTeloraKey(key, targetDataset, fromDs, toDs, oldName, newName) {
  if (!key || typeof key !== "object") return;
  if (key.op === "eq") {
    if (fromDs === targetDataset && key.from === oldName) key.from = newName;
    if (toDs === targetDataset && key.to === oldName) key.to = newName;
    return;
  }
  if (Array.isArray(key.inputs)) {
    for (const input of key.inputs) {
      renameFieldInTeloraKey(input, targetDataset, fromDs, toDs, oldName, newName);
    }
  }
}

function renameFieldInIrKey(key, targetDataset, oldName, newName) {
  if (!key || typeof key !== "object") return;
  if (key.op === "eq") {
    if (Array.isArray(key.from) && key.from[1] === targetDataset && key.from[2] === oldName) {
      key.from[2] = newName;
    }
    if (Array.isArray(key.to) && key.to[1] === targetDataset && key.to[2] === oldName) {
      key.to[2] = newName;
    }
    return;
  }
  if (Array.isArray(key.inputs)) {
    for (const input of key.inputs) {
      renameFieldInIrKey(input, targetDataset, oldName, newName);
    }
  }
}

/**
 * Returns a cloned copy of Telora metadata or Model IR with
 * `source_FCSwitchDevice.raw_id` consistently renamed to `id` across field
 * definitions, grain, subject bindings, filter dimension source_field, A/Z
 * direct relations, and `fc_switch_attached_link`, while leaving
 * `manufacturer.groupable === false` untouched.
 */
export function applyFcProducerRename(input) {
  const cloned = structuredClone(input);
  const targetDataset = "source_FCSwitchDevice";
  const oldField = "raw_id";
  const newField = "id";

  if (isModelIr(cloned)) {
    const fcDataset = cloned.datasets?.items?.find(
      (ds) => ds.id?.[1] === targetDataset,
    );
    if (fcDataset) {
      const idField = fcDataset.fields?.items?.find(
        (f) => f.id?.[2] === oldField,
      );
      if (idField) {
        idField.id[2] = newField;
      }
      fcDataset.fields?.items?.sort((a, b) => compareUtf8(a.id[2], b.id[2]));

      if (Array.isArray(fcDataset.grain?.value)) {
        for (const ref of fcDataset.grain.value) {
          if (ref[1] === targetDataset && ref[2] === oldField) {
            ref[2] = newField;
          }
        }
      }
      if (Array.isArray(fcDataset.subjects?.value)) {
        for (const subj of fcDataset.subjects.value) {
          if (subj.field?.[1] === targetDataset && subj.field?.[2] === oldField) {
            subj.field[2] = newField;
          }
        }
      }
      for (const dim of fcDataset.dimensions?.items ?? []) {
        if (
          dim.id?.[2] === "id" &&
          dim.source_field?.state === "known" &&
          Array.isArray(dim.source_field.value) &&
          dim.source_field.value[1] === targetDataset &&
          dim.source_field.value[2] === oldField
        ) {
          dim.source_field.value[2] = newField;
        }
      }
    }

    for (const rel of cloned.relations?.items ?? []) {
      const fromDs = rel.from?.value?.[1];
      const toDs = rel.to?.value?.[1];
      if (fromDs !== targetDataset && toDs !== targetDataset) continue;
      if (rel.key?.state === "known") {
        renameFieldInIrKey(rel.key.value, targetDataset, oldField, newField);
      }
      if (fromDs === targetDataset && rel.from_role?.value === oldField) {
        rel.from_role.value = newField;
      }
      if (toDs === targetDataset && rel.to_role?.value === oldField) {
        rel.to_role.value = newField;
      }
    }
    return cloned;
  }

  const instructions = cloned.entries?.["ontology.knowledge"]?.data?.instructions ?? [];
  for (const [tag, payload] of instructions) {
    if (tag === "dataset" && payload.id === targetDataset) {
      const fieldObj = payload.fields?.find((f) => f.name === oldField);
      if (fieldObj) fieldObj.name = newField;
      if (Array.isArray(payload.grain)) {
        payload.grain = payload.grain.map((g) => (g === oldField ? newField : g));
      }
      if (Array.isArray(payload.subjects)) {
        for (const subj of payload.subjects) {
          if (subj && typeof subj === "object" && subj.field === oldField) {
            subj.field = newField;
          }
        }
      }
    } else if (tag === "capabilities") {
      for (const dim of payload.dimensions ?? []) {
        if (dim.dataset === targetDataset && dim.id === "id" && dim.field === oldField) {
          dim.field = newField;
        }
      }
      for (const rel of payload.relations ?? []) {
        if (rel.from_dataset === targetDataset || rel.to_dataset === targetDataset) {
          renameFieldInTeloraKey(
            rel.key,
            targetDataset,
            rel.from_dataset,
            rel.to_dataset,
            oldField,
            newField,
          );
        }
      }
    } else if (tag === "relations") {
      for (const decl of payload.relations ?? []) {
        if (decl.from?.dataset === targetDataset && decl.from.role === oldField) {
          decl.from.role = newField;
        }
        if (decl.to?.dataset === targetDataset && decl.to.role === oldField) {
          decl.to.role = newField;
        }
      }
      for (const alt of payload.alternatives ?? []) {
        for (const choice of alt.choices ?? []) {
          if (choice.from?.dataset === targetDataset && choice.from.role === oldField) {
            choice.from.role = newField;
          }
          if (choice.to?.dataset === targetDataset && choice.to.role === oldField) {
            choice.to.role = newField;
          }
        }
      }
    }
  }
  return cloned;
}

function swapHubKeyInTelora(key, hub, fromDs, toDs) {
  if (!key || typeof key !== "object") return;
  if (key.op === "eq") {
    if (fromDs === hub) {
      if (key.from === "a_ne_res_id") key.from = "z_ne_res_id";
      else if (key.from === "z_ne_res_id") key.from = "a_ne_res_id";
    }
    if (toDs === hub) {
      if (key.to === "a_ne_res_id") key.to = "z_ne_res_id";
      else if (key.to === "z_ne_res_id") key.to = "a_ne_res_id";
    }
    return;
  }
  if (Array.isArray(key.inputs)) {
    for (const input of key.inputs) {
      swapHubKeyInTelora(input, hub, fromDs, toDs);
    }
  }
}

function swapHubKeyInIr(key, hub) {
  if (!key || typeof key !== "object") return;
  if (key.op === "eq") {
    for (const side of [key.from, key.to]) {
      if (Array.isArray(side) && side[1] === hub) {
        if (side[2] === "a_ne_res_id") side[2] = "z_ne_res_id";
        else if (side[2] === "z_ne_res_id") side[2] = "a_ne_res_id";
      }
    }
    return;
  }
  if (Array.isArray(key.inputs)) {
    for (const input of key.inputs) {
      swapHubKeyInIr(input, hub);
    }
  }
}

/**
 * Returns a cloned copy of Telora metadata or Model IR with
 * `a_ne_res_id <-> z_ne_res_id` swapped jointly on both A and Z direct edges
 * for `family`, leaving endpoint roles (`a_device`/`z_device`, etc.) unchanged.
 */
export function reverseAzKeys(input, family) {
  const cloned = structuredClone(input);
  const hub = "physical_link";

  if (isModelIr(cloned)) {
    for (const rel of cloned.relations?.items ?? []) {
      const fromDs = rel.from?.value?.[1];
      const toDs = rel.to?.value?.[1];
      const connectsFamily =
        (fromDs === hub && toDs === family) || (fromDs === family && toDs === hub);
      if (!connectsFamily) continue;
      // Only mutate the A/Z direct edges (not the Or-merged Attached relation).
      if (rel.key?.state === "known" && rel.key.value?.op !== "or") {
        swapHubKeyInIr(rel.key.value, hub);
      }
    }
    return cloned;
  }

  const instructions = cloned.entries?.["ontology.knowledge"]?.data?.instructions ?? [];
  const relsInst = instructions.find(([tag]) => tag === "relations")?.[1];
  const altIds = new Set((relsInst?.alternatives ?? []).map((a) => a.id));

  for (const [tag, payload] of instructions) {
    if (tag !== "capabilities") continue;
    for (const rel of payload.relations ?? []) {
      const connectsFamily =
        (rel.from_dataset === hub && rel.to_dataset === family) ||
        (rel.from_dataset === family && rel.to_dataset === hub);
      if (!connectsFamily) continue;
      if (altIds.has(rel.id) || rel.key?.op === "or") continue;
      swapHubKeyInTelora(rel.key, hub, rel.from_dataset, rel.to_dataset);
    }
  }
  return cloned;
}
