///|
fn qs_fact(value : Json, path : String) -> Json {
  { "state": "known", "value": value, "at": [path] }
}

///|
fn qs_unknown(path : String, reason~ : String = "redacted") -> Json {
  { "state": "unavailable", "reason": Json::string(reason), "at": [path] }
}

///|
fn qs_listing(
  items : Array[Json],
  path : String,
  partial~ : Bool = false,
  reason~ : String = "redacted",
) -> Json {
  if partial {
    {
      "coverage": "partial",
      "items": Json::array(items),
      "at": [path],
      "reason": Json::string(reason),
    }
  } else {
    { "coverage": "complete", "items": Json::array(items), "at": [path] }
  }
}

///|
fn qs_dimension(
  dataset : String,
  id : String,
  source_field~ : String? = None,
  output_type~ : Json = qs_fact(
    "Text",
    "/datasets/" + dataset + "/dimensions/" + id + "/output_type",
  ),
  groupable~ : Json = qs_fact(
    true,
    "/datasets/" + dataset + "/dimensions/" + id + "/groupable",
  ),
  operators~ : Json = qs_fact(
    ["Eq", "In"],
    "/datasets/" + dataset + "/dimensions/" + id + "/operators",
  ),
) -> Json {
  let path = "/datasets/" + dataset + "/dimensions/" + id
  let none = qs_fact(Json::null(), path)
  let sf = match source_field {
    Some(f) => qs_fact(["field", dataset, f], path + "/source_field")
    None => qs_fact(Json::null(), path + "/source_field")
  }
  {
    "id": ["dimension", dataset, id],
    "at": [path],
    "persistent_id": none,
    "symbol": qs_fact(Json::string(id), path),
    "source_field": sf,
    "output_type": output_type,
    "groupable": groupable,
    "filterable": qs_fact(true, path),
    "projectable": qs_fact(true, path),
    "operators": operators,
    "utc_bucket": none,
  }
}

///|
fn qs_dataset(
  id : String,
  dimensions~ : Json = qs_listing([], "/datasets/" + id + "/dimensions"),
  scope~ : Json = qs_fact(
    { "profile": "telora/ontology-knowledge-javascript-v1", "raw": "default" },
    "/datasets/" + id + "/scope",
  ),
) -> Json {
  let path = "/datasets/" + id
  let none = qs_fact(Json::null(), path)
  {
    "id": ["dataset", id],
    "at": [path],
    "persistent_id": none,
    "symbol": qs_fact(Json::string(id), path),
    "kind": qs_fact("entity", path),
    "source": none,
    "subjects": qs_fact([], path),
    "grain": qs_fact([], path),
    "scope": scope,
    "parent": none,
    "clock": none,
    "fields": {
      "coverage": "unavailable",
      "items": [],
      "reason": "omitted",
      "at": [path],
    },
    "dimensions": dimensions,
    "measures": qs_listing([], path),
  }
}

///|
fn qs_eq_key(
  from_ds : String,
  from_field : String,
  to_ds : String,
  to_field : String,
  path : String,
) -> Json {
  qs_fact(
    {
      "op": "eq",
      "from": ["field", from_ds, from_field],
      "to": ["field", to_ds, to_field],
    },
    path,
  )
}

///|
fn qs_relation(
  id : String,
  from_ds : String,
  to_ds : String,
  from_role : Json,
  to_role : Json,
  key : Json,
) -> Json {
  let path = "/relations/" + id
  {
    "id": ["relation", id],
    "at": [path],
    "persistent_id": qs_fact(Json::null(), path + "/persistent_id"),
    "from": qs_fact(["dataset", from_ds], path + "/from"),
    "to": qs_fact(["dataset", to_ds], path + "/to"),
    "from_role": from_role,
    "to_role": to_role,
    "from_cardinality": qs_fact("one", path + "/from_cardinality"),
    "to_cardinality": qs_fact("zero_or_more", path + "/to_cardinality"),
    "guard": qs_fact(Json::null(), path + "/guard"),
    "key": key,
  }
}

