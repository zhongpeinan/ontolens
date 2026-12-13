///|
fn di_fixture_field(
  owner : String,
  id : String,
  physical_column~ : Json = verify_fixture_fact(
    "id",
    "/fields/" + owner + "/" + id + "/physical_column",
  ),
  logical_type~ : Json = verify_fixture_fact(
    "String",
    "/fields/" + owner + "/" + id + "/logical_type",
  ),
  nullable~ : Json = verify_fixture_fact(
    false,
    "/fields/" + owner + "/" + id + "/nullable",
  ),
  unit~ : Json = verify_fixture_fact(
    Json::null(),
    "/fields/" + owner + "/" + id + "/unit",
  ),
  key~ : Json? = None,
) -> Json {
  let path = "/fields/" + owner + "/" + id
  let none = verify_fixture_fact(Json::null(), path)
  let obj : Map[String, Json] = {
    "id": ["field", owner, id],
    "at": [path],
    "persistent_id": none,
    "physical_column": physical_column,
    "logical_type": logical_type,
    "storage_type": none,
    "nullable": nullable,
    "unit": unit,
    "declared_roles": verify_fixture_fact([], path),
  }
  if key is Some(k) {
    obj["key"] = k
  }
  Json::object(obj)
}

///|
fn di_fixture_dimension(
  dataset : String,
  id : String,
  source_field~ : Json,
  output_type~ : Json = verify_fixture_fact(
    "Text",
    "/dimensions/" + dataset + "/" + id + "/output_type",
  ),
  groupable~ : Json = verify_fixture_fact(
    true,
    "/dimensions/" + dataset + "/" + id + "/groupable",
  ),
  filterable~ : Json = verify_fixture_fact(
    true,
    "/dimensions/" + dataset + "/" + id + "/filterable",
  ),
  projectable~ : Json = verify_fixture_fact(
    true,
    "/dimensions/" + dataset + "/" + id + "/projectable",
  ),
  operators~ : Json = verify_fixture_fact(
    ["Eq", "In"],
    "/dimensions/" + dataset + "/" + id + "/operators",
  ),
) -> Json {
  let path = "/dimensions/" + dataset + "/" + id
  let none = verify_fixture_fact(Json::null(), path)
  {
    "id": ["dimension", dataset, id],
    "at": [path],
    "persistent_id": none,
    "symbol": verify_fixture_fact(Json::string(id), path),
    "source_field": source_field,
    "output_type": output_type,
    "groupable": groupable,
    "filterable": filterable,
    "projectable": projectable,
    "operators": operators,
    "utc_bucket": none,
  }
}

///|
fn di_fixture_dataset(
  id : String,
  fields : Array[Json],
  dimensions : Array[Json],
  grain~ : Json,
  subjects~ : Json,
  partial_fields~ : Bool = false,
  partial_dimensions~ : Bool = false,
) -> Json {
  let ds = verify_fixture_dataset(
    id,
    dimensions=verify_fixture_listing(
      dimensions,
      "/datasets/" + id + "/dimensions",
      partial=partial_dimensions,
    ),
  )
  guard ds is Object(obj) else { abort("expected dataset object") }
  obj["grain"] = grain
  obj["subjects"] = subjects
  obj["fields"] = verify_fixture_listing(
    fields,
    "/datasets/" + id + "/fields",
    partial=partial_fields,
  )
  Json::object(obj)
}

