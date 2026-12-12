///|
fn attr_fixture_field(
  owner : String,
  id : String,
  nullable~ : Json = verify_fixture_fact(
    false,
    "/fields/" + owner + "/" + id + "/nullable",
  ),
) -> Json {
  let path = "/fields/" + owner + "/" + id
  let none = verify_fixture_fact(Json::null(), path)
  {
    "id": ["field", owner, id],
    "at": [path],
    "persistent_id": none,
    "physical_column": verify_fixture_fact(Json::string(id), path),
    "logical_type": verify_fixture_fact("String", path),
    "storage_type": none,
    "nullable": nullable,
    "unit": none,
    "declared_roles": verify_fixture_fact([], path),
  }
}

///|
fn attr_fixture_dataset(
  id : String,
  fields : Array[Json],
  grain~ : Json,
) -> Json {
  let ds = verify_fixture_dataset(id)
  guard ds is Object(obj) else { abort("expected dataset object") }
  obj["grain"] = grain
  obj["fields"] = verify_fixture_listing(fields, "/datasets/" + id + "/fields")
  Json::object(obj)
}

///|
fn attr_fixture_relation(
  id : String,
  from_ds : String,
  to_ds : String,
  to_cardinality~ : Json,
  key~ : Json,
  guard_~ : Json,
) -> Json {
  let path = "/relations/" + id
  let none = verify_fixture_fact(Json::null(), path)
  {
    "id": ["relation", id],
    "at": [path],
    "persistent_id": none,
    "from": verify_fixture_fact(["dataset", from_ds], path + "/from"),
    "to": verify_fixture_fact(["dataset", to_ds], path + "/to"),
    "from_role": none,
    "to_role": none,
    "from_cardinality": verify_fixture_fact("zero_or_more", path + "/from_card"),
    "to_cardinality": to_cardinality,
    "key": key,
    "guard": guard_,
  }
}

///|
fn prefer_alarm_key(fallback_field : String) -> Json {
  {
    "op": "prefer",
    "inputs": [
      {
        "op": "and",
        "inputs": [
          {
            "op": "eq",
            "from": ["field", "alarm", "res_id"],
            "to": ["field", "device", "id"],
          },
          {
            "op": "eq",
            "from": ["field", "alarm", "tenant_id"],
            "to": ["field", "device", "tenant_id"],
          },
        ],
      },
      {
        "op": "and",
        "inputs": [
          {
            "op": "eq",
            "from": ["field", "alarm", "res_id"],
            "to": ["field", "device", fallback_field],
          },
          {
            "op": "eq",
            "from": ["field", "alarm", "tenant_id"],
            "to": ["field", "device", "tenant_id"],
          },
        ],
      },
    ],
  }
}

///|
fn attr_shape_index(
  rels : Array[Json],
  partial_rels~ : Bool = false,
) -> @index.SemanticIndex raise {
  verify_fixture_index(
    [
      verify_fixture_dataset("alarm"),
      verify_fixture_dataset("device"),
      verify_fixture_dataset("other"),
    ],
    relations=verify_fixture_listing(rels, "/relations", partial=partial_rels),
  )
}