///|
fn qs_link(
  id : String,
  hub : String,
  participant : String,
  a_rel : String?,
  z_rel : String?,
  direction : Json,
) -> Json {
  let path = "/links/" + id
  {
    "id": ["link", id],
    "at": [path],
    "persistent_id": qs_fact(Json::null(), path + "/persistent_id"),
    "hub": qs_fact(["dataset", hub], path + "/hub"),
    "participant": qs_fact(["dataset", participant], path + "/participant"),
    "a_relation": qs_fact(
      a_rel.map_or(Json::null(), fn(r) { ["relation", r] }),
      path + "/a_relation",
    ),
    "z_relation": qs_fact(
      z_rel.map_or(Json::null(), fn(r) { ["relation", r] }),
      path + "/z_relation",
    ),
    "direction": direction,
    "guard": qs_fact(Json::null(), path + "/guard"),
  }
}

///|
fn qs_index(
  datasets : Array[Json],
  relations~ : Json = qs_listing([], "/relations"),
  links~ : Json = qs_listing([], "/links"),
  profile~ : String = telora_v1_profile,
  datasets_partial~ : Bool = false,
  datasets_reason~ : String = "redacted",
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
    "datasets": qs_listing(
      datasets,
      "/datasets",
      partial=datasets_partial,
      reason=datasets_reason,
    ),
    "relations": relations,
    "links": links,
  }
  let decoded = @codec.decode_str(snapshot.stringify())
  guard decoded.value() is Some(validated) else {
    fail("invalid snapshot fixture: " + @debug.to_string(decoded.diagnostics()))
  }
  @index.SemanticIndex::new(validated)
}

///|
fn qs_evaluate(
  index : @index.SemanticIndex,
  contract : Json,
) -> ReadOnlyArray[Finding] raise {
  guard parse_contract(contract.stringify()) is Parsed(parsed) else {
    fail("invalid contract fixture")
  }
  evaluate(index, parsed)
}

///|
fn qs_family_specs() -> Array[
  (String, String, String, String, String, String, String),
] {
  [
    (
      "network_device", "id", "device_manufacturer", "a_device", "z_device", "net_attached",
      "net_link",
    ),
    (
      "pon_device", "id", "pon_vendor", "a_pon", "z_pon", "pon_attached", "pon_link",
    ),
    (
      "storage_device", "id", "storage_vendor", "a_storage", "z_storage", "storage_attached",
      "storage_link",
    ),
    (
      "server_device", "id", "server_vendor", "a_server", "z_server", "server_attached",
      "server_link",
    ),
    (
      "source_FCSwitchDevice", "raw_id", "manufacturer", "fc_a_reference", "fc_z_reference",
      "fc_attached", "fc_link",
    ),
  ]
}

///|
fn qs_build_five_family_datasets(
  fc_groupable~ : Json = qs_fact(
    true, "/datasets/source_FCSwitchDevice/dimensions/manufacturer/groupable",
  ),
  fc_output_type~ : Json = qs_fact(
    "Text", "/datasets/source_FCSwitchDevice/dimensions/manufacturer/output_type",
  ),
  fc_operators~ : Json = qs_fact(
    ["Eq", "In"],
    "/datasets/source_FCSwitchDevice/dimensions/manufacturer/operators",
  ),
) -> Array[Json] {
  let out : Array[Json] = [qs_dataset("physical_link"), qs_dataset("port")]
  for spec in qs_family_specs() {
    let (ds, _, dim_id, _, _, _, _) = spec
    let dim = if ds == "source_FCSwitchDevice" {
      qs_dimension(
        ds,
        dim_id,
        source_field=Some("vendor"),
        output_type=fc_output_type,
        groupable=fc_groupable,
        operators=fc_operators,
      )
    } else {
      qs_dimension(ds, dim_id, source_field=Some("vendor"))
    }
    out.push(
      qs_dataset(
        ds,
        dimensions=qs_listing([dim], "/datasets/" + ds + "/dimensions"),
      ),
    )
  }
  out
}