///|
fn di_device_family_dataset(
  dataset_id : String,
  id_field~ : String = "id",
  ref_type~ : String = "DeviceId",
  subject_entity~ : String = "Device",
  filter_dim~ : String = "id",
  vendor_field~ : String = "vendor",
  vendor_dim~ : String = "manufacturer",
  vendor_groupable~ : Bool = true,
  vendor_ops~ : Array[String] = ["Eq", "In"],
) -> Json {
  di_fixture_dataset(
    dataset_id,
    [
      di_fixture_field(
        dataset_id,
        id_field,
        physical_column=verify_fixture_fact(
          "id",
          "/fields/" + dataset_id + "/" + id_field + "/physical_column",
        ),
        logical_type=verify_fixture_fact(
          Json::string(ref_type),
          "/fields/" + dataset_id + "/" + id_field + "/logical_type",
        ),
        key=Some(
          verify_fixture_fact(
            true,
            "/fields/" + dataset_id + "/" + id_field + "/key",
          ),
        ),
      ),
      di_fixture_field(
        dataset_id,
        vendor_field,
        physical_column=verify_fixture_fact(
          "vendor",
          "/fields/" + dataset_id + "/" + vendor_field + "/physical_column",
        ),
        logical_type=verify_fixture_fact(
          "Text",
          "/fields/" + dataset_id + "/" + vendor_field + "/logical_type",
        ),
      ),
    ],
    [
      di_fixture_dimension(
        dataset_id,
        filter_dim,
        source_field=verify_fixture_fact(
          ["field", dataset_id, id_field],
          "/dimensions/" + dataset_id + "/" + filter_dim + "/source_field",
        ),
        output_type=verify_fixture_fact(
          "Text",
          "/dimensions/" + dataset_id + "/" + filter_dim + "/output_type",
        ),
        groupable=verify_fixture_fact(
          false,
          "/dimensions/" + dataset_id + "/" + filter_dim + "/groupable",
        ),
      ),
      di_fixture_dimension(
        dataset_id,
        vendor_dim,
        source_field=verify_fixture_fact(
          ["field", dataset_id, vendor_field],
          "/dimensions/" + dataset_id + "/" + vendor_dim + "/source_field",
        ),
        output_type=verify_fixture_fact(
          "Text",
          "/dimensions/" + dataset_id + "/" + vendor_dim + "/output_type",
        ),
        groupable=verify_fixture_fact(
          Json::boolean(vendor_groupable),
          "/dimensions/" + dataset_id + "/" + vendor_dim + "/groupable",
        ),
        operators=verify_fixture_fact(
          Json::array(vendor_ops.map(Json::string)),
          "/dimensions/" + dataset_id + "/" + vendor_dim + "/operators",
        ),
      ),
    ],
    grain=verify_fixture_fact(
      [["field", dataset_id, id_field]],
      "/datasets/" + dataset_id + "/grain",
    ),
    subjects=verify_fixture_fact(
      [{ "entity": subject_entity, "field": ["field", dataset_id, id_field] }],
      "/datasets/" + dataset_id + "/subjects",
    ),
  )
}

///|
fn di_broken_dev_index(
  col : String,
  logical_type : String,
  nullable : Bool,
  is_key : Bool,
  grain_fields : Array[String],
  subjects : Array[Json],
  filter_source : String,
  filterable : Bool,
) -> @index.SemanticIndex raise {
  let ds = di_fixture_dataset(
    "dev",
    [
      di_fixture_field(
        "dev",
        "id",
        physical_column=verify_fixture_fact(
          Json::string(col),
          "/fields/dev/id/col",
        ),
        logical_type=verify_fixture_fact(
          Json::string(logical_type),
          "/fields/dev/id/type",
        ),
        nullable=verify_fixture_fact(
          Json::boolean(nullable),
          "/fields/dev/id/nullable",
        ),
        key=Some(
          verify_fixture_fact(Json::boolean(is_key), "/fields/dev/id/key"),
        ),
      ),
      di_fixture_field("dev", "other"),
    ],
    [
      di_fixture_dimension(
        "dev",
        "id",
        source_field=verify_fixture_fact(
          ["field", "dev", filter_source],
          "/dimensions/dev/id/source",
        ),
        filterable=verify_fixture_fact(
          Json::boolean(filterable),
          "/dimensions/dev/id/filterable",
        ),
      ),
    ],
    grain=verify_fixture_fact(
      Json::array(grain_fields.map(fn(f) -> Json { ["field", "dev", f] })),
      "/datasets/dev/grain",
    ),
    subjects=verify_fixture_fact(
      Json::array(subjects),
      "/datasets/dev/subjects",
    ),
  )
  verify_fixture_index([ds])
}

