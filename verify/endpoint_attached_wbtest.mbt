///|
fn ea_field(
  owner : String,
  id : String,
  logical_type~ : String = "String",
  logical_type_unavailable~ : Bool = false,
) -> Json {
  let path = "/fields/" + owner + "/" + id
  let none = verify_fixture_fact(Json::null(), path)
  let lt = if logical_type_unavailable {
    verify_fixture_unknown(path + "/logical_type")
  } else {
    verify_fixture_fact(Json::string(logical_type), path + "/logical_type")
  }
  {
    "id": ["field", owner, id],
    "at": [path],
    "persistent_id": none,
    "physical_column": verify_fixture_fact(Json::string(id), path),
    "logical_type": lt,
    "storage_type": none,
    "nullable": verify_fixture_fact(false, path + "/nullable"),
    "unit": none,
    "declared_roles": verify_fixture_fact([], path),
  }
}

///|
fn ea_dataset(
  id : String,
  fields : Array[Json],
  fields_partial~ : Bool = false,
  fields_reason~ : String = "redacted",
) -> Json {
  let ds = verify_fixture_dataset(id)
  guard ds is Object(obj) else { abort("expected dataset object") }
  obj["fields"] = verify_fixture_listing(
    fields,
    "/datasets/" + id + "/fields",
    partial=fields_partial,
    reason=fields_reason,
  )
  Json::object(obj)
}

///|
fn ea_eq_key(
  from_ds : String,
  from_field : String,
  to_ds : String,
  to_field : String,
) -> Json {
  {
    "op": "eq",
    "from": ["field", from_ds, from_field],
    "to": ["field", to_ds, to_field],
  }
}

///|
fn ea_guard_eq(ds : String, field : String, value : String) -> Json {
  {
    "op": "comparison",
    "operand": ["field", ds, field],
    "operator": "eq",
    "input": { "kind": "string", "value": value },
  }
}

///|
fn ea_relation(
  id : String,
  from_ds : String,
  to_ds : String,
  key~ : Json,
  from_role~ : Json = Json::null(),
  to_role~ : Json = Json::null(),
  from_card~ : String = "one",
  to_card~ : String = "zero_or_more",
  guard_~ : Json? = Some(Json::null()),
  key_unavailable~ : Bool = false,
  guard_unavailable~ : Bool = false,
) -> Json {
  let path = "/relations/" + id
  let key_fact = if key_unavailable {
    verify_fixture_unknown(path + "/key")
  } else {
    verify_fixture_fact(key, path + "/key")
  }
  let guard_fact = if guard_unavailable {
    verify_fixture_unknown(path + "/guard")
  } else {
    verify_fixture_fact(guard_.unwrap_or(Json::null()), path + "/guard")
  }
  {
    "id": ["relation", id],
    "at": [path],
    "persistent_id": verify_fixture_fact(Json::null(), path + "/persistent_id"),
    "from": verify_fixture_fact(["dataset", from_ds], path + "/from"),
    "to": verify_fixture_fact(["dataset", to_ds], path + "/to"),
    "from_role": verify_fixture_fact(from_role, path + "/from_role"),
    "to_role": verify_fixture_fact(to_role, path + "/to_role"),
    "from_cardinality": verify_fixture_fact(
      Json::string(from_card),
      path + "/from_cardinality",
    ),
    "to_cardinality": verify_fixture_fact(
      Json::string(to_card),
      path + "/to_cardinality",
    ),
    "guard": guard_fact,
    "key": key_fact,
  }
}

///|
fn ea_link(
  id : String,
  hub : String,
  participant : String,
  direction~ : Json,
  direction_unavailable~ : Bool = false,
  a_relation~ : Json = Json::null(),
  z_relation~ : Json = Json::null(),
  guard_~ : Json = Json::null(),
) -> Json {
  let path = "/links/" + id
  let dir_fact = if direction_unavailable {
    verify_fixture_unknown(path + "/direction")
  } else {
    verify_fixture_fact(direction, path + "/direction")
  }
  {
    "id": ["link", id],
    "at": [path],
    "persistent_id": verify_fixture_fact(Json::null(), path + "/persistent_id"),
    "hub": verify_fixture_fact(["dataset", hub], path + "/hub"),
    "participant": verify_fixture_fact(
      ["dataset", participant],
      path + "/participant",
    ),
    "a_relation": verify_fixture_fact(a_relation, path + "/a_relation"),
    "z_relation": verify_fixture_fact(z_relation, path + "/z_relation"),
    "direction": dir_fact,
    "guard": verify_fixture_fact(guard_, path + "/guard"),
  }
}

