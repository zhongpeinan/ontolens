///|
fn kpi_fixture_dataset(
  id : String,
  fields : Array[Json],
  grain~ : Json,
  subjects~ : Json = verify_fixture_fact(
    [{ "entity": "Device", "field": ["field", id, "res_id"] }],
    "/datasets/" + id + "/subjects",
  ),
  clock~ : Json = verify_fixture_fact(
    { "profile": "telora/ontology-knowledge-javascript-v1", "raw": "ts" },
    "/datasets/" + id + "/clock",
  ),
  group_identity~ : Json? = Some(
    verify_fixture_fact(
      {
        "profile": "telora/ontology-knowledge-javascript-v1",
        "raw": { "fields": ["res_id"], "attributes": [] },
      },
      "/datasets/" + id + "/group_identity",
    ),
  ),
  dimensions~ : Json = verify_fixture_listing(
    [],
    "/datasets/" + id + "/dimensions",
  ),
) -> Json {
  let ds = verify_fixture_dataset(id, dimensions~, clock~)
  guard ds is Object(obj) else { abort("expected dataset object") }
  obj["subjects"] = subjects
  obj["grain"] = grain
  obj["fields"] = verify_fixture_listing(fields, "/datasets/" + id + "/fields")
  if group_identity is Some(gi) {
    obj["group_identity"] = gi
  }
  Json::object(obj)
}

///|
fn make_kpi_identity_ds(
  grain_names : Array[String],
  res_nullable~ : Bool = false,
  subjects_count~ : Int32 = 1,
  gi~ : Json? = Some(
    verify_fixture_fact(
      {
        "profile": "telora/ontology-knowledge-javascript-v1",
        "raw": { "fields": ["res_id"], "attributes": [] },
      },
      "/datasets/kpi/group_identity",
    ),
  ),
) -> Json {
  let subjects_arr : Array[Json] = []
  for i in 0..<subjects_count {
    subjects_arr.push({
      "entity": "Role" + i.to_string(),
      "field": ["field", "kpi", "res_id"],
    })
  }
  let grain_arr = grain_names.map(f => {
    Json::array([Json::string("field"), Json::string("kpi"), Json::string(f)])
  })
  kpi_fixture_dataset(
    "kpi",
    [
      attr_fixture_field(
        "kpi",
        "res_id",
        nullable=verify_fixture_fact(
          Json::boolean(res_nullable),
          "/fields/kpi/res_id/nullable",
        ),
      ),
      attr_fixture_field("kpi", "ts"),
      attr_fixture_field("kpi", "tenant_id"),
    ],
    grain=verify_fixture_fact(Json::array(grain_arr), "/datasets/kpi/grain"),
    subjects=verify_fixture_fact(
      Json::array(subjects_arr),
      "/datasets/kpi/subjects",
    ),
    group_identity=gi,
  )
}