///|
fn di_partial_datasets_index(
  datasets~ : Array[Json] = [],
  profile~ : String = telora_v1_profile,
) -> @index.SemanticIndex raise {
  let snapshot : Json = {
    "format": "ontolens/model-ir",
    "version": { "major": 1, "minor": 0 },
    "requires": [],
    "source": {
      "sha256": "0000000000000000000000000000000000000000000000000000000000000000",
      "profile": profile,
      "adapter": "fixture/1",
      "revision": "fixture",
    },
    "datasets": verify_fixture_listing(datasets, "/datasets", partial=true),
    "relations": verify_fixture_listing([], "/relations"),
    "links": verify_fixture_listing([], "/links"),
  }
  let decoded = @codec.decode_str(snapshot.stringify())
  guard decoded.value() is Some(validated) else {
    fail("invalid snapshot fixture: " + @debug.to_string(decoded.diagnostics()))
  }
  @index.SemanticIndex::new(validated)
}

///|
fn di_rename_contract(fc_id_field : String) -> Json {
  {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "devices",
        "required_subjects": ["network_device", "source_FCSwitchDevice"],
        "bindings": [
          {
            "dataset": "network_device",
            "identity": {
              "field": "id",
              "subject_entity": "NetworkDevice",
              "reference_type": "NetworkDeviceById",
              "filter_dimension": "id",
            },
            "properties": [
              {
                "role": "manufacturer",
                "field": "vendor",
                "dimension": "manufacturer",
              },
            ],
          },
          {
            "dataset": "source_FCSwitchDevice",
            "identity": {
              "field": Json::string(fc_id_field),
              "subject_entity": "FcSwitch",
              "reference_type": "FcSwitchById",
              "filter_dimension": "id",
            },
            "properties": [
              {
                "role": "manufacturer",
                "field": "vendor",
                "dimension": "manufacturer",
              },
            ],
          },
        ],
      },
    ],
    "rules": [
      {
        "id": "01_identity",
        "role": "devices",
        "kind": "device_identity",
        "canonical_field": "id",
        "canonical_column": "id",
        "canonical_filter_dimension": "id",
        "require_filter_dimension": true,
      },
      {
        "id": "02_manufacturer",
        "role": "devices",
        "kind": "device_property",
        "property_role": "manufacturer",
        "expected_type": "Text",
        "require_groupable": true,
        "require_filterable": true,
        "required_operators": ["Eq"],
      },
    ],
  }
}

///|
fn di_conversion_contract(
  conversion : String?,
  allow_conversion : Bool,
  role_name : String,
) -> Json {
  let prop_binding : Map[String, Json] = {
    "role": "latency",
    "field": "latency_ms",
    "dimension": "latency_s",
  }
  if conversion is Some(c) {
    prop_binding["conversion"] = Json::string(c)
  }
  {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "devices",
        "required_subjects": ["storage_device"],
        "bindings": [
          {
            "dataset": "storage_device",
            "properties": [
              Json::object(prop_binding),
              {
                "role": "storage_pool",
                "field": "pool_id",
                "dimension": "storage_pool",
              },
            ],
            "extensions": ["storage_pool"],
          },
        ],
      },
    ],
    "rules": [
      {
        "id": "prop_check",
        "role": "devices",
        "kind": "device_property",
        "property_role": Json::string(role_name),
        "expected_type": "Float",
        "expected_unit": "s",
        "check_unit": true,
        "allow_conversion": allow_conversion,
        "require_filterable": true,
      },
    ],
  }
}