///|
fn ea_index(
  datasets : Array[Json],
  relations : Array[Json],
  links~ : Array[Json] = [],
  relations_partial~ : Bool = false,
  relations_reason~ : String = "redacted",
  links_partial~ : Bool = false,
  links_reason~ : String = "redacted",
  profile~ : String = "fixture",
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
    "datasets": verify_fixture_listing(datasets, "/datasets"),
    "relations": verify_fixture_listing(
      relations,
      "/relations",
      partial=relations_partial,
      reason=relations_reason,
    ),
    "links": verify_fixture_listing(
      links,
      "/links",
      partial=links_partial,
      reason=links_reason,
    ),
  }
  let decoded = @codec.decode_str(snapshot.stringify())
  guard decoded.value() is Some(validated) else {
    fail(
      "invalid ea snapshot fixture: " + @debug.to_string(decoded.diagnostics()),
    )
  }
  @index.SemanticIndex::new(validated)
}

///|
fn ea_base_datasets(
  hub_key_type~ : String = "NeResId",
  device_id_type~ : String = "NetworkDeviceById",
  hub_fields_partial~ : Bool = false,
  device_fields_partial~ : Bool = false,
) -> Array[Json] {
  [
    ea_dataset(
      "physical_link",
      [
        ea_field("physical_link", "a_ne_res_id", logical_type=hub_key_type),
        ea_field("physical_link", "z_ne_res_id", logical_type=hub_key_type),
        ea_field("physical_link", "extra_id", logical_type=hub_key_type),
        ea_field("physical_link", "status", logical_type="String"),
      ],
      fields_partial=hub_fields_partial,
    ),
    ea_dataset(
      "network_device",
      [
        ea_field("network_device", "id", logical_type=device_id_type),
        ea_field("network_device", "alt_id", logical_type=device_id_type),
        ea_field("network_device", "status", logical_type="String"),
      ],
      fields_partial=device_fields_partial,
    ),
  ]
}

///|
fn ea_has_issue(finding : Finding, issue : String) -> Bool {
  match finding.observed {
    Object(map) =>
      match map.get("issues") {
        Some(Array(items)) => items.contains(Json::string(issue))
        _ => false
      }
    _ => false
  }
}

///|
fn ea_observed_bool(finding : Finding, key : String) -> Bool? {
  match finding.observed {
    Object(map) =>
      match map.get(key) {
        Some(True) => Some(true)
        Some(False) => Some(false)
        _ => None
      }
    _ => None
  }
}

///|
fn ea_observed_array_len(finding : Finding, key : String) -> Int32? {
  match finding.observed {
    Object(map) =>
      match map.get(key) {
        Some(Array(items)) => Some(items.length())
        _ => None
      }
    _ => None
  }
}

///|
test "jointly reversed A/Z keys pass az_parity while failing endpoint_binding" {
  let index = ea_index(ea_base_datasets(), [
    ea_relation(
      "a_rel",
      "physical_link",
      "network_device",
      from_role=Json::string("a_device"),
      to_role=Json::string("id"),
      key=ea_eq_key("physical_link", "z_ne_res_id", "network_device", "id"),
    ),
    ea_relation(
      "z_rel",
      "physical_link",
      "network_device",
      from_role=Json::string("z_device"),
      to_role=Json::string("id"),
      key=ea_eq_key("physical_link", "a_ne_res_id", "network_device", "id"),
    ),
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
            "identity": { "field": "id", "reference_type": "NetworkDeviceById" },
            "endpoints": {
              "hub": "physical_link",
              "a_role": "a_device",
              "z_role": "z_device",
              "a_field": "a_ne_res_id",
              "z_field": "z_ne_res_id",
              "hub_key_type": "NeResId",
            },
          },
        ],
      },
    ],
    "rules": [
      {
        "id": "01_parity",
        "role": "devices",
        "kind": "az_parity",
        "hub": "physical_link",
        "a_role": "a_device",
        "z_role": "z_device",
        "field_pairs": [{ "a": "a_ne_res_id", "z": "z_ne_res_id" }],
      },
      {
        "id": "02_ep",
        "role": "devices",
        "kind": "endpoint_binding",
        "hub": "physical_link",
        "expected_a_field": "a_ne_res_id",
        "expected_z_field": "z_ne_res_id",
        "expected_hub_key_type": "NeResId",
      },
    ],
  }
  let findings = verify_fixture_evaluate(index, contract)
  assert_eq(findings[0].rule, "01_parity")
  assert_eq(findings[0].verdict, Pass)
  assert_eq(findings[1].rule, "02_ep")
  assert_eq(findings[1].verdict, Fail)
  assert_true(ea_has_issue(findings[1], "a_hub_field_mismatch"))
  assert_true(ea_has_issue(findings[1], "z_hub_field_mismatch"))
}

