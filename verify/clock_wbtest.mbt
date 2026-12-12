///|
fn clock_fixture_evaluate(
  clock : Json,
  operators : Json,
  with_binding~ : Bool = true,
) -> Finding raise {
  let dataset = verify_fixture_dataset(
    "kpi",
    clock~,
    dimensions=verify_fixture_listing(
      [
        verify_fixture_dimension(
          "kpi",
          "ts",
          verify_fixture_fact(false, "/dimensions/ts/groupable"),
          operators~,
        ),
      ],
      "/dimensions",
    ),
  )
  let bindings : Array[Json] = if with_binding {
    [{ "dataset": "kpi", "clock_dimension": "ts" }]
  } else {
    []
  }
  verify_fixture_evaluate(verify_fixture_index([dataset]), {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "kpis",
        "required_subjects": ["kpi"],
        "bindings": Json::array(bindings),
      },
    ],
    "rules": [
      {
        "id": "clock",
        "kind": "kpi_clock",
        "role": "kpis",
        "required_operators": ["lt", "ge"],
      },
    ],
  })[0]
}

///|
test "KPI clock compares against contract operators and reports the missing token" {
  let clock = verify_fixture_fact(
    { "profile": "fixture/clock", "raw": "ts" },
    "/datasets/kpi/clock",
  )
  let actual = verify_fixture_fact(["eq", "ge", "lt"], "/dimensions/ts/ops")
  let passing = clock_fixture_evaluate(clock, actual)
  assert_eq(passing.verdict, Pass)
  assert_eq(passing.expected, {
    "dimension": "ts",
    "required_operators": ["ge", "lt"],
  })
  assert_eq(passing.observed, {
    "status": "present",
    "operators": ["eq", "ge", "lt"],
    "missing_operators": [],
  })
  let failing = clock_fixture_evaluate(
    clock,
    verify_fixture_fact(["eq", "ge"], "/dimensions/ts/ops"),
  )
  assert_eq(failing.verdict, Fail)
  assert_eq(failing.observed, {
    "status": "present",
    "operators": ["eq", "ge"],
    "missing_operators": ["lt"],
  })
  assert_true(failing.evidence.any(e => e.path.raw == "/dimensions/ts/ops"))
}

///|
test "KPI clock preserves distinct missing declaration, missing operators and deleted binding" {
  let known = verify_fixture_fact(
    { "profile": "fixture/clock", "raw": "ts" },
    "/datasets/kpi/clock",
  )
  let clock_unavailable = verify_fixture_unknown("/datasets/kpi/clock")
  let ops_unavailable = verify_fixture_unknown("/dimensions/ts/ops")
  let ops_known = verify_fixture_fact(["ge", "lt"], "/dimensions/ts/ops")
  let unavailable_clock = clock_fixture_evaluate(clock_unavailable, ops_known)
  assert_eq(unavailable_clock.verdict, Unknown)
  assert_eq(unavailable_clock.observed, { "status": "clock_unobserved" })
  assert_true(
    unavailable_clock.evidence.any(e => {
      e.path.raw == "/datasets/kpi/clock" && e.reason == Some("redacted")
    }),
  )
  let absent_clock = clock_fixture_evaluate(
    verify_fixture_fact(Json::null(), "/datasets/kpi/clock"),
    ops_known,
  )
  assert_eq(absent_clock.verdict, Fail)
  assert_eq(absent_clock.observed, { "status": "clock_absent" })
  let unavailable_operators = clock_fixture_evaluate(known, ops_unavailable)
  assert_eq(unavailable_operators.verdict, Unknown)
  assert_eq(unavailable_operators.observed, { "status": "operators_unobserved" })
  assert_true(
    unavailable_operators.evidence.any(e => {
      e.path.raw == "/dimensions/ts/ops" && e.reason == Some("redacted")
    }),
  )
  let deleted = clock_fixture_evaluate(known, ops_known, with_binding=false)
  assert_eq(deleted.verdict, Fail)
  assert_eq(deleted.observed, {
    "status": "missing_binding",
    "slot": "clock_dimension",
  })
}