///|
fn qs_build_five_family_relations(
  skip_fc_a_edge~ : Bool = false,
  skip_fc_attached~ : Bool = false,
) -> Array[Json] {
  let out : Array[Json] = []
  for spec in qs_family_specs() {
    let (ds, id_field, _, a_role, z_role, att_id, _) = spec
    let a_id = ds + "_a"
    let z_id = ds + "_z"
    if !(skip_fc_a_edge && ds == "source_FCSwitchDevice") {
      out.push(
        qs_relation(
          a_id,
          "physical_link",
          ds,
          qs_fact(Json::string(a_role), "/relations/" + a_id + "/from_role"),
          qs_fact("id", "/relations/" + a_id + "/to_role"),
          qs_eq_key(
            "physical_link",
            "a_ne_res_id",
            ds,
            id_field,
            "/relations/" + a_id + "/key",
          ),
        ),
      )
    }
    out.push(
      qs_relation(
        z_id,
        "physical_link",
        ds,
        qs_fact(Json::string(z_role), "/relations/" + z_id + "/from_role"),
        qs_fact("id", "/relations/" + z_id + "/to_role"),
        qs_eq_key(
          "physical_link",
          "z_ne_res_id",
          ds,
          id_field,
          "/relations/" + z_id + "/key",
        ),
      ),
    )
    if !(skip_fc_attached && ds == "source_FCSwitchDevice") {
      out.push(
        qs_relation(
          att_id,
          "physical_link",
          ds,
          qs_fact("attached", "/relations/" + att_id + "/from_role"),
          qs_fact("id", "/relations/" + att_id + "/to_role"),
          qs_fact(
            {
              "op": "or",
              "inputs": [
                {
                  "op": "eq",
                  "from": ["field", "physical_link", "a_ne_res_id"],
                  "to": ["field", ds, id_field],
                },
                {
                  "op": "eq",
                  "from": ["field", "physical_link", "z_ne_res_id"],
                  "to": ["field", ds, id_field],
                },
              ],
            },
            "/relations/" + att_id + "/key",
          ),
        ),
      )
    }
  }
  out
}

///|
fn qs_build_five_family_links(
  fc_direction~ : Json = qs_fact("bidirectional", "/links/fc_link/direction"),
  skip_fc_a_rel~ : Bool = false,
) -> Array[Json] {
  let out : Array[Json] = []
  for spec in qs_family_specs() {
    let (ds, _, _, _, _, _, link_id) = spec
    let a_rel = if skip_fc_a_rel && ds == "source_FCSwitchDevice" {
      None
    } else {
      Some(ds + "_a")
    }
    let dir = if ds == "source_FCSwitchDevice" {
      fc_direction
    } else {
      qs_fact("bidirectional", "/links/" + link_id + "/direction")
    }
    out.push(qs_link(link_id, "physical_link", ds, a_rel, Some(ds + "_z"), dir))
  }
  out
}

///|
fn qs_five_family_contract(
  omit_fc_attached~ : Bool = false,
  scope~ : String = "published",
  require_attached~ : Bool = true,
  expected_direction~ : String? = Some("bidirectional"),
) -> Json {
  let bindings : Array[Json] = []
  for spec in qs_family_specs() {
    let (ds, id_field, dim_id, a_role, z_role, att_id, link_id) = spec
    let ep : Map[String, Json] = {
      "hub": "physical_link",
      "a_role": Json::string(a_role),
      "z_role": Json::string(z_role),
      "a_field": "a_ne_res_id",
      "z_field": "z_ne_res_id",
      "link_id": Json::string(link_id),
    }
    if !(omit_fc_attached && ds == "source_FCSwitchDevice") {
      ep["attached_relation"] = Json::string(att_id)
    }
    bindings.push({
      "dataset": Json::string(ds),
      "identity": { "field": Json::string(id_field) },
      "properties": [
        {
          "role": "manufacturer",
          "field": "vendor",
          "dimension": Json::string(dim_id),
        },
      ],
      "endpoints": Json::object(ep),
    })
  }
  let inc_rule : Map[String, Json] = {
    "id": "02_incident_links",
    "role": "devices",
    "kind": "query_substitution",
    "template": "incident_links",
    "hub": "physical_link",
    "scope": Json::string(scope),
    "require_attached": require_attached,
  }
  if expected_direction is Some(dir) {
    inc_rule["expected_direction"] = Json::string(dir)
  }
  {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "devices",
        "required_subjects": [
          "network_device", "pon_device", "storage_device", "server_device", "source_FCSwitchDevice",
          "port",
        ],
        "exclusions": ["port"],
        "bindings": Json::array(bindings),
      },
    ],
    "rules": [
      {
        "id": "01_group_by_manufacturer",
        "role": "devices",
        "kind": "query_substitution",
        "template": "group_by_property",
        "property_role": "manufacturer",
        "expected_output_type": "Text",
        "required_operators": ["Eq", "In"],
      },
      Json::object(inc_rule),
    ],
  }
}