///|
test "device_identity passes FC raw_id structurally with advisory while nonblocking enforce_canonical_name fails with exit_code 0" {
  let fc = di_device_family_dataset(
    "source_FCSwitchDevice",
    id_field="raw_id",
    ref_type="FcSwitchById",
    subject_entity="FcSwitch",
    filter_dim="id",
  )
  let index = verify_fixture_index([fc])
  let contract : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "devices",
        "required_subjects": ["source_FCSwitchDevice"],
        "bindings": [
          {
            "dataset": "source_FCSwitchDevice",
            "identity": {
              "field": "raw_id",
              "subject_entity": "FcSwitch",
              "reference_type": "FcSwitchById",
              "filter_dimension": "id",
            },
          },
        ],
      },
    ],
    "rules": [
      {
        "id": "01_identity_structural",
        "role": "devices",
        "kind": "device_identity",
        "canonical_field": "id",
        "canonical_column": "id",
        "canonical_filter_dimension": "id",
        "require_filter_dimension": true,
      },
      {
        "id": "02_identity_canonical_advice",
        "role": "devices",
        "kind": "device_identity",
        "required": false,
        "canonical_field": "id",
        "canonical_column": "id",
        "enforce_canonical_name": true,
      },
    ],
  }
  let findings = verify_fixture_evaluate(index, contract)
  assert_eq(findings.length(), 2)
  assert_eq(findings[0].rule, "01_identity_structural")
  assert_eq(findings[0].verdict, Pass)
  assert_true(findings[0].required)
  assert_true(
    findings[0].observed
    is {
      "status": "present",
      "local_field": "raw_id",
      "physical_column": "id",
      "logical_type": "FcSwitchById",
      "nullable": false,
      "grain_arity": 1,
      "filter_dimension": "id",
      "advisories": ["noncanonical_local_name"],
      "issues": [],
      ..
    },
  )
  assert_eq(findings[1].rule, "02_identity_canonical_advice")
  assert_eq(findings[1].verdict, Fail)
  assert_false(findings[1].required)
  assert_true(
    findings[1].observed
    is {
      "advisories": ["noncanonical_local_name"],
      "issues": ["noncanonical_local_name"],
      ..
    },
  )
  assert_eq(exit_code(findings), 0)
}

///|
test "device_identity fails blocking on broken references, nullability, column mismatch, type mismatch, and filter source mismatch" {
  let contract : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "devices",
        "required_subjects": ["dev"],
        "bindings": [
          {
            "dataset": "dev",
            "identity": {
              "field": "id",
              "subject_entity": "Device",
              "reference_type": "DeviceById",
              "filter_dimension": "id",
            },
          },
        ],
      },
    ],
    "rules": [
      {
        "id": "identity",
        "role": "devices",
        "kind": "device_identity",
        "canonical_field": "id",
        "canonical_column": "id",
        "expected_key_arity": 1,
        "require_non_null": true,
        "require_subject_anchor": true,
        "require_filter_dimension": true,
      },
    ],
  }

  // Wrong subject anchor field
  let wrong_subject = di_broken_dev_index(
    "id",
    "DeviceById",
    false,
    true,
    ["id"],
    [{ "entity": "Device", "field": ["field", "dev", "other"] }],
    "id",
    true,
  )
  let f_wrong_subj = verify_fixture_evaluate(wrong_subject, contract)
  assert_eq(f_wrong_subj[0].verdict, Fail)
  assert_eq(exit_code(f_wrong_subj), 1)
  assert_true(
    f_wrong_subj[0].observed is { "issues": ["subject_field_mismatch"], .. },
  )

  // Ambiguous subject anchors
  let ambiguous_subject = di_broken_dev_index(
    "id",
    "DeviceById",
    false,
    true,
    ["id"],
    [
      { "entity": "Device", "field": ["field", "dev", "id"] },
      { "entity": "Device", "field": ["field", "dev", "other"] },
    ],
    "id",
    true,
  )
  let f_ambig = verify_fixture_evaluate(ambiguous_subject, contract)
  assert_eq(f_ambig[0].verdict, Fail)
  assert_true(
    f_ambig[0].observed is { "issues": ["ambiguous_subject_anchor"], .. },
  )

  // Missing grain field
  let bad_grain = di_broken_dev_index(
    "id",
    "DeviceById",
    false,
    true,
    ["other"],
    [{ "entity": "Device", "field": ["field", "dev", "id"] }],
    "id",
    true,
  )
  let f_grain = verify_fixture_evaluate(bad_grain, contract)
  assert_eq(f_grain[0].verdict, Fail)
  assert_true(
    f_grain[0].observed is { "issues": ["identity_not_in_grain"], .. },
  )

  // Nullable identity, non-key, wrong column, wrong type, broken filter source & unfilterable
  let multi_bad = di_broken_dev_index(
    "legacy_col",
    "WrongIdType",
    true,
    false,
    ["id", "other"],
    [{ "entity": "Device", "field": ["field", "dev", "id"] }],
    "other",
    false,
  )
  let f_multi = verify_fixture_evaluate(multi_bad, contract)
  assert_eq(f_multi[0].verdict, Fail)
  assert_eq(exit_code(f_multi), 1)
  assert_true(
    f_multi[0].observed
    is {
      "issues": [
        "column_mismatch",
        "filter_not_filterable",
        "filter_source_mismatch",
        "identity_not_key",
        "incompatible_reference_type",
        "key_arity_mismatch",
        "nullable_identity",
      ],
      ..
    },
  )
}

