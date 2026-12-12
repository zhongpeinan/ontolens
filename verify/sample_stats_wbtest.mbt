///|
fn sample_fixture_field(
  owner : String,
  id : String,
  nullable~ : Json = verify_fixture_fact(
    false,
    "/fields/" + owner + "/" + id + "/nullable",
  ),
  time~ : Json? = None,
) -> Json {
  let f = attr_fixture_field(owner, id, nullable~)
  guard f is Object(obj) else { abort("expected field object") }
  if time is Some(t) {
    obj["time"] = t
  }
  Json::object(obj)
}

///|
fn sample_fixture_dataset(
  samples~ : Json?,
  clock~ : Json = verify_fixture_fact(
    { "profile": "telora/ontology-knowledge-javascript-v1", "raw": "ts" },
    "/datasets/kpi/clock",
  ),
  grain~ : Json = verify_fixture_fact(
    [["field", "kpi", "res_id"], ["field", "kpi", "ts"]],
    "/datasets/kpi/grain",
  ),
  ts_time~ : Json? = Some(
    verify_fixture_fact(
      {
        "profile": "telora/ontology-knowledge-javascript-v1",
        "raw": { "encoding": "Rfc3339Text", "semantics": "Utc" },
      },
      "/fields/kpi/ts/time",
    ),
  ),
  res_nullable~ : Bool = false,
  group_identity~ : Json = verify_fixture_fact(
    Json::null(),
    "/datasets/kpi/group_identity",
  ),
) -> Json {
  let ds = kpi_fixture_dataset(
    "kpi",
    [
      sample_fixture_field(
        "kpi",
        "res_id",
        nullable=verify_fixture_fact(
          Json::boolean(res_nullable),
          "/fields/kpi/res_id/nullable",
        ),
      ),
      sample_fixture_field("kpi", "ts", time=ts_time),
      sample_fixture_field("kpi", "cpu_usage"),
    ],
    grain~,
    clock~,
    group_identity=Some(group_identity),
  )
  guard ds is Object(obj) else { abort("expected dataset object") }
  if samples is Some(s) {
    obj["samples"] = s
  }
  Json::object(obj)
}

///|
fn sample_stats_contract(required_summaries : Array[String]) -> Json {
  {
    "format": "ontolens.contract",
    "version": 1,
    "roles": [
      {
        "id": "metrics",
        "required_subjects": ["kpi"],
        "bindings": [{ "dataset": "kpi", "sample_field": "cpu_usage" }],
      },
    ],
    "rules": [
      {
        "id": "cpu_stats",
        "kind": "sample_statistics",
        "role": "metrics",
        "required_primary": "Mean",
        "required_summaries": Json::array(required_summaries.map(Json::string)),
      },
    ],
  }
}

///|
fn make_samples_fact(
  field : String,
  primary : String,
  summaries : Array[String],
) -> Json {
  verify_fixture_fact(
    {
      "profile": "telora/ontology-knowledge-javascript-v1",
      "raw": [
        {
          "field": field,
          "definition": {
            "name": "cpu_utilization",
            "primary": primary,
            "summaries": Json::array(summaries.map(Json::string)),
          },
          "names": [],
          "nullable": true,
        },
      ],
    },
    "/datasets/kpi/samples",
  )
}