///|
test "query substitution instantiates both templates across 5 device families with port excluded and identical normalized_schema" {
  let index = qs_index(
    qs_build_five_family_datasets(),
    relations=qs_listing(qs_build_five_family_relations(), "/relations"),
    links=qs_listing(qs_build_five_family_links(), "/links"),
  )
  let findings = qs_evaluate(index, qs_five_family_contract())
  assert_eq(findings.length(), 12)
  let group_schemas : Array[Json] = []
  let link_schemas : Array[Json] = []
  for f in findings {
    let ds_id = f.subject.unwrap().dataset_id
    if ds_id == "port" {
      assert_eq(f.verdict, NotApplicable)
      continue
    }
    assert_eq(f.verdict, Pass)
    assert_eq(f.coverage, Complete)
    assert_true(
      f.observed
      is {
        "evidence_kind": "static",
        "valid": true,
        "scope": _,
        "instantiated_query": _,
        "normalized_schema": _,
        "issues": [],
        ..
      },
    )
    guard f.observed is Object(obs) else { fail("expected object observed") }
    let schema = obs["normalized_schema"]
    if f.rule == "01_group_by_manufacturer" {
      assert_true(
        obs["scope"]
        is {
          "profile": "telora/ontology-knowledge-javascript-v1",
          "raw": "default",
          ..
        },
      )
      assert_true(
        obs["instantiated_query"]
        is {
          "template": "group_by_property",
          "dataset": String(q_ds),
          "dimension": String(_),
          "source_field": "vendor",
          ..
        } &&
        q_ds == ds_id,
      )
      assert_true(
        f.evidence.any(e => e.path.raw == "/datasets/" + ds_id + "/scope"),
      )
      group_schemas.push(schema)
    } else {
      assert_eq(obs["scope"], Json::string("published"))
      assert_true(
        obs["instantiated_query"]
        is {
          "template": "incident_links",
          "hub": "physical_link",
          "dataset": String(q_ds),
          "a_role": String(_),
          "z_role": String(_),
          "attached_relation": String(_),
          ..
        } &&
        q_ds == ds_id,
      )
      link_schemas.push(schema)
    }
  }
  assert_eq(group_schemas.length(), 5)
  assert_eq(link_schemas.length(), 5)
  for s in group_schemas {
    assert_eq(s, {
      "kind": "grouped_aggregation",
      "group_key": "manufacturer",
      "value_type": "Text",
      "metric": "count",
    })
  }
  for s in link_schemas {
    assert_eq(s, {
      "kind": "incident_links",
      "hub": "physical_link",
      "participant_role": "device",
      "endpoints": ["a", "z"],
      "attached_supported": true,
    })
  }
}

///|
test "group_by_property fails when FC has groupable false, missing operator, or output type mismatch while other 4 pass" {
  let cases : Array[(Json, Json, Json, String)] = [
    (
      qs_fact(
        false, "/datasets/source_FCSwitchDevice/dimensions/manufacturer/groupable",
      ),
      qs_fact(
        "Text", "/datasets/source_FCSwitchDevice/dimensions/manufacturer/output_type",
      ),
      qs_fact(
        ["Eq", "In"],
        "/datasets/source_FCSwitchDevice/dimensions/manufacturer/operators",
      ),
      "not_groupable",
    ),
    (
      qs_fact(
        true, "/datasets/source_FCSwitchDevice/dimensions/manufacturer/groupable",
      ),
      qs_fact(
        "Text", "/datasets/source_FCSwitchDevice/dimensions/manufacturer/output_type",
      ),
      qs_fact(
        ["Eq"],
        "/datasets/source_FCSwitchDevice/dimensions/manufacturer/operators",
      ),
      "missing_operators",
    ),
    (
      qs_fact(
        true, "/datasets/source_FCSwitchDevice/dimensions/manufacturer/groupable",
      ),
      qs_fact(
        "Integer", "/datasets/source_FCSwitchDevice/dimensions/manufacturer/output_type",
      ),
      qs_fact(
        ["Eq", "In"],
        "/datasets/source_FCSwitchDevice/dimensions/manufacturer/operators",
      ),
      "output_type_mismatch",
    ),
  ]
  for item in cases {
    let (fc_grp, fc_ot, fc_ops, expected_issue) = item
    let index = qs_index(
      qs_build_five_family_datasets(
        fc_groupable=fc_grp,
        fc_output_type=fc_ot,
        fc_operators=fc_ops,
      ),
      relations=qs_listing(qs_build_five_family_relations(), "/relations"),
      links=qs_listing(qs_build_five_family_links(), "/links"),
    )
    let findings = qs_evaluate(index, qs_five_family_contract())
    let group_findings = findings
      .iter()
      .filter(f => f.rule == "01_group_by_manufacturer")
      .collect()
    for f in group_findings {
      let ds_id = f.subject.unwrap().dataset_id
      if ds_id == "port" {
        assert_eq(f.verdict, NotApplicable)
      } else if ds_id == "source_FCSwitchDevice" {
        assert_eq(f.verdict, Fail)
        assert_true(
          f.observed
          is {
            "evidence_kind": "static",
            "valid": false,
            "issues": Array(issues),
            ..
          } &&
          issues.contains(Json::string(expected_issue)),
        )
      } else {
        assert_eq(f.verdict, Pass)
        assert_true(f.observed is { "valid": true, .. })
      }
    }
  }
}