///|
test "primary_attribution_shape validates functional cardinality, non-Or key, guard and missing evidence" {
  let alarm_guard = verify_fixture_fact(
    {
      "op": "comparison",
      "operand": ["field", "alarm", "kind"],
      "operator": "Eq",
      "input": { "kind": "string", "value": "Network" },
    },
    "/relations/main/guard",
  )
  let contract : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "targets",
        "required_subjects": ["device"],
        "bindings": [{ "dataset": "device", "primary_relation": "main" }],
      },
    ],
    "rules": [
      {
        "id": "shape",
        "kind": "primary_attribution_shape",
        "role": "targets",
        "source": "alarm",
        "require_guard": true,
      },
    ],
  }

  let pass_rel = attr_fixture_relation(
    "main",
    "alarm",
    "device",
    to_cardinality=verify_fixture_fact("zero_or_one", "/relations/main/to_card"),
    key=verify_fixture_fact(prefer_alarm_key("serial"), "/relations/main/key"),
    guard_=alarm_guard,
  )
  let passing = verify_fixture_evaluate(attr_shape_index([pass_rel]), contract)[0]
  assert_eq(passing.verdict, Pass)
  assert_eq(passing.coverage, Complete)

  let many_rel = attr_fixture_relation(
    "main",
    "alarm",
    "device",
    to_cardinality=verify_fixture_fact(
      "zero_or_more", "/relations/main/to_card",
    ),
    key=verify_fixture_fact(prefer_alarm_key("serial"), "/relations/main/key"),
    guard_=alarm_guard,
  )
  let many_finding = verify_fixture_evaluate(
      attr_shape_index([many_rel]),
      contract,
    )[0]
  assert_eq(many_finding.verdict, Fail)
  assert_true(
    many_finding.observed is { "issues": ["non_functional_cardinality"], .. },
  )

  let or_key : Json = {
    "op": "or",
    "inputs": [
      {
        "op": "eq",
        "from": ["field", "alarm", "res_id"],
        "to": ["field", "device", "id"],
      },
      {
        "op": "eq",
        "from": ["field", "alarm", "res_id"],
        "to": ["field", "device", "serial"],
      },
    ],
  }
  let or_rel = attr_fixture_relation(
    "main",
    "alarm",
    "device",
    to_cardinality=verify_fixture_fact("zero_or_one", "/relations/main/to_card"),
    key=verify_fixture_fact(or_key, "/relations/main/key"),
    guard_=alarm_guard,
  )
  let or_finding = verify_fixture_evaluate(attr_shape_index([or_rel]), contract)[0]
  assert_eq(or_finding.verdict, Fail)
  assert_true(
    or_finding.observed is { "issues": ["disjunctive_match_key"], .. },
  )

  let no_guard_rel = attr_fixture_relation(
    "main",
    "alarm",
    "device",
    to_cardinality=verify_fixture_fact("zero_or_one", "/relations/main/to_card"),
    key=verify_fixture_fact(prefer_alarm_key("serial"), "/relations/main/key"),
    guard_=verify_fixture_fact(Json::null(), "/relations/main/guard"),
  )
  let no_guard_finding = verify_fixture_evaluate(
      attr_shape_index([no_guard_rel]),
      contract,
    )[0]
  assert_eq(no_guard_finding.verdict, Fail)
  assert_true(no_guard_finding.observed is { "issues": ["guard_absent"], .. })

  let wrong_endpoint = attr_fixture_relation(
    "main",
    "other",
    "device",
    to_cardinality=verify_fixture_fact("zero_or_one", "/relations/main/to_card"),
    key=verify_fixture_fact(
      {
        "op": "eq",
        "from": ["field", "other", "res_id"],
        "to": ["field", "device", "id"],
      },
      "/relations/main/key",
    ),
    guard_=verify_fixture_fact(
      {
        "op": "comparison",
        "operand": ["field", "other", "kind"],
        "operator": "Eq",
        "input": { "kind": "string", "value": "Network" },
      },
      "/relations/main/guard",
    ),
  )
  let wrong_ep_finding = verify_fixture_evaluate(
      attr_shape_index([wrong_endpoint]),
      contract,
    )[0]
  assert_eq(wrong_ep_finding.verdict, Fail)
  assert_true(
    wrong_ep_finding.observed is { "issues": ["endpoint_mismatch"], .. },
  )

  let absent_finding = verify_fixture_evaluate(attr_shape_index([]), contract)[0]
  assert_eq(absent_finding.verdict, Fail)
  assert_eq(absent_finding.observed, { "status": "relation_absent" })

  let unobs_finding = verify_fixture_evaluate(
      attr_shape_index([], partial_rels=true),
      contract,
    )[0]
  assert_eq(unobs_finding.verdict, Unknown)
  assert_eq(unobs_finding.observed, { "status": "relation_unobserved" })

  let opaque_key_rel = attr_fixture_relation(
    "main",
    "alarm",
    "device",
    to_cardinality=verify_fixture_fact(
      { "profile": "test/v1", "raw": "CustomCard" },
      "/relations/main/to_card",
    ),
    key=verify_fixture_fact(
      {
        "op": "prefer",
        "inputs": [
          {
            "op": "eq",
            "from": ["field", "alarm", "res_id"],
            "to": ["field", "device", "id"],
          },
          { "op": "opaque", "profile": "test/v1", "raw": "custom" },
        ],
      },
      "/relations/main/key",
    ),
    guard_=verify_fixture_unknown("/relations/main/guard"),
  )
  let opaque_finding = verify_fixture_evaluate(
      attr_shape_index([opaque_key_rel]),
      contract,
    )[0]
  assert_eq(opaque_finding.verdict, Unknown)
  assert_true(opaque_finding.evidence.any(e => e.reason == Some("opaque_key")))
  assert_true(
    opaque_finding.evidence.any(e => e.reason == Some("opaque_cardinality")),
  )

  let missing_binding_contract : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [{ "id": "targets", "required_subjects": ["device"] }],
    "rules": [
      {
        "id": "shape",
        "kind": "primary_attribution_shape",
        "role": "targets",
        "source": "alarm",
      },
    ],
  }
  let missing_binding = verify_fixture_evaluate(
      attr_shape_index([pass_rel]),
      missing_binding_contract,
    )[0]
  assert_eq(missing_binding.verdict, Fail)
  assert_eq(missing_binding.observed, {
    "status": "missing_binding",
    "slot": "primary_relation",
  })
}

