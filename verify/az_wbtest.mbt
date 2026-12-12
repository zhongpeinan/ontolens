///|
fn verify_fixture_fact(value : Json, path : String) -> Json {
  { "state": "known", "value": value, "at": [path] }
}

///|
fn verify_fixture_unknown(path : String) -> Json {
  { "state": "unavailable", "reason": "redacted", "at": [path] }
}

///|
fn verify_fixture_listing(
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
      "reason": reason,
    }
  } else {
    { "coverage": "complete", "items": Json::array(items), "at": [path] }
  }
}

///|
fn verify_fixture_dataset(
  id : String,
  dimensions~ : Json = verify_fixture_listing([], "/dimensions"),
  clock~ : Json = verify_fixture_fact(Json::null(), "/clock"),
) -> Json {
  let path = "/datasets/" + id
  let none = verify_fixture_fact(Json::null(), path)
  {
    "id": ["dataset", id],
    "at": [path],
    "persistent_id": none,
    "symbol": verify_fixture_fact(Json::string(id), path),
    "kind": verify_fixture_fact("entity", path),
    "source": none,
    "subjects": verify_fixture_fact([], path),
    "grain": verify_fixture_fact([], path),
    "scope": none,
    "parent": none,
    "clock": clock,
    "fields": {
      "coverage": "unavailable",
      "items": [],
      "reason": "omitted",
      "at": [path],
    },
    "dimensions": dimensions,
    "measures": verify_fixture_listing([], path),
  }
}

///|
fn verify_fixture_index(
  datasets : Array[Json],
  relations~ : Json = verify_fixture_listing([], "/relations"),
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
    "relations": relations,
    "links": verify_fixture_listing([], "/links"),
  }
  let decoded = @codec.decode_str(snapshot.stringify())
  guard decoded.value() is Some(validated) else {
    fail("invalid snapshot fixture: " + @debug.to_string(decoded.diagnostics()))
  }
  @index.SemanticIndex::new(validated)
}

///|
fn verify_fixture_evaluate(
  index : @index.SemanticIndex,
  contract : Json,
) -> ReadOnlyArray[Finding] raise {
  guard parse_contract(contract.stringify()) is Parsed(parsed) else {
    fail("invalid contract fixture")
  }
  evaluate(index, parsed)
}

///|
fn az_fixture_edge(
  id : String,
  role : String,
  hub_field : String,
  participant~ : String = "device",
  reversed~ : Bool = false,
  cardinality~ : String = "one",
  key_unavailable~ : Bool = false,
  guarded~ : Bool = false,
) -> Json {
  let path = "/relations/" + id
  let (from, to, from_role, to_role) = if reversed {
    (participant, "hub", "id", role)
  } else {
    ("hub", participant, role, "id")
  }
  let hub_key : Json = ["field", "hub", hub_field]
  let device_key : Json = ["field", participant, "id"]
  let (from_key, to_key) = if reversed {
    (device_key, hub_key)
  } else {
    (hub_key, device_key)
  }
  let key = if key_unavailable {
    verify_fixture_unknown(path + "/key")
  } else {
    verify_fixture_fact(
      { "op": "eq", "from": from_key, "to": to_key },
      path + "/key",
    )
  }
  let guard_ = if guarded {
    verify_fixture_fact(
      {
        "op": "comparison",
        "operand": hub_key,
        "operator": "eq",
        "input": { "kind": "string", "value": "active" },
      },
      path + "/guard",
    )
  } else {
    verify_fixture_fact(Json::null(), path + "/guard")
  }
  {
    "id": ["relation", id],
    "at": [path],
    "persistent_id": verify_fixture_fact(Json::null(), path + "/persistent_id"),
    "from": verify_fixture_fact(["dataset", from], path + "/from"),
    "to": verify_fixture_fact(["dataset", to], path + "/to"),
    "from_role": verify_fixture_fact(
      Json::string(from_role),
      path + "/from_role",
    ),
    "to_role": verify_fixture_fact(Json::string(to_role), path + "/to_role"),
    "from_cardinality": verify_fixture_fact(
      Json::string(cardinality),
      path + "/from_cardinality",
    ),
    "to_cardinality": verify_fixture_fact(
      "zero_or_more",
      path + "/to_cardinality",
    ),
    "guard": guard_,
    "key": key,
  }
}