///|
test "incident_links fails when attached relation is missing or unbound, A/Z edge is missing, or Link direction mismatches" {
  // 1. Attached relation unbound in contract
  let index_ok = qs_index(
    qs_build_five_family_datasets(),
    relations=qs_listing(qs_build_five_family_relations(), "/relations"),
    links=qs_listing(qs_build_five_family_links(), "/links"),
  )
  let unbound_findings = qs_evaluate(
    index_ok,
    qs_five_family_contract(omit_fc_attached=true),
  )
  for f in unbound_findings {
    if f.rule == "02_incident_links" &&
      f.subject.unwrap().dataset_id == "source_FCSwitchDevice" {
      assert_eq(f.verdict, Fail)
      assert_true(
        f.observed
        is { "valid": false, "issues": ["missing_attached_binding"], .. },
      )
    }
  }

  // 2. Attached relation absent in index (Telora PublishedScope closes partial+unsupported listing)
  let index_no_att = qs_index(
    qs_build_five_family_datasets(),
    relations=qs_listing(
      qs_build_five_family_relations(skip_fc_attached=true),
      "/relations",
      partial=true,
      reason="unsupported",
    ),
    links=qs_listing(qs_build_five_family_links(), "/links"),
  )
  let no_att_findings = qs_evaluate(index_no_att, qs_five_family_contract())
  for f in no_att_findings {
    if f.rule == "02_incident_links" &&
      f.subject.unwrap().dataset_id == "source_FCSwitchDevice" {
      assert_eq(f.verdict, Fail)
      assert_eq(f.coverage, Complete)
      assert_true(
        f.observed
        is { "valid": false, "issues": ["attached_relation_absent"], .. },
      )
    }
  }

  // 3. Missing A edge
  let index_no_a = qs_index(
    qs_build_five_family_datasets(),
    relations=qs_listing(
      qs_build_five_family_relations(skip_fc_a_edge=true),
      "/relations",
    ),
    links=qs_listing(qs_build_five_family_links(skip_fc_a_rel=true), "/links"),
  )
  let no_a_findings = qs_evaluate(index_no_a, qs_five_family_contract())
  for f in no_a_findings {
    if f.rule == "02_incident_links" &&
      f.subject.unwrap().dataset_id == "source_FCSwitchDevice" {
      assert_eq(f.verdict, Fail)
      assert_true(
        f.observed is { "valid": false, "issues": ["missing_a_edge"], .. },
      )
    }
  }

  // 4. Link.direction mismatch
  let index_bad_dir = qs_index(
    qs_build_five_family_datasets(),
    relations=qs_listing(qs_build_five_family_relations(), "/relations"),
    links=qs_listing(
      qs_build_five_family_links(
        fc_direction=qs_fact("a_to_z", "/links/fc_link/direction"),
      ),
      "/links",
    ),
  )
  let bad_dir_findings = qs_evaluate(index_bad_dir, qs_five_family_contract())
  for f in bad_dir_findings {
    if f.rule == "02_incident_links" &&
      f.subject.unwrap().dataset_id == "source_FCSwitchDevice" {
      assert_eq(f.verdict, Fail)
      assert_true(
        f.observed is { "valid": false, "issues": ["direction_mismatch"], .. },
      )
    }
  }
}