///|
test "sample_statistics checks summary symmetry, empty measures, polymorphic group_identity, and Latest prerequisites" {
  let full_contract = sample_stats_contract(["Latest", "Max", "Min"])
  let summary_only_contract = sample_stats_contract(["Max", "Min"])

  // 1. Polymorphic dataset (group_identity = null, measures = []) with Utc clock & non-null grain passes
  let passing_ds = sample_fixture_dataset(
    samples=Some(
      make_samples_fact("cpu_usage", "Mean", ["Latest", "Max", "Min"]),
    ),
  )
  let passing = verify_fixture_evaluate(
      verify_fixture_index([passing_ds]),
      full_contract,
    )[0]
  assert_eq(passing.verdict, Pass)
  assert_eq(passing.coverage, Complete)
  assert_true(passing.observed is { "missing_summaries": [], .. })

  // 2. Missing Latest fails cleanly (despite Partial measures listing)
  let no_latest = sample_fixture_dataset(
    samples=Some(make_samples_fact("cpu_usage", "Mean", ["Min", "Max"])),
  )
  let missing_latest = verify_fixture_evaluate(
      verify_fixture_index([no_latest]),
      full_contract,
    )[0]
  assert_eq(missing_latest.verdict, Fail)
  assert_true(
    missing_latest.observed
    is { "missing_summaries": ["Latest"], "issues": ["missing_summaries"], .. },
  )

  // 3. Primary mismatch and absent sample_field fail
  let wrong_primary = verify_fixture_evaluate(
      verify_fixture_index([
        sample_fixture_dataset(
          samples=Some(
            make_samples_fact("cpu_usage", "Sum", ["Latest", "Max", "Min"]),
          ),
        ),
      ]),
      full_contract,
    )[0]
  assert_eq(wrong_primary.verdict, Fail)
  assert_true(wrong_primary.observed is { "issues": ["primary_mismatch"], .. })

  let absent_sample = verify_fixture_evaluate(
      verify_fixture_index([
        sample_fixture_dataset(
          samples=Some(
            make_samples_fact("mem_usage", "Mean", ["Latest", "Max", "Min"]),
          ),
        ),
      ]),
      full_contract,
    )[0]
  assert_eq(absent_sample.verdict, Fail)
  assert_true(absent_sample.observed is { "status": "sample_absent", .. })

  // 4. Latest present in summaries but clock is Local, clock is null, or grain has nullable field -> Fail
  let local_clock_ds = sample_fixture_dataset(
    samples=Some(
      make_samples_fact("cpu_usage", "Mean", ["Latest", "Max", "Min"]),
    ),
    ts_time=Some(
      verify_fixture_fact(
        {
          "profile": "telora/ontology-knowledge-javascript-v1",
          "raw": { "encoding": "Rfc3339Text", "semantics": "Local" },
        },
        "/fields/kpi/ts/time",
      ),
    ),
  )
  let local_finding = verify_fixture_evaluate(
      verify_fixture_index([local_clock_ds]),
      full_contract,
    )[0]
  assert_eq(local_finding.verdict, Fail)
  assert_true(local_finding.observed is { "issues": ["non_utc_clock"], .. })

  let null_clock_ds = sample_fixture_dataset(
    samples=Some(
      make_samples_fact("cpu_usage", "Mean", ["Latest", "Max", "Min"]),
    ),
    clock=verify_fixture_fact(Json::null(), "/datasets/kpi/clock"),
  )
  let null_clock_finding = verify_fixture_evaluate(
      verify_fixture_index([null_clock_ds]),
      full_contract,
    )[0]
  assert_eq(null_clock_finding.verdict, Fail)
  assert_true(null_clock_finding.observed is { "issues": ["clock_absent"], .. })

  let nullable_grain_ds = sample_fixture_dataset(
    samples=Some(
      make_samples_fact("cpu_usage", "Mean", ["Latest", "Max", "Min"]),
    ),
    res_nullable=true,
  )
  let nullable_grain_finding = verify_fixture_evaluate(
      verify_fixture_index([nullable_grain_ds]),
      full_contract,
    )[0]
  assert_eq(nullable_grain_finding.verdict, Fail)
  assert_true(
    nullable_grain_finding.observed
    is { "issues": ["nullable_grain_field"], .. },
  )

  // 5. Latest NOT required -> skips clock & grain prerequisites
  let no_clock_ok = verify_fixture_evaluate(
      verify_fixture_index([
        sample_fixture_dataset(
          samples=Some(make_samples_fact("cpu_usage", "Mean", ["Min", "Max"])),
          clock=verify_fixture_fact(Json::null(), "/datasets/kpi/clock"),
          grain=verify_fixture_fact([], "/datasets/kpi/grain"),
        ),
      ]),
      summary_only_contract,
    )[0]
  assert_eq(no_clock_ok.verdict, Pass)

  // 6. Omitted samples, unsupported profile, and omitted field.time when Latest required -> Unknown
  let omitted_samples = verify_fixture_evaluate(
      verify_fixture_index([sample_fixture_dataset(samples=None)]),
      full_contract,
    )[0]
  assert_eq(omitted_samples.verdict, Unknown)
  assert_true(
    omitted_samples.observed is { "status": "samples_unobserved", .. },
  )

  let unsupported_profile = verify_fixture_evaluate(
      verify_fixture_index([
        sample_fixture_dataset(
          samples=Some(
            verify_fixture_fact(
              { "profile": "other/v1", "raw": [] },
              "/datasets/kpi/samples",
            ),
          ),
        ),
      ]),
      full_contract,
    )[0]
  assert_eq(unsupported_profile.verdict, Unknown)
  assert_true(
    unsupported_profile.observed is { "status": "unsupported_samples", .. },
  )

  let omitted_time = verify_fixture_evaluate(
      verify_fixture_index([
        sample_fixture_dataset(
          samples=Some(
            make_samples_fact("cpu_usage", "Mean", ["Latest", "Max", "Min"]),
          ),
          ts_time=None,
        ),
      ]),
      full_contract,
    )[0]
  assert_eq(omitted_time.verdict, Unknown)
  assert_eq(omitted_time.coverage, Partial)
}
