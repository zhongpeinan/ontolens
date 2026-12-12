///|
fn verify_fixture_dimension(
  dataset : String,
  id : String,
  groupable : Json,
  operators~ : Json = verify_fixture_fact([], "/operators"),
) -> Json {
  let path = "/dimensions/" + id
  let none = verify_fixture_fact(Json::null(), path)
  {
    "id": ["dimension", dataset, id],
    "at": [path],
    "persistent_id": none,
    "symbol": verify_fixture_fact(Json::string(id), path),
    "source_field": none,
    "output_type": verify_fixture_fact("string", path),
    "groupable": groupable,
    "filterable": verify_fixture_fact(true, path),
    "projectable": verify_fixture_fact(true, path),
    "operators": operators,
    "utc_bucket": none,
  }
}

///|
fn vendor_fixture_contract(
  subjects : Array[Json],
  bindings : Array[Json],
) -> Json {
  {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "devices",
        "required_subjects": Json::array(subjects),
        "bindings": Json::array(bindings),
      },
    ],
    "rules": [{ "id": "vendor", "kind": "vendor_groupable", "role": "devices" }],
  }
}

///|
test "vendor distinguishes absent, unobserved, unknown groupability, false and true" {
  let contract = vendor_fixture_contract(["device"], [
    { "dataset": "device", "vendor_dimension": "maker" },
  ])
  let present_true = verify_fixture_dimension(
    "device",
    "maker",
    verify_fixture_fact(true, "/dimensions/maker/groupable"),
  )
  let present_false = verify_fixture_dimension(
    "device",
    "maker",
    verify_fixture_fact(false, "/dimensions/maker/groupable"),
  )
  let present_unknown = verify_fixture_dimension(
    "device",
    "maker",
    verify_fixture_unknown("/dimensions/maker/groupable"),
  )
  let cases : Array[(Array[Json], Bool, Verdict, Json, String, String?)] = [
    ([], false, Fail, { "status": "absent" }, "/dimensions", None),
    (
      [],
      true,
      Unknown,
      { "status": "unobserved" },
      "/dimensions",
      Some("redacted"),
    ),
    (
      [present_false],
      false,
      Fail,
      { "status": "present", "groupable": false },
      "/dimensions/maker/groupable",
      None,
    ),
    (
      [present_unknown],
      false,
      Unknown,
      { "status": "present", "groupable": Json::null() },
      "/dimensions/maker/groupable",
      Some("redacted"),
    ),
    (
      [present_true],
      false,
      Pass,
      { "status": "present", "groupable": true },
      "/dimensions/maker/groupable",
      None,
    ),
  ]
  for (dimensions, partial, verdict, observed, path, reason) in cases {
    let index = verify_fixture_index([
      verify_fixture_dataset(
        "device",
        dimensions=verify_fixture_listing(dimensions, "/dimensions", partial~),
      ),
    ])
    let finding = verify_fixture_evaluate(index, contract)[0]
    assert_eq(finding.verdict, verdict)
    assert_eq(finding.observed, observed)
    assert_true(
      finding.evidence.any(e => e.path.raw == path && e.reason == reason),
    )
  }
}

///|
test "vendor adds a device family through configuration and catches a deleted binding" {
  let index = verify_fixture_index([
    verify_fixture_dataset(
      "device",
      dimensions=verify_fixture_listing(
        [
          verify_fixture_dimension(
            "device",
            "maker",
            verify_fixture_fact(true, "/manufacturer/groupable"),
          ),
        ],
        "/dimensions/device",
      ),
    ),
    verify_fixture_dataset(
      "new_family",
      dimensions=verify_fixture_listing(
        [
          verify_fixture_dimension(
            "new_family",
            "brand",
            verify_fixture_fact(true, "/brand/groupable"),
          ),
        ],
        "/dimensions/new_family",
      ),
    ),
  ])
  let original : Array[Json] = [
    { "dataset": "device", "vendor_dimension": "maker" },
  ]
  let expanded : Array[Json] = [
    { "dataset": "device", "vendor_dimension": "maker" },
    { "dataset": "new_family", "vendor_dimension": "brand" },
  ]
  let baseline = verify_fixture_evaluate(
    index,
    vendor_fixture_contract(["device"], original),
  )
  assert_eq(baseline.map(f => f.verdict), [Pass])
  let configured = verify_fixture_evaluate(
    index,
    vendor_fixture_contract(["device", "new_family"], expanded),
  )
  assert_eq(configured.map(f => f.verdict), [Pass, Pass])
  let deleted = verify_fixture_evaluate(
    index,
    vendor_fixture_contract(["device", "new_family"], original),
  )
  assert_eq(deleted.map(f => f.verdict), [Pass, Fail])
  assert_true(
    deleted[1].subject is Some(subject) && subject.dataset_id == "new_family",
  )
  assert_eq(deleted[1].observed, {
    "status": "missing_binding",
    "slot": "vendor_dimension",
  })
  assert_true(
    deleted[1].evidence.any(e => e.path.raw == "/roles/0/required_subjects/1"),
  )
}