///|
test "query substitution keeps partial or opaque evidence as Unknown with valid false" {
  // 1. Partial group_by_property evidence: groupable unknown
  let partial_group_index = qs_index(
    qs_build_five_family_datasets(
      fc_groupable=qs_unknown(
        "/datasets/source_FCSwitchDevice/dimensions/manufacturer/groupable",
      ),
    ),
    relations=qs_listing(qs_build_five_family_relations(), "/relations"),
    links=qs_listing(qs_build_five_family_links(), "/links"),
  )
  let group_findings = qs_evaluate(
    partial_group_index,
    qs_five_family_contract(),
  )
  for f in group_findings {
    if f.rule == "01_group_by_manufacturer" &&
      f.subject.unwrap().dataset_id == "source_FCSwitchDevice" {
      assert_eq(f.verdict, Unknown)
      assert_eq(f.coverage, Partial)
      assert_true(
        f.observed
        is { "evidence_kind": "static", "valid": false, "issues": [], .. },
      )
    }
  }

  // 2. Partial relation inventory under ModelScope stays Unknown (not closed by PublishedScope)
  let partial_rel_index = qs_index(
    qs_build_five_family_datasets(),
    relations=qs_listing(
      qs_build_five_family_relations(skip_fc_a_edge=true, skip_fc_attached=true),
      "/relations",
      partial=true,
      reason="unsupported",
    ),
    links=qs_listing(qs_build_five_family_links(skip_fc_a_rel=true), "/links"),
  )
  let model_scope_findings = qs_evaluate(
    partial_rel_index,
    qs_five_family_contract(scope="model"),
  )
  for f in model_scope_findings {
    if f.rule == "02_incident_links" &&
      f.subject.unwrap().dataset_id == "source_FCSwitchDevice" {
      assert_eq(f.verdict, Unknown)
      assert_eq(f.coverage, Partial)
      assert_true(
        f.observed
        is {
          "evidence_kind": "static",
          "valid": false,
          "scope": "model",
          "issues": [],
          ..
        },
      )
    }
  }

  // 3. PublishedScope does NOT close partial link listing
  let partial_link_index = qs_index(
    qs_build_five_family_datasets(),
    relations=qs_listing(
      qs_build_five_family_relations(),
      "/relations",
      partial=true,
      reason="unsupported",
    ),
    links=qs_listing([], "/links", partial=true, reason="redacted"),
  )
  let link_unknown_findings = qs_evaluate(
    partial_link_index,
    qs_five_family_contract(scope="published"),
  )
  for f in link_unknown_findings {
    if f.rule == "02_incident_links" && f.subject.unwrap().dataset_id != "port" {
      assert_eq(f.verdict, Unknown)
      assert_eq(f.coverage, Partial)
      assert_true(
        f.observed
        is {
          "evidence_kind": "static",
          "valid": false,
          "scope": "published",
          "issues": [],
          ..
        },
      )
    }
  }

  // 4. Opaque Link.direction stays Unknown with valid false
  let opaque_dir_index = qs_index(
    qs_build_five_family_datasets(),
    relations=qs_listing(qs_build_five_family_relations(), "/relations"),
    links=qs_listing(
      qs_build_five_family_links(
        fc_direction=qs_fact(
          { "profile": "test/dir-v1", "raw": "custom" },
          "/links/fc_link/direction",
        ),
      ),
      "/links",
    ),
  )
  let opaque_findings = qs_evaluate(opaque_dir_index, qs_five_family_contract())
  for f in opaque_findings {
    if f.rule == "02_incident_links" &&
      f.subject.unwrap().dataset_id == "source_FCSwitchDevice" {
      assert_eq(f.verdict, Unknown)
      assert_eq(f.coverage, Partial)
      assert_true(
        f.observed
        is { "evidence_kind": "static", "valid": false, "issues": [], .. },
      )
      assert_true(f.evidence.any(e => e.reason == Some("opaque_direction")))
    }
  }

  // 5. Partial dataset listing stays Unknown even under PublishedScope
  let partial_ds_index = qs_index(
    [],
    relations=qs_listing(
      qs_build_five_family_relations(),
      "/relations",
      partial=true,
      reason="unsupported",
    ),
    links=qs_listing(qs_build_five_family_links(), "/links"),
    datasets_partial=true,
    datasets_reason="omitted",
  )
  let ds_unknown_findings = qs_evaluate(
    partial_ds_index,
    qs_five_family_contract(scope="published"),
  )
  for f in ds_unknown_findings {
    if f.subject.unwrap().dataset_id != "port" {
      assert_eq(f.verdict, Unknown)
      assert_eq(f.coverage, Partial)
      assert_true(
        f.observed
        is { "evidence_kind": "static", "valid": false, "issues": [], .. },
      )
    }
  }
}