///|
fn az_fixture_evaluate(
  edges : Array[Json],
  partial~ : Bool = false,
  reason~ : String = "redacted",
  profile~ : String = "fixture",
  scope~ : Json? = None,
) -> ReadOnlyArray[Finding] raise {
  let index = verify_fixture_index(
    [
      verify_fixture_dataset("hub"),
      verify_fixture_dataset("device"),
      verify_fixture_dataset("unrelated"),
    ],
    relations=verify_fixture_listing(edges, "/relations", partial~, reason~),
    profile~,
  )
  verify_fixture_evaluate(index, az_fixture_contract(scope~))
}

///|
fn az_fixture_contract(scope~ : Json? = None) -> Json {
  let rules : Array[Json] = [
    {
      "id": "coverage",
      "kind": "az_coverage",
      "role": "participants",
      "hub": "hub",
      "a_role": "a",
      "z_role": "z",
    },
    {
      "id": "parity",
      "kind": "az_parity",
      "role": "participants",
      "hub": "hub",
      "a_role": "a",
      "z_role": "z",
      "field_pairs": [{ "a": "a_key", "z": "z_key" }],
    },
  ]
  if scope is Some(value) {
    for rule in rules {
      if rule is Object(fields) {
        fields["scope"] = value
      }
    }
  }
  {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "participants",
        "required_subjects": ["device", "unrelated"],
        "exclusions": ["unrelated"],
      },
    ],
    "rules": Json::array(rules),
  }
}

///|
test "A/Z checks swap fields in keys and guards and preserve parallel pairs" {
  let findings = az_fixture_evaluate([
    az_fixture_edge("a1", "a", "a_key", guarded=true),
    az_fixture_edge("z1", "z", "z_key", guarded=true),
    az_fixture_edge("a2", "a", "a_key", guarded=true),
    az_fixture_edge("z2", "z", "z_key", guarded=true),
    az_fixture_edge("other", "a", "a_key", participant="unrelated"),
  ])
  assert_eq(findings.map(f => f.verdict), [
    Pass,
    NotApplicable,
    Pass,
    NotApplicable,
  ])
  assert_eq(findings[2].observed, {
    "a_count": 2,
    "z_count": 2,
    "unmatched_z": [],
  })
}

///|
test "A/Z coverage still checks subjects when both endpoints are removed" {
  let findings = az_fixture_evaluate([])
  assert_eq(findings.map(f => f.verdict), [
    Fail,
    NotApplicable,
    Pass,
    NotApplicable,
  ])
  assert_true(findings[0].evidence.any(e => e.path.raw == "/relations"))
}

///|
test "A/Z missing Z reports counterpart ownership, roles, key and evidence" {
  let findings = az_fixture_evaluate([az_fixture_edge("a1", "a", "a_key")])
  assert_eq(findings[0].verdict, Pass)
  let parity = findings[2]
  assert_eq(parity.verdict, Fail)
  assert_true(parity.subject is Some(subject) && subject.dataset_id == "device")
  assert_true(
    parity.expected
    is {
      "missing_z": [
        {
          "a_relation": "a1",
          "expected_z": {
            "from": ["dataset", "hub"],
            "to": ["dataset", "device"],
            "from_role": "z",
            "key": { "from": ["field", "hub", "z_key"], .. },
            ..
          },
          ..
        },
      ],
      ..
    },
  )
  assert_true(parity.evidence.any(e => e.path.raw == "/relations/a1/key"))
}

///|
test "A/Z parity detects duplicates, wrong keys, reversed ownership, cardinality and lost guards" {
  let a = az_fixture_edge("a1", "a", "a_key")
  let z = az_fixture_edge("z1", "z", "z_key")
  for
    edges in [
      [a, az_fixture_edge("a2", "a", "a_key"), z],
      [a, az_fixture_edge("z1", "z", "a_key")],
      [a, az_fixture_edge("z1", "z", "z_key", reversed=true)],
      [a, az_fixture_edge("z1", "z", "z_key", cardinality="zero_or_one")],
      [a, az_fixture_edge("z1", "z", "z_key", guarded=true)],
    ] {
    let findings = az_fixture_evaluate(edges)
    assert_eq(findings[0].verdict, Pass)
    assert_eq(findings[2].verdict, Fail)
  }
}