///|
test "endpoint_binding catches identity field, key type, cardinality, guard, and binding mismatches" {
  let valid_a = ea_relation(
    "a_rel",
    "physical_link",
    "network_device",
    from_role=Json::string("a_device"),
    to_role=Json::string("id"),
    key=ea_eq_key("physical_link", "a_ne_res_id", "network_device", "id"),
    guard_=Some(ea_guard_eq("physical_link", "status", "active")),
  )
  let valid_z = ea_relation(
    "z_rel",
    "physical_link",
    "network_device",
    from_role=Json::string("z_device"),
    to_role=Json::string("id"),
    key=ea_eq_key("physical_link", "z_ne_res_id", "network_device", "id"),
    guard_=Some(ea_guard_eq("physical_link", "status", "active")),
  )
  let base_contract : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "devices",
        "required_subjects": ["network_device"],
        "bindings": [
          {
            "dataset": "network_device",
            "identity": { "field": "id", "reference_type": "NetworkDeviceById" },
            "endpoints": {
              "hub": "physical_link",
              "a_role": "a_device",
              "z_role": "z_device",
              "a_field": "a_ne_res_id",
              "z_field": "z_ne_res_id",
              "hub_key_type": "NeResId",
            },
          },
        ],
      },
    ],
    "rules": [
      {
        "id": "ep",
        "role": "devices",
        "kind": "endpoint_binding",
        "hub": "physical_link",
        "expected_a_field": "a_ne_res_id",
        "expected_z_field": "z_ne_res_id",
        "expected_hub_key_type": "NeResId",
        "expected_hub_cardinality": "one",
        "expected_participant_cardinality": "zero_or_more",
      },
    ],
  }
  // Baseline passes
  let pass_idx = ea_index(ea_base_datasets(), [valid_a, valid_z])
  assert_eq(verify_fixture_evaluate(pass_idx, base_contract)[0].verdict, Pass)

  // Participant identity field mismatch
  let bad_id_idx = ea_index(ea_base_datasets(), [
    ea_relation(
      "a_rel",
      "physical_link",
      "network_device",
      from_role=Json::string("a_device"),
      to_role=Json::string("id"),
      key=ea_eq_key("physical_link", "a_ne_res_id", "network_device", "alt_id"),
      guard_=Some(ea_guard_eq("physical_link", "status", "active")),
    ),
    valid_z,
  ])
  let id_finding = verify_fixture_evaluate(bad_id_idx, base_contract)[0]
  assert_eq(id_finding.verdict, Fail)
  assert_true(ea_has_issue(id_finding, "a_participant_field_mismatch"))

  // Hub key type mismatch
  let bad_hub_type_idx = ea_index(
    ea_base_datasets(hub_key_type="WrongHubType"),
    [valid_a, valid_z],
  )
  let hub_type_finding = verify_fixture_evaluate(
      bad_hub_type_idx, base_contract,
    )[0]
  assert_eq(hub_type_finding.verdict, Fail)
  assert_true(ea_has_issue(hub_type_finding, "hub_key_type_mismatch"))

  // Participant key type mismatch
  let bad_part_type_idx = ea_index(
    ea_base_datasets(device_id_type="WrongDeviceType"),
    [valid_a, valid_z],
  )
  let part_type_finding = verify_fixture_evaluate(
      bad_part_type_idx, base_contract,
    )[0]
  assert_eq(part_type_finding.verdict, Fail)
  assert_true(ea_has_issue(part_type_finding, "participant_key_type_mismatch"))

  // Cardinality mismatches (expected and A/Z mismatch)
  let bad_card_idx = ea_index(ea_base_datasets(), [
    valid_a,
    ea_relation(
      "z_rel",
      "physical_link",
      "network_device",
      from_role=Json::string("z_device"),
      to_role=Json::string("id"),
      from_card="zero_or_one",
      to_card="one",
      key=ea_eq_key("physical_link", "z_ne_res_id", "network_device", "id"),
      guard_=Some(ea_guard_eq("physical_link", "status", "active")),
    ),
  ])
  let card_finding = verify_fixture_evaluate(bad_card_idx, base_contract)[0]
  assert_eq(card_finding.verdict, Fail)
  assert_true(ea_has_issue(card_finding, "hub_cardinality_mismatch"))
  assert_true(ea_has_issue(card_finding, "participant_cardinality_mismatch"))
  assert_true(ea_has_issue(card_finding, "az_cardinality_mismatch"))

  // Guard mismatch
  let bad_guard_idx = ea_index(ea_base_datasets(), [
    valid_a,
    ea_relation(
      "z_rel",
      "physical_link",
      "network_device",
      from_role=Json::string("z_device"),
      to_role=Json::string("id"),
      key=ea_eq_key("physical_link", "z_ne_res_id", "network_device", "id"),
      guard_=Some(Json::null()),
    ),
  ])
  let guard_finding = verify_fixture_evaluate(bad_guard_idx, base_contract)[0]
  assert_eq(guard_finding.verdict, Fail)
  assert_true(ea_has_issue(guard_finding, "az_guard_mismatch"))
}