///|
test "incident_links requires the Attached union and handles unknown keys and guards" {
  let subject = "source_FCSwitchDevice"
  let att_path = "/relations/fc_attached"
  let a : Json = {
    "op": "eq",
    "from": ["field", "physical_link", "a_ne_res_id"],
    "to": ["field", subject, "raw_id"],
  }
  let z : Json = {
    "op": "eq",
    "from": ["field", "physical_link", "z_ne_res_id"],
    "to": ["field", subject, "raw_id"],
  }
  let extra : Json = {
    "op": "eq",
    "from": ["field", "physical_link", "extra_id"],
    "to": ["field", subject, "raw_id"],
  }
  let opaque_expr : Json = {
    "op": "opaque",
    "profile": "test",
    "raw": "custom",
  }
  let cases : Array[(String, Json, Verdict, Array[Json], String?)] = [
    ("key", qs_fact(a, att_path + "/key"), Fail, ["branch_set_mismatch"], None),
    (
      "key",
      qs_fact({ "op": "or", "inputs": [a, z, extra] }, att_path + "/key"),
      Fail,
      ["branch_set_mismatch"],
      None,
    ),
    (
      "key",
      qs_fact({ "op": "prefer", "inputs": [a, z] }, att_path + "/key"),
      Fail,
      ["branch_set_mismatch"],
      None,
    ),
    (
      "key",
      qs_fact({ "op": "or", "inputs": [a, z, a] }, att_path + "/key"),
      Fail,
      ["duplicate_branches"],
      None,
    ),
    (
      "guard",
      qs_fact(ea_guard_eq(subject, "status", "active"), att_path + "/guard"),
      Fail,
      ["guard_mismatch"],
      None,
    ),
    ("key", qs_unknown(att_path + "/key"), Unknown, [], Some("redacted")),
    ("guard", qs_unknown(att_path + "/guard"), Unknown, [], Some("redacted")),
    (
      "key",
      qs_fact(opaque_expr, att_path + "/key"),
      Unknown,
      [],
      Some("opaque_key"),
    ),
    (
      "guard",
      qs_fact(opaque_expr, att_path + "/guard"),
      Unknown,
      [],
      Some("opaque_guard"),
    ),
  ]
  for case in cases {
    let (property, fact, verdict, issues, reason) = case
    let relations = qs_build_five_family_relations()
    for rel in relations {
      if rel is Object(fields) && fields["id"] is ["relation", "fc_attached"] {
        fields[property] = fact
      }
    }
    let index = qs_index(
      qs_build_five_family_datasets(),
      relations=qs_listing(relations, "/relations"),
      links=qs_listing(qs_build_five_family_links(), "/links"),
    )
    let findings = qs_evaluate(index, qs_five_family_contract())
    let finding = for f in findings {
      if f.rule == "02_incident_links" &&
        f.subject.unwrap().dataset_id == subject {
        break f
      }
    } nobreak {
      fail("missing FC incident_links finding")
    }
    assert_eq(finding.verdict, verdict)
    assert_eq(
      finding.coverage,
      if verdict is Unknown {
        Partial
      } else {
        Complete
      },
    )
    assert_true(
      finding.observed is { "valid": false, "issues": Array(actual), .. } &&
      actual == issues,
    )
    assert_true(
      finding.evidence.any(e => {
        e.path.raw == att_path + "/" + property && e.reason == reason
      }),
    )
    let optional_findings = qs_evaluate(
      index,
      qs_five_family_contract(require_attached=false),
    )
    assert_true(
      optional_findings
      .iter()
      .any(f => {
        f.rule == "02_incident_links" &&
        f.subject.unwrap().dataset_id == subject &&
        f.verdict is Pass
      }),
    )
  }
}