///|
test "compatible producer rename raw_id -> id clears naming drift while leaving FC manufacturer groupable failure intact" {
  let net = di_device_family_dataset(
    "network_device",
    id_field="id",
    ref_type="NetworkDeviceById",
    subject_entity="NetworkDevice",
    vendor_groupable=true,
  )
  let fc_before = di_device_family_dataset(
    "source_FCSwitchDevice",
    id_field="raw_id",
    ref_type="FcSwitchById",
    subject_entity="FcSwitch",
    vendor_groupable=false,
  )
  let before_findings = verify_fixture_evaluate(
    verify_fixture_index([net, fc_before]),
    di_rename_contract("raw_id"),
  )
  assert_eq(before_findings.map(f => f.verdict), [Pass, Pass, Pass, Fail])
  assert_true(
    before_findings[1].observed
    is { "advisories": ["noncanonical_local_name"], "issues": [], .. },
  )
  assert_true(
    before_findings[3].observed is { "issues": ["not_groupable"], .. },
  )

  let fc_after = di_device_family_dataset(
    "source_FCSwitchDevice",
    id_field="id",
    ref_type="FcSwitchById",
    subject_entity="FcSwitch",
    vendor_groupable=false,
  )
  let after_findings = verify_fixture_evaluate(
    verify_fixture_index([net, fc_after]),
    di_rename_contract("id"),
  )
  assert_eq(after_findings.map(f => f.verdict), [Pass, Pass, Pass, Fail])
  assert_true(
    after_findings[1].observed
    is { "local_field": "id", "advisories": [], "issues": [], .. },
  )
  assert_true(
    after_findings[3].observed
    is { "groupable": false, "issues": ["not_groupable"], .. },
  )
  assert_eq(exit_code(after_findings), 1)
}

///|
test "device_property catches shared groupability and operator defects across all five families" {
  let families = [
    (
      "network_device", "NetworkDevice", "NetworkDeviceById", "device_manufacturer",
    ),
    ("pon_device", "PonDevice", "PonDeviceById", "pon_vendor"),
    ("server_device", "ServerDevice", "ServerDeviceById", "server_vendor"),
    ("source_FCSwitchDevice", "FcSwitch", "FcSwitchById", "manufacturer"),
    ("storage_device", "StorageDevice", "StorageDeviceById", "storage_vendor"),
  ]
  let datasets : Array[Json] = []
  let required_subjects : Array[Json] = []
  let bindings : Array[Json] = []
  for entry in families {
    let (ds_id, entity, ref_type, dim_name) = entry
    datasets.push(
      di_device_family_dataset(
        ds_id,
        ref_type~,
        subject_entity=entity,
        vendor_dim=dim_name,
        vendor_groupable=false,
        vendor_ops=["Eq"],
      ),
    )
    required_subjects.push(Json::string(ds_id))
    bindings.push({
      "dataset": Json::string(ds_id),
      "properties": [
        {
          "role": "manufacturer",
          "field": "vendor",
          "dimension": Json::string(dim_name),
        },
      ],
    })
  }
  let contract : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "five_families",
        "required_subjects": Json::array(required_subjects),
        "bindings": Json::array(bindings),
      },
    ],
    "rules": [
      {
        "id": "manufacturer_cap",
        "role": "five_families",
        "kind": "device_property",
        "property_role": "manufacturer",
        "expected_type": "Text",
        "require_groupable": true,
        "required_operators": ["Eq", "In"],
      },
    ],
  }
  let findings = verify_fixture_evaluate(
    verify_fixture_index(datasets),
    contract,
  )
  assert_eq(findings.length(), 5)
  for finding in findings {
    assert_eq(finding.verdict, Fail)
    assert_true(
      finding.observed
      is {
        "groupable": false,
        "missing_operators": ["In"],
        "issues": ["missing_operators", "not_groupable"],
        ..
      },
    )
  }
  assert_eq(exit_code(findings), 1)
}