///|
test "endpoint_binding handles published scope vs field listing and link direction/reversal" {
  let rev_a = ea_relation(
    "a_rel",
    "network_device",
    "physical_link",
    from_role=Json::string("id"),
    to_role=Json::string("a_device"),
    from_card="zero_or_more",
    to_card="one",
    key=ea_eq_key("network_device", "id", "physical_link", "a_ne_res_id"),
  )
  let canon_z = ea_relation(
    "z_rel",
    "physical_link",
    "network_device",
    from_role=Json::string("z_device"),
    to_role=Json::string("id"),
    key=ea_eq_key("physical_link", "z_ne_res_id", "network_device", "id"),
  )
  // Unauthorized reverse orientation fails
  let idx_rev = ea_index(ea_base_datasets(), [rev_a, canon_z], links=[
    ea_link(
      "l1",
      "physical_link",
      "network_device",
      direction=Json::string("bidirectional"),
      a_relation=["relation", "a_rel"],
      z_relation=["relation", "z_rel"],
    ),
  ])
  let unauth_contract : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "devices",
        "required_subjects": ["network_device"],
        "bindings": [
          {
            "dataset": "network_device",
            "identity": { "field": "id", "reference_type": "NetworkDeviceById" },
            "endpoints": {
              "hub": "physical_link",
              "a_role": "a_device",
              "z_role": "z_device",
              "a_field": "a_ne_res_id",
              "z_field": "z_ne_res_id",
              "link_id": "l1",
              "reversible": false,
            },
          },
        ],
      },
    ],
    "rules": [
      {
        "id": "ep",
        "role": "devices",
        "kind": "endpoint_binding",
        "hub": "physical_link",
        "allow_reverse_orientation": true,
        "expected_direction": "bidirectional",
      },
    ],
  }
  let unauth = verify_fixture_evaluate(idx_rev, unauth_contract)[0]
  assert_eq(unauth.verdict, Fail)
  assert_true(ea_has_issue(unauth, "unauthorized_reverse_orientation"))

  // Authorized reverse orientation with bidirectional link passes
  let auth_contract : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "devices",
        "required_subjects": ["network_device"],
        "bindings": [
          {
            "dataset": "network_device",
            "identity": { "field": "id", "reference_type": "NetworkDeviceById" },
            "endpoints": {
              "hub": "physical_link",
              "a_role": "a_device",
              "z_role": "z_device",
              "a_field": "a_ne_res_id",
              "z_field": "z_ne_res_id",
              "link_id": "l1",
              "reversible": true,
            },
          },
        ],
      },
    ],
    "rules": [
      {
        "id": "ep",
        "role": "devices",
        "kind": "endpoint_binding",
        "hub": "physical_link",
        "allow_reverse_orientation": true,
        "expected_direction": "bidirectional",
      },
    ],
  }
  let auth = verify_fixture_evaluate(idx_rev, auth_contract)[0]
  assert_eq(auth.verdict, Pass)

  // Directed link rejects reversal even when reversible=true and allow_reverse_orientation=true
  let idx_dir = ea_index(ea_base_datasets(), [rev_a, canon_z], links=[
    ea_link(
      "l1",
      "physical_link",
      "network_device",
      direction=Json::string("a_to_z"),
      a_relation=["relation", "a_rel"],
      z_relation=["relation", "z_rel"],
    ),
  ])
  let directed_finding = verify_fixture_evaluate(idx_dir, auth_contract)[0]
  assert_eq(directed_finding.verdict, Fail)
  assert_true(
    ea_has_issue(directed_finding, "directed_traversal_not_reversible"),
  )
  assert_true(ea_has_issue(directed_finding, "direction_mismatch"))

  // PublishedScope closes Telora Unsupported relation listing, NOT partial field listing
  let pub_partial_fields = ea_index(
    [
      ea_dataset(
        "physical_link",
        [],
        fields_partial=true,
        fields_reason="unsupported",
      ),
      ea_dataset("network_device", [
        ea_field("network_device", "id", logical_type="NetworkDeviceById"),
      ]),
    ],
    [
      ea_relation(
        "a_rel",
        "physical_link",
        "network_device",
        from_role=Json::string("a_device"),
        to_role=Json::string("id"),
        key=ea_eq_key("physical_link", "a_ne_res_id", "network_device", "id"),
      ),
      canon_z,
    ],
    relations_partial=true,
    relations_reason="unsupported",
    profile=telora_v1_profile,
  )
  let pub_type_contract : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "devices",
        "required_subjects": ["network_device"],
        "bindings": [
          {
            "dataset": "network_device",
            "identity": { "field": "id", "reference_type": "NetworkDeviceById" },
            "endpoints": {
              "hub": "physical_link",
              "a_role": "a_device",
              "z_role": "z_device",
              "a_field": "a_ne_res_id",
              "z_field": "z_ne_res_id",
              "hub_key_type": "NeResId",
            },
          },
        ],
      },
    ],
    "rules": [
      {
        "id": "ep",
        "role": "devices",
        "kind": "endpoint_binding",
        "hub": "physical_link",
        "scope": "published",
      },
    ],
  }
  // Hub fields are partial, so hub_key_type check stays Unknown (not Fail!)
  let pub_unk = verify_fixture_evaluate(pub_partial_fields, pub_type_contract)[0]
  assert_eq(pub_unk.verdict, Unknown)
  assert_eq(pub_unk.coverage, Partial)
}