///|
fn attr_grain_device(
  grain_fields : Array[String],
  id_nullable~ : Bool = false,
) -> Json {
  attr_fixture_dataset(
    "device",
    [
      attr_fixture_field(
        "device",
        "id",
        nullable=verify_fixture_fact(
          Json::boolean(id_nullable),
          "/fields/device/id/nullable",
        ),
      ),
      attr_fixture_field("device", "serial"),
      attr_fixture_field("device", "tenant_id"),
    ],
    grain=verify_fixture_fact(
      Json::array(
        grain_fields.map(f => {
          Json::array([
            Json::string("field"),
            Json::string("device"),
            Json::string(f),
          ])
        }),
      ),
      "/datasets/device/grain",
    ),
  )
}

///|
test "relation_target_grain checks subject-side Prefer branches and opaque/unobserved boundaries" {
  let alarm_ds = attr_fixture_dataset(
    "alarm",
    [
      attr_fixture_field("alarm", "res_id"),
      attr_fixture_field("alarm", "tenant_id"),
    ],
    grain=verify_fixture_fact(
      [["field", "alarm", "res_id"]],
      "/datasets/alarm/grain",
    ),
  )
  let contract : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "targets",
        "required_subjects": ["device"],
        "bindings": [{ "dataset": "device", "primary_relation": "main" }],
      },
    ],
    "rules": [
      {
        "id": "target_grain",
        "kind": "relation_target_grain",
        "role": "targets",
        "target_side": "subject",
      },
    ],
  }

  let pass_key : Json = {
    "op": "prefer",
    "inputs": [
      {
        "op": "eq",
        "from": ["field", "alarm", "res_id"],
        "to": ["field", "device", "id"],
      },
      {
        "op": "eq",
        "from": ["field", "alarm", "res_id"],
        "to": ["field", "device", "id"],
      },
    ],
  }
  let pass_rel = attr_fixture_relation(
    "main",
    "alarm",
    "device",
    to_cardinality=verify_fixture_fact("zero_or_one", "/relations/main/to_card"),
    key=verify_fixture_fact(pass_key, "/relations/main/key"),
    guard_=verify_fixture_fact(Json::null(), "/relations/main/guard"),
  )
  let passing = verify_fixture_evaluate(
      verify_fixture_index(
        [alarm_ds, attr_grain_device(["id"])],
        relations=verify_fixture_listing([pass_rel], "/relations"),
      ),
      contract,
    )[0]
  assert_eq(passing.verdict, Pass)

  // Fallback uses serial instead of id -> fails on branch 1
  let fallback_rel = attr_fixture_relation(
    "main",
    "alarm",
    "device",
    to_cardinality=verify_fixture_fact("zero_or_one", "/relations/main/to_card"),
    key=verify_fixture_fact(prefer_alarm_key("serial"), "/relations/main/key"),
    guard_=verify_fixture_fact(Json::null(), "/relations/main/guard"),
  )
  let fallback_fail = verify_fixture_evaluate(
      verify_fixture_index(
        [alarm_ds, attr_grain_device(["id"])],
        relations=verify_fixture_listing([fallback_rel], "/relations"),
      ),
      contract,
    )[0]
  assert_eq(fallback_fail.verdict, Fail)
  assert_true(
    fallback_fail.observed
    is {
      "failures": [
        {
          "relation": "main",
          "branch": 1,
          "missing_grain_fields": ["id"],
          "issue": "grain_not_covered",
          ..
        },
      ],
      ..
    },
  )

  // Empty target grain fails
  let empty_grain = verify_fixture_evaluate(
      verify_fixture_index(
        [alarm_ds, attr_grain_device([])],
        relations=verify_fixture_listing([pass_rel], "/relations"),
      ),
      contract,
    )[0]
  assert_eq(empty_grain.verdict, Fail)
  assert_true(
    empty_grain.observed
    is { "failures": [{ "issue": "empty_target_grain", .. }], .. },
  )

  // Nullable target grain field fails
  let nullable_grain = verify_fixture_evaluate(
      verify_fixture_index(
        [alarm_ds, attr_grain_device(["id"], id_nullable=true)],
        relations=verify_fixture_listing([pass_rel], "/relations"),
      ),
      contract,
    )[0]
  assert_eq(nullable_grain.verdict, Fail)
  assert_true(
    nullable_grain.observed
    is { "failures": [{ "issue": "nullable_grain_field", .. }], .. },
  )

  // Opaque branch leaves verdict Unknown
  let opaque_rel = attr_fixture_relation(
    "main",
    "alarm",
    "device",
    to_cardinality=verify_fixture_fact("zero_or_one", "/relations/main/to_card"),
    key=verify_fixture_fact(
      {
        "op": "prefer",
        "inputs": [
          {
            "op": "eq",
            "from": ["field", "alarm", "res_id"],
            "to": ["field", "device", "id"],
          },
          { "op": "opaque", "profile": "test/v1", "raw": "custom" },
        ],
      },
      "/relations/main/key",
    ),
    guard_=verify_fixture_fact(Json::null(), "/relations/main/guard"),
  )
  let opaque_finding = verify_fixture_evaluate(
      verify_fixture_index(
        [alarm_ds, attr_grain_device(["id"])],
        relations=verify_fixture_listing([opaque_rel], "/relations"),
      ),
      contract,
    )[0]
  assert_eq(opaque_finding.verdict, Unknown)
  assert_eq(opaque_finding.coverage, Partial)
}