///|
test "device_property allows extra operators and capabilities and reports extra_operators" {
  let ds = di_device_family_dataset("network_device", vendor_groupable=true, vendor_ops=[
    "Eq", "In", "Like", "Prefix",
  ])
  let contract : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "devices",
        "required_subjects": ["network_device"],
        "bindings": [
          {
            "dataset": "network_device",
            "properties": [
              {
                "role": "manufacturer",
                "field": "vendor",
                "dimension": "manufacturer",
              },
            ],
          },
        ],
      },
    ],
    "rules": [
      {
        "id": "manufacturer_ops",
        "role": "devices",
        "kind": "device_property",
        "property_role": "manufacturer",
        "expected_type": "Text",
        "require_groupable": true,
        "require_filterable": true,
        "require_projectable": true,
        "required_operators": ["Eq", "In"],
      },
    ],
  }
  let findings = verify_fixture_evaluate(verify_fixture_index([ds]), contract)
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].verdict, Pass)
  assert_true(
    findings[0].observed
    is {
      "status": "present",
      "local_field": "vendor",
      "physical_column": "vendor",
      "dimension": "manufacturer",
      "conversion": Null,
      "logical_type": "Text",
      "output_type": "Text",
      "groupable": true,
      "filterable": true,
      "projectable": true,
      "missing_operators": [],
      "extra_operators": ["Like", "Prefix"],
      "advisories": [],
      "issues": [],
      ..
    },
  )
}

///|
test "device_property allows explicit conversion for distinct type/unit, fails without conversion, and blocks extension masquerade" {
  let ds = di_fixture_dataset(
    "storage_device",
    [
      di_fixture_field(
        "storage_device",
        "latency_ms",
        physical_column=verify_fixture_fact(
          "latency_ms", "/fields/storage_device/latency_ms/col",
        ),
        logical_type=verify_fixture_fact(
          "Integer", "/fields/storage_device/latency_ms/type",
        ),
        unit=verify_fixture_fact("ms", "/fields/storage_device/latency_ms/unit"),
      ),
      di_fixture_field("storage_device", "pool_id"),
    ],
    [
      di_fixture_dimension(
        "storage_device",
        "latency_s",
        source_field=verify_fixture_fact(
          ["field", "storage_device", "latency_ms"],
          "/dimensions/storage_device/latency_s/source",
        ),
        output_type=verify_fixture_fact(
          "Float", "/dimensions/storage_device/latency_s/out",
        ),
      ),
      di_fixture_dimension(
        "storage_device",
        "storage_pool",
        source_field=verify_fixture_fact(
          ["field", "storage_device", "pool_id"],
          "/dimensions/storage_device/storage_pool/source",
        ),
      ),
    ],
    grain=verify_fixture_fact(
      [["field", "storage_device", "latency_ms"]],
      "/datasets/storage_device/grain",
    ),
    subjects=verify_fixture_fact(
      [
        {
          "entity": "StorageDevice",
          "field": ["field", "storage_device", "latency_ms"],
        },
      ],
      "/datasets/storage_device/subjects",
    ),
  )
  let index = verify_fixture_index([ds])

  // With explicit conversion -> Pass
  let with_conv = verify_fixture_evaluate(
    index,
    di_conversion_contract(Some("ms_to_seconds"), true, "latency"),
  )
  assert_eq(with_conv[0].verdict, Pass)
  assert_true(
    with_conv[0].observed
    is {
      "conversion": "ms_to_seconds",
      "logical_type": "Integer",
      "output_type": "Float",
      "unit": "ms",
      "issues": [],
      ..
    },
  )

  // Missing conversion -> Fail on type_mismatch and unit_mismatch
  let without_conv = verify_fixture_evaluate(
    index,
    di_conversion_contract(None, true, "latency"),
  )
  assert_eq(without_conv[0].verdict, Fail)
  assert_true(
    without_conv[0].observed
    is { "conversion": Null, "issues": ["type_mismatch", "unit_mismatch"], .. },
  )

  // Conversion disallowed by rule -> Fail even with conversion declared
  let disallowed_conv = verify_fixture_evaluate(
    index,
    di_conversion_contract(Some("ms_to_seconds"), false, "latency"),
  )
  assert_eq(disallowed_conv[0].verdict, Fail)
  assert_true(
    disallowed_conv[0].observed
    is { "issues": ["type_mismatch", "unit_mismatch"], .. },
  )

  // Property listed in extensions cannot satisfy common device_property rule
  let ext_finding = verify_fixture_evaluate(
    index,
    di_conversion_contract(Some("ms_to_seconds"), true, "storage_pool"),
  )
  assert_eq(ext_finding[0].verdict, Fail)
  assert_true(ext_finding[0].observed is { "status": "missing_binding", .. })
}