///|
test "endpoint_binding checks link endpoints and distinguishes missing observations from mismatches" {
  let datasets = ea_base_datasets()
  let relations = [
    ea_relation(
      "a_rel",
      "physical_link",
      "network_device",
      from_role=Json::string("a_device"),
      to_role=Json::string("id"),
      key=ea_eq_key("physical_link", "a_ne_res_id", "network_device", "id"),
    ),
    ea_relation(
      "z_rel",
      "physical_link",
      "network_device",
      from_role=Json::string("z_device"),
      to_role=Json::string("id"),
      key=ea_eq_key("physical_link", "z_ne_res_id", "network_device", "id"),
    ),
  ]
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
            "endpoints": {
              "a_role": "a_device",
              "z_role": "z_device",
              "link_id": "l1",
            },
          },
        ],
      },
    ],
    "rules": [
      {
        "id": "ep",
        "role": "devices",
        "kind": "endpoint_binding",
        "hub": "physical_link",
        "expected_direction": "a_to_z",
        "expected_link_guard": {
          "field": "status",
          "operator": "eq",
          "input": "active",
        },
      },
    ],
  }
  let matching_link = ea_link(
    "l1",
    "physical_link",
    "network_device",
    direction=Json::string("a_to_z"),
    a_relation=["relation", "a_rel"],
    z_relation=["relation", "z_rel"],
    guard_=ea_guard_eq("physical_link", "status", "active"),
  )
  let run = (link : Json) => {
    let index = ea_index(datasets, relations, links=[link])
    verify_fixture_evaluate(index, contract)[0]
  }
  assert_eq(run(matching_link).verdict, Pass)
  guard matching_link is Object(properties) else {
    fail("expected link object")
  }
  for
    mutation in [
      ("hub", "link_hub_mismatch", Json::array(["dataset", "network_device"])),
      (
        "participant",
        "link_participant_mismatch",
        Json::array(["dataset", "physical_link"]),
      ),
      (
        "a_relation",
        "link_a_relation_mismatch",
        Json::array(["relation", "z_rel"]),
      ),
      ("z_relation", "link_z_relation_mismatch", Json::null()),
      ("guard", "link_guard_mismatch", Json::null()),
    ] {
    let (key, issue, wrong_value) = mutation
    let at = "/links/l1/" + key
    let changed = properties.copy()
    changed[key] = verify_fixture_fact(wrong_value, at)
    // A guard referring to the former hub cannot accompany a wrong hub fact.
    if key == "hub" {
      changed["guard"] = verify_fixture_unknown("/links/l1/guard")
    }
    let violation = run(Json::object(changed))
    assert_eq(violation.verdict, Fail)
    assert_true(ea_has_issue(violation, issue))
    changed[key] = verify_fixture_unknown(at)
    let unresolved = run(Json::object(changed))
    assert_eq(unresolved.verdict, Unknown)
    assert_eq(unresolved.coverage, Partial)
  }
}

///|
test "attached_equivalence passes for exact 2 branches in same and authorized reversed orientation" {
  let guard_expr = Some(ea_guard_eq("network_device", "status", "active"))
  let a_canon = ea_relation(
    "a_rel",
    "physical_link",
    "network_device",
    from_role=Json::string("a_device"),
    to_role=Json::string("id"),
    key=ea_eq_key("physical_link", "a_ne_res_id", "network_device", "id"),
    guard_=guard_expr,
  )
  let z_canon = ea_relation(
    "z_rel",
    "physical_link",
    "network_device",
    from_role=Json::string("z_device"),
    to_role=Json::string("id"),
    key=ea_eq_key("physical_link", "z_ne_res_id", "network_device", "id"),
    guard_=guard_expr,
  )
  let att_canon = ea_relation(
    "att_rel",
    "physical_link",
    "network_device",
    key={
      "op": "or",
      "inputs": [
        ea_eq_key("physical_link", "z_ne_res_id", "network_device", "id"),
        ea_eq_key("physical_link", "a_ne_res_id", "network_device", "id"),
      ],
    },
    guard_=guard_expr,
  )
  let contract_same : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "devices",
        "required_subjects": ["network_device"],
        "bindings": [
          {
            "dataset": "network_device",
            "endpoints": {
              "hub": "physical_link",
              "a_role": "a_device",
              "z_role": "z_device",
              "attached_relation": "att_rel",
            },
          },
        ],
      },
    ],
    "rules": [
      {
        "id": "att",
        "role": "devices",
        "kind": "attached_equivalence",
        "hub": "physical_link",
      },
    ],
  }
  let idx_same = ea_index(ea_base_datasets(), [a_canon, z_canon, att_canon])
  let f_same = verify_fixture_evaluate(idx_same, contract_same)[0]
  assert_eq(f_same.verdict, Pass)
  assert_eq(ea_observed_bool(f_same, "branch_set_equal"), Some(true))
  assert_eq(ea_observed_bool(f_same, "guard_match"), Some(true))
  assert_eq(ea_observed_array_len(f_same, "duplicate_branches"), Some(0))

  // Authorized reversed orientation on Attached and Z
  let z_rev = ea_relation(
    "z_rel",
    "network_device",
    "physical_link",
    from_role=Json::string("id"),
    to_role=Json::string("z_device"),
    from_card="zero_or_more",
    to_card="one",
    key=ea_eq_key("network_device", "id", "physical_link", "z_ne_res_id"),
    guard_=guard_expr,
  )
  let att_rev = ea_relation(
    "att_rel",
    "network_device",
    "physical_link",
    from_card="zero_or_more",
    to_card="one",
    key={
      "op": "or",
      "inputs": [
        ea_eq_key("network_device", "id", "physical_link", "a_ne_res_id"),
        ea_eq_key("network_device", "id", "physical_link", "z_ne_res_id"),
      ],
    },
    guard_=guard_expr,
  )
  let contract_rev : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "devices",
        "required_subjects": ["network_device"],
        "bindings": [
          {
            "dataset": "network_device",
            "endpoints": {
              "hub": "physical_link",
              "a_role": "a_device",
              "z_role": "z_device",
              "attached_relation": "att_rel",
              "reversible": true,
              "link_id": "l1",
            },
          },
        ],
      },
    ],
    "rules": [
      {
        "id": "att",
        "role": "devices",
        "kind": "attached_equivalence",
        "hub": "physical_link",
      },
    ],
  }
  let idx_rev = ea_index(ea_base_datasets(), [a_canon, z_rev, att_rev], links=[
    ea_link(
      "l1",
      "physical_link",
      "network_device",
      direction=Json::string("bidirectional"),
    ),
  ])
  let f_rev = verify_fixture_evaluate(idx_rev, contract_rev)[0]
  assert_eq(f_rev.verdict, Pass)
  assert_eq(ea_observed_bool(f_rev, "branch_set_equal"), Some(true))
}