///|
test "A/Z partial inventory and unavailable keys leave parity unknown" {
  let a = az_fixture_edge("a1", "a", "a_key")
  let z = az_fixture_edge("z1", "z", "z_key")
  let partial = az_fixture_evaluate([a, z], partial=true)
  assert_eq(partial[0].verdict, Pass)
  assert_eq(partial[2].verdict, Unknown)
  assert_eq(partial[2].coverage, Partial)
  let missing = az_fixture_evaluate([
    a,
    az_fixture_edge("z1", "z", "z_key", key_unavailable=true),
  ])
  assert_eq(missing[0].verdict, Pass)
  assert_eq(missing[2].verdict, Unknown)
  assert_true(
    missing[2].evidence.any(e => {
      e.path.raw == "/relations/z1/key" && e.reason == Some("redacted")
    }),
  )
  let unseen = az_fixture_evaluate([], partial=true)
  assert_eq(unseen[0].verdict, Unknown)
  assert_eq(unseen[2].verdict, Unknown)
}

///|
test "A/Z complete endpoint counts prove imbalance despite an unavailable key" {
  let findings = az_fixture_evaluate([
    az_fixture_edge("a1", "a", "a_key", key_unavailable=true),
  ])
  assert_eq(findings[0].verdict, Pass)
  assert_eq(findings[2].verdict, Fail)
  assert_eq(findings[2].coverage, Partial)
  assert_eq(findings[2].observed, {
    "a_count": 1,
    "z_count": 0,
    "unmatched_z": [],
  })
}

///|
test "A/Z published scope closes the Telora relation listing" {
  let profile = telora_v1_profile
  let a = az_fixture_edge("a1", "a", "a_key")
  let z = az_fixture_edge("z1", "z", "z_key")
  for
    (edges, coverage, parity) in [
      ([], Fail, Pass),
      ([a], Pass, Fail),
      ([a, z], Pass, Pass),
    ] {
    let findings = az_fixture_evaluate(
      edges,
      partial=true,
      reason="unsupported",
      profile~,
      scope=Some("published"),
    )
    assert_eq(findings[0].verdict, coverage)
    assert_eq(findings[2].verdict, parity)
    assert_eq(findings[0].coverage, Complete)
    assert_eq(findings[2].coverage, Complete)
    assert_true(findings[0].expected is { "scope": "published", .. })
    assert_true(findings[2].expected is { "scope": "published", .. })
    assert_true(
      findings[2].evidence.any(e => {
        e.path.raw == "/relations" && e.reason == Some("unsupported")
      }),
    )
  }
  for
    (profile, reason, scope) in [
      (profile, "unsupported", None),
      (profile, "unsupported", Some(Json::string("model"))),
      (profile, "redacted", Some(Json::string("published"))),
      ("fixture", "unsupported", Some(Json::string("published"))),
    ] {
    let findings = az_fixture_evaluate(
      [],
      partial=true,
      reason~,
      profile~,
      scope~,
    )
    assert_eq(findings[0].verdict, Unknown)
    assert_eq(findings[2].verdict, Unknown)
    assert_eq(findings[2].coverage, Partial)
  }
}

///|
test "A/Z published scope preserves unresolved endpoint facts" {
  let a = az_fixture_edge("a1", "a", "a_key")
  let z = az_fixture_edge("z1", "z", "z_key")
  guard z is Object(fields) else { fail("expected relation object") }
  let profile = telora_v1_profile
  let reason = "unsupported"
  let scope = Some(Json::string("published"))
  for
    (fact, expected_coverage) in [
      ("from_role", Unknown),
      ("from", Unknown),
      ("key", Pass),
    ] {
    let relation = fields.copy()
    let path = "/relations/z1/" + fact
    relation[fact] = verify_fixture_unknown(path)
    let edges = if fact == "key" {
      [a, Json::object(relation)]
    } else {
      [Json::object(relation)]
    }
    let findings = az_fixture_evaluate(
      edges,
      partial=true,
      profile~,
      reason~,
      scope~,
    )
    assert_eq(findings[0].verdict, expected_coverage)
    assert_eq(findings[2].verdict, Unknown)
    assert_eq(findings[2].coverage, Partial)
    assert_true(
      findings[2].evidence.any(e => {
        e.path.raw == path && e.reason == Some("redacted")
      }),
    )
  }
}

///|
test "A/Z contract rejects invalid scopes at the property" {
  for scope in [Json::string("artifact"), Json::null()] {
    let contract = az_fixture_contract(scope=Some(scope))
    guard parse_contract(contract.stringify()) is Invalid(diagnostics) else {
      fail("expected invalid A/Z scope")
    }
    assert_eq(diagnostics[0].code, "invalid_contract")
    assert_eq(diagnostics[0].path.raw, "/rules/0/scope")
  }
}