///|
test "partial dataset, field, and dimension listings stay Unknown even under telora_v1_profile" {
  let contract : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "devices",
        "required_subjects": ["source_FCSwitchDevice"],
        "bindings": [
          {
            "dataset": "source_FCSwitchDevice",
            "identity": {
              "field": "raw_id",
              "subject_entity": "FcSwitch",
              "reference_type": "FcSwitchById",
              "filter_dimension": "id",
            },
            "properties": [
              {
                "role": "manufacturer",
                "field": "vendor",
                "dimension": "manufacturer",
              },
            ],
          },
        ],
      },
    ],
    "rules": [
      {
        "id": "01_identity",
        "role": "devices",
        "kind": "device_identity",
        "require_filter_dimension": true,
      },
      {
        "id": "02_manufacturer",
        "role": "devices",
        "kind": "device_property",
        "property_role": "manufacturer",
        "require_groupable": true,
      },
    ],
  }

  // 1. Partial datasets listing -> both rules Unknown
  let partial_ds_findings = verify_fixture_evaluate(
    di_partial_datasets_index(profile=telora_v1_profile),
    contract,
  )
  assert_eq(partial_ds_findings.map(f => f.verdict), [Unknown, Unknown])
  assert_eq(partial_ds_findings.map(f => f.coverage), [Partial, Partial])
  assert_eq(exit_code(partial_ds_findings), 1)

  // 2. Partial fields listing (fields missing) -> both rules Unknown
  let ds_partial_fields = di_fixture_dataset(
    "source_FCSwitchDevice",
    [],
    [
      di_fixture_dimension(
        "source_FCSwitchDevice",
        "id",
        source_field=verify_fixture_fact(
          ["field", "source_FCSwitchDevice", "raw_id"],
          "/dimensions/fc/id/source",
        ),
      ),
      di_fixture_dimension(
        "source_FCSwitchDevice",
        "manufacturer",
        source_field=verify_fixture_fact(
          ["field", "source_FCSwitchDevice", "vendor"],
          "/dimensions/fc/manufacturer/source",
        ),
      ),
    ],
    grain=verify_fixture_fact(
      [["field", "source_FCSwitchDevice", "raw_id"]],
      "/datasets/fc/grain",
    ),
    subjects=verify_fixture_fact(
      [
        {
          "entity": "FcSwitch",
          "field": ["field", "source_FCSwitchDevice", "raw_id"],
        },
      ],
      "/datasets/fc/subjects",
    ),
    partial_fields=true,
  )
  let partial_fields_findings = verify_fixture_evaluate(
    verify_fixture_index([ds_partial_fields], profile=telora_v1_profile),
    contract,
  )
  assert_eq(partial_fields_findings.map(f => f.verdict), [Unknown, Unknown])
  assert_eq(partial_fields_findings.map(f => f.coverage), [Partial, Partial])

  // 3. Partial dimensions listing (dimensions missing) -> both rules Unknown
  let ds_partial_dims = di_fixture_dataset(
    "source_FCSwitchDevice",
    [
      di_fixture_field(
        "source_FCSwitchDevice",
        "raw_id",
        logical_type=verify_fixture_fact(
          "FcSwitchById", "/fields/fc/raw_id/type",
        ),
      ),
      di_fixture_field("source_FCSwitchDevice", "vendor"),
    ],
    [],
    grain=verify_fixture_fact(
      [["field", "source_FCSwitchDevice", "raw_id"]],
      "/datasets/fc/grain",
    ),
    subjects=verify_fixture_fact(
      [
        {
          "entity": "FcSwitch",
          "field": ["field", "source_FCSwitchDevice", "raw_id"],
        },
      ],
      "/datasets/fc/subjects",
    ),
    partial_dimensions=true,
  )
  let partial_dims_findings = verify_fixture_evaluate(
    verify_fixture_index([ds_partial_dims], profile=telora_v1_profile),
    contract,
  )
  assert_eq(partial_dims_findings.map(f => f.verdict), [Unknown, Unknown])
  assert_eq(partial_dims_findings.map(f => f.coverage), [Partial, Partial])
}