///|
test "attached_equivalence catches missing branch, extra branch, duplicates, guards, opaque, directed link, and Prefer" {
  let a_canon = ea_relation(
    "a_rel",
    "physical_link",
    "network_device",
    from_role=Json::string("a_device"),
    to_role=Json::string("id"),
    key=ea_eq_key("physical_link", "a_ne_res_id", "network_device", "id"),
    guard_=Some(ea_guard_eq("network_device", "status", "active")),
  )
  let z_canon = ea_relation(
    "z_rel",
    "physical_link",
    "network_device",
    from_role=Json::string("z_device"),
    to_role=Json::string("id"),
    key=ea_eq_key("physical_link", "z_ne_res_id", "network_device", "id"),
    guard_=Some(ea_guard_eq("network_device", "status", "active")),
  )
  let make_contract = fn(
    forbid_dup : Bool,
    with_link : Bool,
    reversible : Bool,
  ) -> Json {
    let ep_obj : Map[String, Json] = {
      "hub": Json::string("physical_link"),
      "a_role": Json::string("a_device"),
      "z_role": Json::string("z_device"),
      "attached_relation": Json::string("att_rel"),
      "reversible": Json::boolean(reversible),
    }
    if with_link {
      ep_obj["link_id"] = Json::string("l1")
    }
    {
      "format": "ontolens.contract",
      "version": 1,
      "roles": [
        {
          "id": "devices",
          "required_subjects": ["network_device"],
          "bindings": [
            { "dataset": "network_device", "endpoints": Json::object(ep_obj) },
          ],
        },
      ],
      "rules": [
        {
          "id": "att",
          "role": "devices",
          "kind": "attached_equivalence",
          "hub": "physical_link",
          "forbid_duplicate_branches": Json::boolean(forbid_dup),
        },
      ],
    }
  }
  let base_contract = make_contract(true, false, false)

  // Missing Z branch -> Fail (branch_set_equal: false)
  let missing_z_att = ea_relation(
    "att_rel",
    "physical_link",
    "network_device",
    key=ea_eq_key("physical_link", "a_ne_res_id", "network_device", "id"),
    guard_=Some(ea_guard_eq("network_device", "status", "active")),
  )
  let f_miss_z = verify_fixture_evaluate(
      ea_index(ea_base_datasets(), [a_canon, z_canon, missing_z_att]),
      base_contract,
    )[0]
  assert_eq(f_miss_z.verdict, Fail)
  assert_eq(ea_observed_bool(f_miss_z, "branch_set_equal"), Some(false))
  assert_eq(ea_observed_array_len(f_miss_z, "missing_branches"), Some(1))
  assert_true(ea_has_issue(f_miss_z, "branch_set_mismatch"))

  // Extra unexpected branch -> Fail (branch_set_equal: false)
  let extra_att = ea_relation(
    "att_rel",
    "physical_link",
    "network_device",
    key={
      "op": "or",
      "inputs": [
        ea_eq_key("physical_link", "a_ne_res_id", "network_device", "id"),
        ea_eq_key("physical_link", "z_ne_res_id", "network_device", "id"),
        ea_eq_key("physical_link", "extra_id", "network_device", "id"),
      ],
    },
    guard_=Some(ea_guard_eq("network_device", "status", "active")),
  )
  let f_extra = verify_fixture_evaluate(
      ea_index(ea_base_datasets(), [a_canon, z_canon, extra_att]),
      base_contract,
    )[0]
  assert_eq(f_extra.verdict, Fail)
  assert_eq(ea_observed_bool(f_extra, "branch_set_equal"), Some(false))
  assert_eq(ea_observed_array_len(f_extra, "unexpected_branches"), Some(1))

  // Duplicate branch Or([A, Z, A])
  let dup_att = ea_relation(
    "att_rel",
    "physical_link",
    "network_device",
    key={
      "op": "or",
      "inputs": [
        ea_eq_key("physical_link", "a_ne_res_id", "network_device", "id"),
        ea_eq_key("physical_link", "z_ne_res_id", "network_device", "id"),
        ea_eq_key("physical_link", "a_ne_res_id", "network_device", "id"),
      ],
    },
    guard_=Some(ea_guard_eq("network_device", "status", "active")),
  )
  let dup_idx = ea_index(ea_base_datasets(), [a_canon, z_canon, dup_att])
  let f_dup_fail = verify_fixture_evaluate(dup_idx, base_contract)[0]
  assert_eq(f_dup_fail.verdict, Fail)
  assert_eq(ea_observed_bool(f_dup_fail, "branch_set_equal"), Some(true))
  assert_eq(ea_observed_array_len(f_dup_fail, "duplicate_branches"), Some(1))
  assert_true(ea_has_issue(f_dup_fail, "duplicate_branches"))

  let f_dup_pass = verify_fixture_evaluate(
      dup_idx,
      make_contract(false, false, false),
    )[0]
  assert_eq(f_dup_pass.verdict, Pass)
  assert_eq(ea_observed_bool(f_dup_pass, "branch_set_equal"), Some(true))
  assert_eq(ea_observed_array_len(f_dup_pass, "duplicate_branches"), Some(1))

  // Changed / missing guard on Attached -> Fail (guard_mismatch)
  let bad_guard_att = ea_relation(
    "att_rel",
    "physical_link",
    "network_device",
    key={
      "op": "or",
      "inputs": [
        ea_eq_key("physical_link", "a_ne_res_id", "network_device", "id"),
        ea_eq_key("physical_link", "z_ne_res_id", "network_device", "id"),
      ],
    },
    guard_=Some(Json::null()),
  )
  let f_guard = verify_fixture_evaluate(
      ea_index(ea_base_datasets(), [a_canon, z_canon, bad_guard_att]),
      base_contract,
    )[0]
  assert_eq(f_guard.verdict, Fail)
  assert_eq(ea_observed_bool(f_guard, "guard_match"), Some(false))
  assert_true(ea_has_issue(f_guard, "guard_mismatch"))

  // Opaque match key -> Unknown
  let opaque_key_att = ea_relation(
    "att_rel",
    "physical_link",
    "network_device",
    key={ "op": "opaque", "profile": "test", "raw": { "expr": "custom" } },
    guard_=Some(ea_guard_eq("network_device", "status", "active")),
  )
  let f_opaque_key = verify_fixture_evaluate(
      ea_index(ea_base_datasets(), [a_canon, z_canon, opaque_key_att]),
      base_contract,
    )[0]
  assert_eq(f_opaque_key.verdict, Unknown)
  assert_true(f_opaque_key.evidence.any(e => e.reason == Some("opaque_key")))

  // Opaque guard -> Unknown
  let opaque_guard_att = ea_relation(
    "att_rel",
    "physical_link",
    "network_device",
    key={
      "op": "or",
      "inputs": [
        ea_eq_key("physical_link", "a_ne_res_id", "network_device", "id"),
        ea_eq_key("physical_link", "z_ne_res_id", "network_device", "id"),
      ],
    },
    guard_=Some({
      "op": "opaque",
      "profile": "test",
      "raw": { "expr": "custom_guard" },
    }),
  )
  let f_opaque_guard = verify_fixture_evaluate(
      ea_index(ea_base_datasets(), [a_canon, z_canon, opaque_guard_att]),
      base_contract,
    )[0]
  assert_eq(f_opaque_guard.verdict, Unknown)
  assert_true(
    f_opaque_guard.evidence.any(e => e.reason == Some("opaque_guard")),
  )

  // Directed link (AToZ / ZToA) rejects orientation reversal -> Fail (directed_traversal_not_reversible)
  let att_rev = ea_relation(
    "att_rel",
    "network_device",
    "physical_link",
    from_card="zero_or_more",
    to_card="one",
    key={
      "op": "or",
      "inputs": [
        ea_eq_key("network_device", "id", "physical_link", "a_ne_res_id"),
        ea_eq_key("network_device", "id", "physical_link", "z_ne_res_id"),
      ],
    },
    guard_=Some(ea_guard_eq("network_device", "status", "active")),
  )
  for dir_str in ["a_to_z", "z_to_a"] {
    let dir_idx = ea_index(ea_base_datasets(), [a_canon, z_canon, att_rev], links=[
      ea_link(
        "l1",
        "physical_link",
        "network_device",
        direction=Json::string(dir_str),
      ),
    ])
    let f_dir = verify_fixture_evaluate(
        dir_idx,
        make_contract(true, true, true),
      )[0]
    assert_eq(f_dir.verdict, Fail)
    assert_true(ea_has_issue(f_dir, "directed_traversal_not_reversible"))
  }

  // Unavailable key / unavailable guard -> Unknown
  let unavail_key_att = ea_relation(
    "att_rel",
    "physical_link",
    "network_device",
    key=Json::null(),
    key_unavailable=true,
    guard_=Some(ea_guard_eq("network_device", "status", "active")),
  )
  let f_unavail_key = verify_fixture_evaluate(
      ea_index(ea_base_datasets(), [a_canon, z_canon, unavail_key_att]),
      base_contract,
    )[0]
  assert_eq(f_unavail_key.verdict, Unknown)

  let unavail_guard_att = ea_relation(
    "att_rel",
    "physical_link",
    "network_device",
    key={
      "op": "or",
      "inputs": [
        ea_eq_key("physical_link", "a_ne_res_id", "network_device", "id"),
        ea_eq_key("physical_link", "z_ne_res_id", "network_device", "id"),
      ],
    },
    guard_unavailable=true,
  )
  let f_unavail_guard = verify_fixture_evaluate(
      ea_index(ea_base_datasets(), [a_canon, z_canon, unavail_guard_att]),
      base_contract,
    )[0]
  assert_eq(f_unavail_guard.verdict, Unknown)

  // Prefer in Attached is NOT collapsed into Or -> Fail
  let prefer_att = ea_relation(
    "att_rel",
    "physical_link",
    "network_device",
    key={
      "op": "prefer",
      "inputs": [
        ea_eq_key("physical_link", "a_ne_res_id", "network_device", "id"),
        ea_eq_key("physical_link", "z_ne_res_id", "network_device", "id"),
      ],
    },
    guard_=Some(ea_guard_eq("network_device", "status", "active")),
  )
  let f_prefer = verify_fixture_evaluate(
      ea_index(ea_base_datasets(), [a_canon, z_canon, prefer_att]),
      base_contract,
    )[0]
  assert_eq(f_prefer.verdict, Fail)
  assert_eq(ea_observed_bool(f_prefer, "branch_set_equal"), Some(false))
  assert_true(ea_has_issue(f_prefer, "branch_set_mismatch"))
}