///|
test "kpi_identity enforces non-null grain, clock/resource presence, group_identity separation, and polymorphic null" {
  let contract_base : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "kpis",
        "required_subjects": ["kpi"],
        "bindings": [
          {
            "dataset": "kpi",
            "resource_field": "res_id",
            "tenant_field": "tenant_id",
          },
        ],
      },
    ],
    "rules": [{ "id": "id", "kind": "kpi_identity", "role": "kpis" }],
  }
  let contract_strict : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "kpis",
        "required_subjects": ["kpi"],
        "bindings": [
          {
            "dataset": "kpi",
            "resource_field": "res_id",
            "tenant_field": "tenant_id",
          },
        ],
      },
    ],
    "rules": [
      {
        "id": "id",
        "kind": "kpi_identity",
        "role": "kpis",
        "forbid_tenant_in_grain": true,
      },
    ],
  }

  // 1. Clean single-subject KPI passes
  assert_eq(
    verify_fixture_evaluate(
      verify_fixture_index([make_kpi_identity_ds(["res_id", "ts"])]),
      contract_base,
    )[0].verdict,
    Pass,
  )

  // 2. Polymorphic KPI (2 subjects) with null group_identity passes
  assert_eq(
    verify_fixture_evaluate(
      verify_fixture_index([
        make_kpi_identity_ds(
          ["res_id", "ts"],
          subjects_count=2,
          gi=Some(
            verify_fixture_fact(Json::null(), "/datasets/kpi/group_identity"),
          ),
        ),
      ]),
      contract_base,
    )[0].verdict,
    Pass,
  )

  // 3. Single-subject KPI with null group_identity fails
  let single_null_gi = verify_fixture_evaluate(
      verify_fixture_index([
        make_kpi_identity_ds(
          ["res_id", "ts"],
          gi=Some(
            verify_fixture_fact(Json::null(), "/datasets/kpi/group_identity"),
          ),
        ),
      ]),
      contract_base,
    )[0]
  assert_eq(single_null_gi.verdict, Fail)
  assert_true(
    single_null_gi.observed is { "issues": ["missing_group_identity"], .. },
  )

  // 4. Missing clock, missing resource, nullable grain field
  let missing_clk = verify_fixture_evaluate(
      verify_fixture_index([make_kpi_identity_ds(["res_id"])]),
      contract_base,
    )[0]
  assert_eq(missing_clk.verdict, Fail)
  assert_true(
    missing_clk.observed is { "issues": ["missing_clock_in_grain"], .. },
  )

  let missing_res = verify_fixture_evaluate(
      verify_fixture_index([make_kpi_identity_ds(["ts"])]),
      contract_base,
    )[0]
  assert_eq(missing_res.verdict, Fail)
  assert_true(
    missing_res.observed
    is {
      "issues": ["group_identity_not_in_grain", "missing_resource_in_grain"],
      ..
    },
  )

  let nullable_res = verify_fixture_evaluate(
      verify_fixture_index([
        make_kpi_identity_ds(["res_id", "ts"], res_nullable=true),
      ]),
      contract_base,
    )[0]
  assert_eq(nullable_res.verdict, Fail)
  assert_true(
    nullable_res.observed
    is {
      "issues": ["nullable_grain_field", "nullable_group_identity_field"],
      ..
    },
  )

  // 5. Clock or tenant leaking into group_identity.fields or attributes fails
  let leaky_gi = verify_fixture_evaluate(
      verify_fixture_index([
        make_kpi_identity_ds(
          ["res_id", "ts"],
          gi=Some(
            verify_fixture_fact(
              {
                "profile": "telora/ontology-knowledge-javascript-v1",
                "raw": {
                  "fields": ["res_id", "ts"],
                  "attributes": ["tenant_id"],
                },
              },
              "/datasets/kpi/group_identity",
            ),
          ),
        ),
      ]),
      contract_base,
    )[0]
  assert_eq(leaky_gi.verdict, Fail)
  assert_true(
    leaky_gi.observed
    is {
      "issues": [
        "clock_in_group_identity",
        "tenant_in_group_identity_attributes",
      ],
      ..
    },
  )

  // 6. forbid_tenant_in_grain flags tenant_id in grain and passes when removed
  let with_tenant = verify_fixture_evaluate(
      verify_fixture_index([make_kpi_identity_ds(["res_id", "tenant_id", "ts"])]),
      contract_strict,
    )[0]
  assert_eq(with_tenant.verdict, Fail)
  assert_true(
    with_tenant.observed is { "issues": ["redundant_tenant_in_grain"], .. },
  )
  assert_eq(
    verify_fixture_evaluate(
      verify_fixture_index([make_kpi_identity_ds(["res_id", "ts"])]),
      contract_strict,
    )[0].verdict,
    Pass,
  )

  // 7. Omitted group_identity produces Unknown
  let omitted_gi = verify_fixture_evaluate(
      verify_fixture_index([make_kpi_identity_ds(["res_id", "ts"], gi=None)]),
      contract_base,
    )[0]
  assert_eq(omitted_gi.verdict, Unknown)
  assert_eq(omitted_gi.coverage, Partial)
}