///|
test "device_property supports distinct expected_type and expected_output_type for Telora String vs Text" {
  let ds = di_fixture_dataset(
    "network_device",
    [
      di_fixture_field(
        "network_device",
        "manufacturer",
        logical_type=verify_fixture_fact(
          "String", "/fields/network_device/manufacturer/type",
        ),
      ),
    ],
    [
      di_fixture_dimension(
        "network_device",
        "device_manufacturer",
        source_field=verify_fixture_fact(
          ["field", "network_device", "manufacturer"],
          "/dimensions/network_device/device_manufacturer/source",
        ),
        output_type=verify_fixture_fact(
          "Text", "/dimensions/network_device/device_manufacturer/out",
        ),
      ),
    ],
    grain=verify_fixture_fact([], "/datasets/network_device/grain"),
    subjects=verify_fixture_fact([], "/datasets/network_device/subjects"),
  )
  let index = verify_fixture_index([ds])
  let pass_contract : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "devices",
        "required_subjects": ["network_device"],
        "bindings": [
          {
            "dataset": "network_device",
            "properties": [
              {
                "role": "manufacturer",
                "field": "manufacturer",
                "dimension": "device_manufacturer",
              },
            ],
          },
        ],
      },
    ],
    "rules": [
      {
        "id": "prop",
        "role": "devices",
        "kind": "device_property",
        "property_role": "manufacturer",
        "expected_type": "String",
        "expected_output_type": "Text",
      },
    ],
  }
  let pass_finding = verify_fixture_evaluate(index, pass_contract)[0]
  assert_eq(pass_finding.verdict, Pass)
  let fail_contract : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "devices",
        "required_subjects": ["network_device"],
        "bindings": [
          {
            "dataset": "network_device",
            "properties": [
              {
                "role": "manufacturer",
                "field": "manufacturer",
                "dimension": "device_manufacturer",
              },
            ],
          },
        ],
      },
    ],
    "rules": [
      {
        "id": "prop",
        "role": "devices",
        "kind": "device_property",
        "property_role": "manufacturer",
        "expected_type": "String",
        "expected_output_type": "Integer",
      },
    ],
  }
  let fail_finding = verify_fixture_evaluate(index, fail_contract)[0]
  assert_eq(fail_finding.verdict, Fail)
  assert_true(fail_finding.observed is { "issues": ["type_mismatch"], .. })
}