///|
test "endpoint_binding and attached_equivalence handle unbound dimensions and published scope missing attached" {
  let idx_telora = ea_index(
    ea_base_datasets(),
    [],
    relations_partial=true,
    relations_reason="unsupported",
    profile=telora_v1_profile,
  )
  let missing_att_contract : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "devices",
        "required_subjects": ["network_device"],
        "bindings": [
          {
            "dataset": "network_device",
            "endpoints": {
              "hub": "physical_link",
              "a_role": "a_device",
              "z_role": "z_device",
              "attached_relation": "att_rel",
            },
          },
        ],
      },
    ],
    "rules": [
      {
        "id": "01_ep",
        "role": "devices",
        "kind": "endpoint_binding",
        "hub": "physical_link",
        "scope": "published",
      },
      {
        "id": "02_att",
        "role": "devices",
        "kind": "attached_equivalence",
        "hub": "physical_link",
        "scope": "published",
      },
    ],
  }
  let findings = verify_fixture_evaluate(idx_telora, missing_att_contract)
  assert_eq(findings[0].verdict, Fail)
  assert_true(ea_has_issue(findings[0], "missing_a_edge"))
  assert_true(ea_has_issue(findings[0], "missing_z_edge"))
  assert_eq(findings[1].verdict, Fail)
  assert_true(ea_has_issue(findings[1], "attached_relation_absent"))

  // Unbound endpoints and unbound attached_relation
  let unbound_contract : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "devices",
        "required_subjects": ["network_device"],
        "bindings": [
          {
            "dataset": "network_device",
            "endpoints": {
              "hub": "physical_link",
              "a_role": "a_device",
              "z_role": "z_device",
            },
          },
        ],
      },
    ],
    "rules": [
      {
        "id": "01_att",
        "role": "devices",
        "kind": "attached_equivalence",
        "hub": "physical_link",
      },
    ],
  }
  let unbound_f = verify_fixture_evaluate(idx_telora, unbound_contract)[0]
  assert_eq(unbound_f.verdict, Fail)
  assert_true(
    unbound_f.observed
    is { "status": "missing_binding", "slot": "attached_relation", .. },
  )

  let no_ep_contract : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [{ "id": "devices", "required_subjects": ["network_device"] }],
    "rules": [
      {
        "id": "01_ep",
        "role": "devices",
        "kind": "endpoint_binding",
        "hub": "physical_link",
      },
    ],
  }
  let no_ep_f = verify_fixture_evaluate(idx_telora, no_ep_contract)[0]
  assert_eq(no_ep_f.verdict, Fail)
  assert_true(
    no_ep_f.observed is { "status": "missing_binding", "slot": "endpoints", .. },
  )
}