///|
fn tenant_lineage_index(
  host_to_tenant : Bool,
  partial_rels~ : Bool = false,
  filterable~ : Json = verify_fixture_fact(
    true, "/dimensions/kpi/tenant_id/filterable",
  ),
  outgoing_host_rel~ : Bool = true,
) -> @index.SemanticIndex raise {
  let dim = verify_fixture_dimension(
    "kpi",
    "tenant_id",
    verify_fixture_fact(false, "/dimensions/kpi/tenant_id/groupable"),
  )
  guard dim is Object(dim_obj) else { abort("expected dimension object") }
  dim_obj["filterable"] = filterable
  let kpi_ds = kpi_fixture_dataset(
    "kpi",
    [attr_fixture_field("kpi", "res_id"), attr_fixture_field("kpi", "ts")],
    grain=verify_fixture_fact(
      [["field", "kpi", "res_id"], ["field", "kpi", "ts"]],
      "/datasets/kpi/grain",
    ),
    dimensions=verify_fixture_listing(
      [Json::object(dim_obj)],
      "/dimensions/kpi",
    ),
  )
  let host_ds = verify_fixture_dataset("host")
  let tenant_ds = verify_fixture_dataset("tenant")
  let rels : Array[Json] = [
    attr_fixture_relation(
      "kpi_host",
      if outgoing_host_rel {
        "kpi"
      } else {
        "host"
      },
      if outgoing_host_rel {
        "host"
      } else {
        "kpi"
      },
      to_cardinality=verify_fixture_fact(
        "zero_or_one", "/relations/kpi_host/to_card",
      ),
      key=verify_fixture_fact(
        if outgoing_host_rel {
          {
            "op": "eq",
            "from": ["field", "kpi", "res_id"],
            "to": ["field", "host", "id"],
          }
        } else {
          {
            "op": "eq",
            "from": ["field", "host", "id"],
            "to": ["field", "kpi", "res_id"],
          }
        },
        "/relations/kpi_host/key",
      ),
      guard_=verify_fixture_fact(Json::null(), "/relations/kpi_host/guard"),
    ),
  ]
  if host_to_tenant {
    rels.push(
      attr_fixture_relation(
        "host_tenant",
        "host",
        "tenant",
        to_cardinality=verify_fixture_fact(
          "zero_or_one", "/relations/host_tenant/to_card",
        ),
        key=verify_fixture_fact(
          {
            "op": "eq",
            "from": ["field", "host", "tenant_id"],
            "to": ["field", "tenant", "id"],
          },
          "/relations/host_tenant/key",
        ),
        guard_=verify_fixture_fact(Json::null(), "/relations/host_tenant/guard"),
      ),
    )
  }
  verify_fixture_index(
    [kpi_ds, host_ds, tenant_ds],
    relations=verify_fixture_listing(rels, "/relations", partial=partial_rels),
  )
}

///|
test "tenant_lineage checks host->tenant witness under partial/complete coverage and tenant filterability" {
  let contract : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "kpis",
        "required_subjects": ["kpi"],
        "bindings": [
          {
            "dataset": "kpi",
            "relations": ["kpi_host"],
            "tenant_dimension": "tenant_id",
          },
        ],
      },
    ],
    "rules": [
      {
        "id": "lineage",
        "kind": "tenant_lineage",
        "role": "kpis",
        "tenant_dataset": "tenant",
        "require_host_path": true,
        "require_tenant_filterable": true,
      },
    ],
  }

  // Witness succeeds even when relations listing is Partial (both outgoing and incoming KPI<->Host)
  assert_eq(
    verify_fixture_evaluate(
      tenant_lineage_index(true, partial_rels=true),
      contract,
    )[0].verdict,
    Pass,
  )
  assert_eq(
    verify_fixture_evaluate(
      tenant_lineage_index(true, partial_rels=true, outgoing_host_rel=false),
      contract,
    )[0].verdict,
    Pass,
  )

  // Missing host->tenant fails under Complete and is Unknown under Partial
  let missing_complete = verify_fixture_evaluate(
      tenant_lineage_index(false, partial_rels=false),
      contract,
    )[0]
  assert_eq(missing_complete.verdict, Fail)
  assert_true(
    missing_complete.observed
    is { "issues": ["missing_host_tenant_relation"], .. },
  )

  let missing_partial = verify_fixture_evaluate(
      tenant_lineage_index(false, partial_rels=true),
      contract,
    )[0]
  assert_eq(missing_partial.verdict, Unknown)
  assert_eq(missing_partial.coverage, Partial)

  // Non-filterable tenant dimension fails; unknown filterable leaves Unknown
  let not_filterable = verify_fixture_evaluate(
      tenant_lineage_index(
        true,
        partial_rels=true,
        filterable=verify_fixture_fact(
          false, "/dimensions/kpi/tenant_id/filterable",
        ),
      ),
      contract,
    )[0]
  assert_eq(not_filterable.verdict, Fail)
  assert_true(
    not_filterable.observed is { "issues": ["tenant_not_filterable"], .. },
  )

  let unobs_filterable = verify_fixture_evaluate(
      tenant_lineage_index(
        true,
        partial_rels=true,
        filterable=verify_fixture_unknown(
          "/dimensions/kpi/tenant_id/filterable",
        ),
      ),
      contract,
    )[0]
  assert_eq(unobs_filterable.verdict, Unknown)

  // Contract validation rejects require_host_path: false + require_tenant_filterable: false
  let invalid_contract : Json = {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [{ "id": "kpis", "required_subjects": ["kpi"] }],
    "rules": [
      {
        "id": "lineage",
        "kind": "tenant_lineage",
        "role": "kpis",
        "tenant_dataset": "tenant",
        "require_host_path": false,
        "require_tenant_filterable": false,
      },
    ],
  }
  assert_true(parse_contract(invalid_contract.stringify()) is Invalid(_))
}