///|
test "relation_target_grain checks counterpart-side outgoing/incoming joins and composite tenant grains" {
  let kpi_ds = attr_fixture_dataset(
    "kpi",
    [
      attr_fixture_field("kpi", "res_id"),
      attr_fixture_field("kpi", "tenant_id"),
    ],
    grain=verify_fixture_fact(
      [["field", "kpi", "res_id"]],
      "/datasets/kpi/grain",
    ),
  )
  let host_single = attr_fixture_dataset(
    "host",
    [
      attr_fixture_field("host", "id"),
      attr_fixture_field("host", "native_id"),
      attr_fixture_field("host", "tenant_id"),
    ],
    grain=verify_fixture_fact([["field", "host", "id"]], "/datasets/host/grain"),
  )
  let host_composite = attr_fixture_dataset(
    "host",
    [attr_fixture_field("host", "id"), attr_fixture_field("host", "tenant_id")],
    grain=verify_fixture_fact(
      [["field", "host", "id"], ["field", "host", "tenant_id"]],
      "/datasets/host/grain",
    ),
  )
  let contract : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "kpis",
        "required_subjects": ["kpi"],
        "bindings": [{ "dataset": "kpi", "relations": ["kpi_host"] }],
      },
    ],
    "rules": [
      {
        "id": "host_grain",
        "kind": "relation_target_grain",
        "role": "kpis",
        "target_side": "counterpart",
      },
    ],
  }

  let outgoing_rel = attr_fixture_relation(
    "kpi_host",
    "kpi",
    "host",
    to_cardinality=verify_fixture_fact(
      "zero_or_one", "/relations/kpi_host/to_card",
    ),
    key=verify_fixture_fact(
      {
        "op": "eq",
        "from": ["field", "kpi", "res_id"],
        "to": ["field", "host", "id"],
      },
      "/relations/kpi_host/key",
    ),
    guard_=verify_fixture_fact(Json::null(), "/relations/kpi_host/guard"),
  )
  let incoming_rel = attr_fixture_relation(
    "kpi_host",
    "host",
    "kpi",
    to_cardinality=verify_fixture_fact(
      "zero_or_more", "/relations/kpi_host/to_card",
    ),
    key=verify_fixture_fact(
      {
        "op": "eq",
        "from": ["field", "host", "id"],
        "to": ["field", "kpi", "res_id"],
      },
      "/relations/kpi_host/key",
    ),
    guard_=verify_fixture_fact(Json::null(), "/relations/kpi_host/guard"),
  )
  let weak_incoming = attr_fixture_relation(
    "kpi_host",
    "host",
    "kpi",
    to_cardinality=verify_fixture_fact(
      "zero_or_more", "/relations/kpi_host/to_card",
    ),
    key=verify_fixture_fact(
      {
        "op": "eq",
        "from": ["field", "host", "native_id"],
        "to": ["field", "kpi", "res_id"],
      },
      "/relations/kpi_host/key",
    ),
    guard_=verify_fixture_fact(Json::null(), "/relations/kpi_host/guard"),
  )
  let composite_rel = attr_fixture_relation(
    "kpi_host",
    "kpi",
    "host",
    to_cardinality=verify_fixture_fact(
      "zero_or_one", "/relations/kpi_host/to_card",
    ),
    key=verify_fixture_fact(
      {
        "op": "and",
        "inputs": [
          {
            "op": "eq",
            "from": ["field", "kpi", "res_id"],
            "to": ["field", "host", "id"],
          },
          {
            "op": "eq",
            "from": ["field", "kpi", "tenant_id"],
            "to": ["field", "host", "tenant_id"],
          },
        ],
      },
      "/relations/kpi_host/key",
    ),
    guard_=verify_fixture_fact(Json::null(), "/relations/kpi_host/guard"),
  )

  assert_eq(
    verify_fixture_evaluate(
      verify_fixture_index(
        [kpi_ds, host_single],
        relations=verify_fixture_listing([outgoing_rel], "/relations"),
      ),
      contract,
    )[0].verdict,
    Pass,
  )
  assert_eq(
    verify_fixture_evaluate(
      verify_fixture_index(
        [kpi_ds, host_single],
        relations=verify_fixture_listing([incoming_rel], "/relations"),
      ),
      contract,
    )[0].verdict,
    Pass,
  )
  let weak_finding = verify_fixture_evaluate(
      verify_fixture_index(
        [kpi_ds, host_single],
        relations=verify_fixture_listing([weak_incoming], "/relations"),
      ),
      contract,
    )[0]
  assert_eq(weak_finding.verdict, Fail)
  assert_true(
    weak_finding.observed
    is {
      "failures": [
        { "missing_grain_fields": ["id"], "issue": "grain_not_covered", .. },
      ],
      ..
    },
  )

  // Composite host grain (id, tenant_id) rejects single-column join and accepts composite And join
  let missing_tenant = verify_fixture_evaluate(
      verify_fixture_index(
        [kpi_ds, host_composite],
        relations=verify_fixture_listing([outgoing_rel], "/relations"),
      ),
      contract,
    )[0]
  assert_eq(missing_tenant.verdict, Fail)
  assert_true(
    missing_tenant.observed
    is {
      "failures": [
        {
          "missing_grain_fields": ["tenant_id"],
          "issue": "grain_not_covered",
          ..
        },
      ],
      ..
    },
  )
  assert_eq(
    verify_fixture_evaluate(
      verify_fixture_index(
        [kpi_ds, host_composite],
        relations=verify_fixture_listing([composite_rel], "/relations"),
      ),
      contract,
    )[0].verdict,
    Pass,
  )
}
