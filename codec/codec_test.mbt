///|
let test_sha : String = "0000000000000000000000000000000000000000000000000000000000000000"

///|
fn ev(raw : String) -> @model.EvidencePaths raise @model.ModelError {
  @model.EvidencePaths::parse([raw])
}

///|
fn minimal_snapshot_json(extra_root~ : String = "") -> String {
  "{" +
  extra_root +
  "\"format\":\"ontolens/model-ir\"," +
  "\"version\":{\"major\":1,\"minor\":1,\"note\":\"minor-ok\"}," +
  "\"requires\":[]," +
  "\"source\":{\"sha256\":\"" +
  test_sha +
  "\",\"profile\":\"fixture/v1\",\"revision\":null,\"adapter\":\"fixture/1.0\"}," +
  "\"datasets\":{\"coverage\":\"partial\",\"items\":[],\"reason\":\"redacted\",\"at\":[\"/datasets\"]}," +
  "\"relations\":{\"coverage\":\"complete\",\"items\":[],\"at\":[\"/relations\"]}," +
  "\"links\":{\"coverage\":\"unavailable\",\"items\":[],\"reason\":\"omitted\",\"at\":[\"\"]}" +
  "}"
}

///|
test "round-trip preserves unavailable reasons, known null vs omitted, reversed prefer, compound guard, and ordered grain" {
  let at_a = ev("/datasets/0")
  let at_b = ev("/datasets/1")
  let f1 = @model.FieldRef::new(dataset_id="a", local_id="k1")
  let f2 = @model.FieldRef::new(dataset_id="a", local_id="k2")
  let f_b = @model.FieldRef::new(dataset_id="b", local_id="id")
  let ty = @model.TypeDescriptor::nominal("string")
  let time = @model.ProfilePayload::new(
    profile="fixture/v1",
    raw=@model.JsonValue::object([
      ("encoding", @model.JsonValue::string("Rfc3339Text")),
      ("semantics", @model.JsonValue::string("Utc")),
    ]),
  )
  let samples = @model.ProfilePayload::new(
    profile="fixture/v1",
    raw=@model.JsonValue::array([]),
  )

  let make_field = (id : @model.FieldRef, col : @model.Fact[String?]) => {
    @model.Field::new(
      id~,
      persistent_id=@model.Fact::known(None, at=at_a),
      at=at_a,
      physical_column=col,
      logical_type=@model.Fact::known(ty, at=at_a),
      storage_type=@model.Fact::known(None, at=at_a),
      nullable=@model.Fact::known(false, at=at_a),
      unit=@model.Fact::unavailable(@model.UnavailableReason::Omitted, at=at_a),
      declared_roles=@model.Fact::known(@model.TokenSet::empty(), at=at_a),
      key=@model.Fact::known(false, at=at_a),
      time=@model.Fact::known(Some(time), at=at_a),
    )
  }

  let ds_a = @model.Dataset::new(
    id=@model.DatasetRef::new("a"),
    persistent_id=@model.Fact::unavailable(
      @model.UnavailableReason::Omitted,
      at=at_a,
    ),
    at=at_a,
    symbol=@model.Fact::known("A", at=at_a),
    kind=@model.Fact::known("entity", at=at_a),
    source=@model.Fact::known(None, at=at_a),
    subjects=@model.Fact::known(
      ReadOnlyArray::from_array([
        @model.SubjectBinding::new(entity="A", field=f1),
      ]),
      at=at_a,
    ),
    // Ordered grain: [f2, f1] must stay [f2, f1]
    grain=@model.Fact::known(ReadOnlyArray::from_array([f2, f1]), at=at_a),
    scope=@model.Fact::known(None, at=at_a),
    parent=@model.Fact::unavailable(@model.UnavailableReason::Omitted, at=at_a),
    clock=@model.Fact::known(None, at=at_a),
    fields=@model.Listing::complete(
      [
        make_field(f1, @model.Fact::known(Some("col_1"), at=at_a)),
        make_field(f2, @model.Fact::known(None, at=at_a)),
      ],
      at=at_a,
    ),
    dimensions=@model.Listing::complete([], at=at_a),
    measures=@model.Listing::complete([], at=at_a),
    group_identity=@model.Fact::known(None, at=ev("/dataset/group_identity")),
    samples=@model.Fact::known(samples, at=ev("/dataset/samples")),
  )

  let ds_b = @model.Dataset::new(
    id=@model.DatasetRef::new("b"),
    persistent_id=@model.Fact::unavailable(
      @model.UnavailableReason::Redacted,
      at=at_b,
    ),
    at=at_b,
    symbol=@model.Fact::known("B", at=at_b),
    kind=@model.Fact::known("entity", at=at_b),
    source=@model.Fact::known(None, at=at_b),
    subjects=@model.Fact::known(
      ReadOnlyArray::from_array([@model.SubjectBinding::new(entity="B")]),
      at=at_b,
    ),
    grain=@model.Fact::known(ReadOnlyArray::from_array([f_b]), at=at_b),
    scope=@model.Fact::known(None, at=at_b),
    parent=@model.Fact::known(None, at=at_b),
    clock=@model.Fact::known(None, at=at_b),
    fields=@model.Listing::complete(
      [make_field(f_b, @model.Fact::known(Some("id"), at=at_b))],
      at=at_b,
    ),
    dimensions=@model.Listing::complete([], at=at_b),
    measures=@model.Listing::complete([], at=at_b),
  )

  let at_rel = ev("/relations/0")
  let rel = @model.Relation::new(
    id=@model.RelationRef::new("rel_ab"),
    persistent_id=@model.Fact::known(None, at=at_rel),
    at=at_rel,
    from=@model.Fact::known(ds_a.id, at=at_rel),
    to=@model.Fact::known(ds_b.id, at=at_rel),
    from_cardinality=@model.Fact::known(
      @model.Cardinality::ZeroOrMore,
      at=at_rel,
    ),
    to_cardinality=@model.Fact::known(@model.Cardinality::ZeroOrOne, at=at_rel),
    key=@model.Fact::known(
      @model.MatchKey::prefer(
        primary=@model.MatchKey::eq(from=f2, to=f_b),
        fallback=@model.MatchKey::eq(from=f1, to=f_b),
      ),
      at=at_rel,
    ),
    guard_=@model.Fact::known(
      Some(
        @model.Guard::any([
          @model.Guard::comparison(
            operand=f1,
            operator="eq",
            input=@model.TypedLiteral::string("x"),
          ),
          @model.Guard::comparison(
            operand=f_b,
            operator="eq",
            input=@model.TypedLiteral::string("y"),
          ),
        ]),
      ),
      at=at_rel,
    ),
    from_role=@model.Fact::known(None, at=at_rel),
    to_role=@model.Fact::unavailable(
      @model.UnavailableReason::Omitted,
      at=at_rel,
    ),
  )

  let snap = @model.Snapshot::new(
    source=@model.Source::new(
      sha256=test_sha,
      profile="fixture/v1",
      adapter="fixture/1.0",
    ),
    datasets=@model.Listing::complete([ds_a, ds_b], at=ev("/datasets")),
    relations=@model.Listing::complete([rel], at=ev("/relations")),
    links=@model.Listing::complete([], at=ev("/links")),
  )

  let bytes = @codec.encode_utf8(snap)
  let outcome = @codec.decode_utf8(bytes)
  assert_true(outcome.is_ok())
  let decoded = outcome.value().unwrap().as_snapshot()
  assert_eq(decoded, snap)
  assert_true(decoded.same_observation(snap))
}

///|
test "compatible optional additions and minor versions decode without errors" {
  let input = minimal_snapshot_json(
    extra_root="\"$schema\":\"https://ontolens.dev/schema/model-ir.v1.schema.json\",\"extra_meta\":{\"x\":1},",
  )
  let outcome = @codec.decode_str(input)
  assert_true(outcome.is_ok())
  let snap = outcome.value().unwrap().as_snapshot()
  assert_eq(snap.version, @model.Version::new(major=1, minor=1))
  assert_eq(snap.datasets.coverage(), @model.Coverage::Partial)
  assert_eq(snap.relations.coverage(), @model.Coverage::Complete)
  assert_eq(snap.links.coverage(), @model.Coverage::Unavailable)
}

///|
test "changing only evidence pointers or source digest preserves same_observation while breaking Eq and same_artifact" {
  let json_a = minimal_snapshot_json()
  let other_sha = "3333333333333333333333333333333333333333333333333333333333333333"
  let json_b = "{" +
    "\"format\":\"ontolens/model-ir\"," +
    "\"version\":{\"major\":1,\"minor\":1}," +
    "\"requires\":[]," +
    "\"source\":{\"sha256\":\"" +
    other_sha +
    "\",\"profile\":\"fixture/v1\",\"revision\":null,\"adapter\":\"fixture/1.0\"}," +
    "\"datasets\":{\"coverage\":\"partial\",\"items\":[],\"reason\":\"redacted\",\"at\":[\"/alt/datasets\"]}," +
    "\"relations\":{\"coverage\":\"complete\",\"items\":[],\"at\":[\"/alt/relations\"]}," +
    "\"links\":{\"coverage\":\"unavailable\",\"items\":[],\"reason\":\"omitted\",\"at\":[\"/alt/links\"]}" +
    "}"
  let snap_a = @codec.decode_str(json_a).value().unwrap().as_snapshot()
  let snap_b = @codec.decode_str(json_b).value().unwrap().as_snapshot()
  assert_not_eq(snap_a, snap_b)
  assert_false(snap_a.same_artifact(snap_b))
  assert_true(snap_a.same_observation(snap_b))
}

///|
test "decoder rejects invalid utf8, duplicate keys, unsupported versions/features, malformed arities, and lossy numbers" {
  // 1. Invalid UTF-8
  let bad_utf8 : Bytes = b"\xff\xfe\xfd"
  let res_utf8 = @codec.decode_utf8(bad_utf8)
  assert_false(res_utf8.is_ok())
  assert_eq(res_utf8.diagnostics()[0].stage, @diagnostic.Stage::Utf8)
  assert_eq(res_utf8.diagnostics()[0].code, "invalid_utf8")

  // 2. Duplicate JSON keys
  let dup_key = "{\"format\":\"ontolens/model-ir\",\"format\":\"ontolens/model-ir\"}"
  let res_dup = @codec.decode_str(dup_key)
  assert_false(res_dup.is_ok())
  assert_eq(res_dup.diagnostics()[0].stage, @diagnostic.Stage::JsonParse)
  assert_eq(res_dup.diagnostics()[0].code, "duplicate_json_key")

  // 3. Unsupported major version (even if body omits fields, version stage triggers first)
  let bad_major = "{\"format\":\"ontolens/model-ir\",\"version\":{\"major\":2,\"minor\":0},\"requires\":[]}"
  let res_major = @codec.decode_str(bad_major)
  assert_false(res_major.is_ok())
  assert_eq(res_major.diagnostics()[0].stage, @diagnostic.Stage::Version)
  assert_eq(res_major.diagnostics()[0].code, "unsupported_major_version")
  assert_eq(res_major.diagnostics()[0].path.raw, "/version/major")

  // 4. Unsupported required feature
  let bad_req = "{\"format\":\"ontolens/model-ir\",\"version\":{\"major\":1,\"minor\":0},\"requires\":[\"future-feat\"]}"
  let res_req = @codec.decode_str(bad_req)
  assert_false(res_req.is_ok())
  assert_eq(res_req.diagnostics()[0].stage, @diagnostic.Stage::Version)
  assert_eq(res_req.diagnostics()[0].code, "unsupported_required_feature")
  assert_eq(res_req.diagnostics()[0].path.raw, "/requires/0")

  // 5. Malformed prefer arity (1 input) with exact expression path
  let bad_prefer = "{" +
    "\"format\":\"ontolens/model-ir\"," +
    "\"version\":{\"major\":1,\"minor\":0}," +
    "\"requires\":[]," +
    "\"source\":{\"sha256\":\"" +
    test_sha +
    "\",\"profile\":\"p\",\"revision\":null,\"adapter\":\"a\"}," +
    "\"datasets\":{\"coverage\":\"partial\",\"items\":[],\"reason\":\"omitted\",\"at\":[\"/datasets\"]}," +
    "\"relations\":{\"coverage\":\"complete\",\"items\":[{" +
    "\"id\":[\"relation\",\"r1\"]," +
    "\"persistent_id\":{\"state\":\"unavailable\",\"reason\":\"omitted\",\"at\":[\"/r\"]}," +
    "\"at\":[\"/r\"]," +
    "\"from\":{\"state\":\"known\",\"value\":[\"dataset\",\"a\"],\"at\":[\"/r\"]}," +
    "\"to\":{\"state\":\"known\",\"value\":[\"dataset\",\"b\"],\"at\":[\"/r\"]}," +
    "\"from_cardinality\":{\"state\":\"known\",\"value\":\"one\",\"at\":[\"/r\"]}," +
    "\"to_cardinality\":{\"state\":\"known\",\"value\":\"one\",\"at\":[\"/r\"]}," +
    "\"key\":{\"state\":\"known\",\"value\":{\"op\":\"prefer\",\"inputs\":[{\"op\":\"eq\",\"from\":[\"field\",\"a\",\"id\"],\"to\":[\"field\",\"b\",\"id\"]}]},\"at\":[\"/r\"]}," +
    "\"guard\":{\"state\":\"known\",\"value\":null,\"at\":[\"/r\"]}," +
    "\"from_role\":{\"state\":\"known\",\"value\":null,\"at\":[\"/r\"]}," +
    "\"to_role\":{\"state\":\"known\",\"value\":null,\"at\":[\"/r\"]}" +
    "}],\"at\":[\"/relations\"]}," +
    "\"links\":{\"coverage\":\"complete\",\"items\":[],\"at\":[\"/links\"]}" +
    "}"
  let res_prefer = @codec.decode_str(bad_prefer)
  assert_false(res_prefer.is_ok())
  assert_eq(res_prefer.diagnostics()[0].stage, @diagnostic.Stage::Decode)
  assert_eq(res_prefer.diagnostics()[0].code, "invalid_arity")
  assert_eq(
    res_prefer.diagnostics()[0].path.raw,
    "/relations/items/0/key/value/inputs",
  )

  // 6. Lossy numeric conversion (> 2^53 - 1 integer literal in raw payload)
  let lossy_int = "{" +
    "\"format\":\"ontolens/model-ir\"," +
    "\"version\":{\"major\":1,\"minor\":0}," +
    "\"requires\":[]," +
    "\"source\":{\"sha256\":\"" +
    test_sha +
    "\",\"profile\":\"p\",\"revision\":null,\"adapter\":\"a\"}," +
    "\"datasets\":{\"coverage\":\"partial\",\"items\":[],\"reason\":\"omitted\",\"at\":[\"/datasets\"]}," +
    "\"relations\":{\"coverage\":\"complete\",\"items\":[],\"at\":[\"/relations\"]}," +
    "\"links\":{\"coverage\":\"complete\",\"items\":[{" +
    "\"id\":[\"link\",\"l1\"]," +
    "\"persistent_id\":{\"state\":\"known\",\"value\":null,\"at\":[\"/l\"]}," +
    "\"at\":[\"/l\"]," +
    "\"hub\":{\"state\":\"known\",\"value\":[\"dataset\",\"a\"],\"at\":[\"/l\"]}," +
    "\"participant\":{\"state\":\"known\",\"value\":[\"dataset\",\"b\"],\"at\":[\"/l\"]}," +
    "\"a_relation\":{\"state\":\"known\",\"value\":null,\"at\":[\"/l\"]}," +
    "\"z_relation\":{\"state\":\"known\",\"value\":null,\"at\":[\"/l\"]}," +
    "\"direction\":{\"state\":\"known\",\"value\":{\"profile\":\"ext/v1\",\"raw\":{\"big\":9007199254740993}},\"at\":[\"/l\"]}," +
    "\"guard\":{\"state\":\"known\",\"value\":null,\"at\":[\"/l\"]}" +
    "}],\"at\":[\"/links\"]}" +
    "}"
  for
    raw in [
      "9007199254740993", "9007199254740993.0", "9007199254740993e0", "-9007199254740993",
      "-9007199254740993.0", "-9007199254740993e0", "1.0000000000000001", "-1.0000000000000001",
    ] {
    let text = lossy_int.replace(old="9007199254740993", new=raw)
    let res = @codec.decode_str(text)
    assert_false(res.is_ok())
    assert_eq(res.diagnostics()[0].stage, @diagnostic.Stage::Decode)
    assert_eq(res.diagnostics()[0].code, "lossy_number")
    assert_eq(
      res.diagnostics()[0].path.raw,
      "/links/items/0/direction/value/raw/big",
    )
  }
  for raw in ["9007199254740991", "0.5", "-0.5", "1e0", "0.1"] {
    let text = lossy_int.replace(old="9007199254740993", new=raw)
    let res = @codec.decode_str(text)
    assert_true(res.is_ok())
    let encoded = @codec.encode_validated_str(res.value().unwrap())
    assert_true(encoded.contains("\"big\":" + raw + "}"))
  }

  // 7. Complete listing with reason is rejected
  let complete_with_reason = "{" +
    "\"format\":\"ontolens/model-ir\"," +
    "\"version\":{\"major\":1,\"minor\":0}," +
    "\"requires\":[]," +
    "\"source\":{\"sha256\":\"" +
    test_sha +
    "\",\"profile\":\"p\",\"revision\":null,\"adapter\":\"a\"}," +
    "\"datasets\":{\"coverage\":\"complete\",\"items\":[],\"reason\":\"omitted\",\"at\":[\"/datasets\"]}," +
    "\"relations\":{\"coverage\":\"complete\",\"items\":[],\"at\":[\"/relations\"]}," +
    "\"links\":{\"coverage\":\"complete\",\"items\":[],\"at\":[\"/links\"]}" +
    "}"
  let res_reason = @codec.decode_str(complete_with_reason)
  assert_false(res_reason.is_ok())
  assert_eq(res_reason.diagnostics()[0].stage, @diagnostic.Stage::Decode)
  assert_eq(res_reason.diagnostics()[0].code, "invalid_field")
  assert_eq(res_reason.diagnostics()[0].path.raw, "/datasets/reason")

  // 8. Validation stage catches dangling ref into complete datasets listing vs partial
  let dangling_rel = "{" +
    "\"format\":\"ontolens/model-ir\"," +
    "\"version\":{\"major\":1,\"minor\":0}," +
    "\"requires\":[]," +
    "\"source\":{\"sha256\":\"" +
    test_sha +
    "\",\"profile\":\"p\",\"revision\":null,\"adapter\":\"a\"}," +
    "\"datasets\":{\"coverage\":\"complete\",\"items\":[],\"at\":[\"/datasets\"]}," +
    "\"relations\":{\"coverage\":\"complete\",\"items\":[{" +
    "\"id\":[\"relation\",\"r1\"]," +
    "\"persistent_id\":{\"state\":\"known\",\"value\":null,\"at\":[\"/r\"]}," +
    "\"at\":[\"/r\"]," +
    "\"from\":{\"state\":\"known\",\"value\":[\"dataset\",\"missing\"],\"at\":[\"/r\"]}," +
    "\"to\":{\"state\":\"unavailable\",\"reason\":\"redacted\",\"at\":[\"/r\"]}," +
    "\"from_cardinality\":{\"state\":\"known\",\"value\":\"one\",\"at\":[\"/r\"]}," +
    "\"to_cardinality\":{\"state\":\"known\",\"value\":\"one\",\"at\":[\"/r\"]}," +
    "\"key\":{\"state\":\"unavailable\",\"reason\":\"omitted\",\"at\":[\"/r\"]}," +
    "\"guard\":{\"state\":\"known\",\"value\":null,\"at\":[\"/r\"]}," +
    "\"from_role\":{\"state\":\"known\",\"value\":null,\"at\":[\"/r\"]}," +
    "\"to_role\":{\"state\":\"known\",\"value\":null,\"at\":[\"/r\"]}" +
    "}],\"at\":[\"/relations\"]}," +
    "\"links\":{\"coverage\":\"complete\",\"items\":[],\"at\":[\"/links\"]}" +
    "}"
  let res_dangling = @codec.decode_str(dangling_rel)
  assert_false(res_dangling.is_ok())
  assert_eq(res_dangling.diagnostics()[0].stage, @diagnostic.Stage::Validate)
  assert_eq(res_dangling.diagnostics()[0].code, "dangling_reference")
  assert_eq(
    res_dangling.diagnostics()[0].path.raw,
    "/relations/items/0/from/value",
  )

  // decode_raw_str succeeds on the same dangling ref because validation is separate
  assert_true(@codec.decode_raw_str(dangling_rel).is_ok())

  // 9. Partial datasets listing allows unresolved ref during full validated decode
  let partial_rel = "{" +
    "\"format\":\"ontolens/model-ir\"," +
    "\"version\":{\"major\":1,\"minor\":0}," +
    "\"requires\":[]," +
    "\"source\":{\"sha256\":\"" +
    test_sha +
    "\",\"profile\":\"p\",\"revision\":null,\"adapter\":\"a\"}," +
    "\"datasets\":{\"coverage\":\"partial\",\"items\":[],\"reason\":\"redacted\",\"at\":[\"/datasets\"]}," +
    "\"relations\":{\"coverage\":\"complete\",\"items\":[{" +
    "\"id\":[\"relation\",\"r1\"]," +
    "\"persistent_id\":{\"state\":\"known\",\"value\":null,\"at\":[\"/r\"]}," +
    "\"at\":[\"/r\"]," +
    "\"from\":{\"state\":\"known\",\"value\":[\"dataset\",\"missing\"],\"at\":[\"/r\"]}," +
    "\"to\":{\"state\":\"unavailable\",\"reason\":\"redacted\",\"at\":[\"/r\"]}," +
    "\"from_cardinality\":{\"state\":\"known\",\"value\":\"one\",\"at\":[\"/r\"]}," +
    "\"to_cardinality\":{\"state\":\"known\",\"value\":\"one\",\"at\":[\"/r\"]}," +
    "\"key\":{\"state\":\"unavailable\",\"reason\":\"omitted\",\"at\":[\"/r\"]}," +
    "\"guard\":{\"state\":\"known\",\"value\":null,\"at\":[\"/r\"]}," +
    "\"from_role\":{\"state\":\"known\",\"value\":null,\"at\":[\"/r\"]}," +
    "\"to_role\":{\"state\":\"known\",\"value\":null,\"at\":[\"/r\"]}" +
    "}],\"at\":[\"/relations\"]}," +
    "\"links\":{\"coverage\":\"complete\",\"items\":[],\"at\":[\"/links\"]}" +
    "}"
  assert_true(@codec.decode_str(partial_rel).is_ok())

  // 10. Overflow/underflow/non-integer version lossy number checks, missing field, and empty guard/and arity
  let bad_ver_float = "{\"format\":\"ontolens/model-ir\",\"version\":{\"major\":1.5,\"minor\":0},\"requires\":[]}"
  assert_eq(
    @codec.decode_str(bad_ver_float).diagnostics()[0].code,
    "lossy_number",
  )

  let bad_underflow = "{" +
    "\"format\":\"ontolens/model-ir\"," +
    "\"version\":{\"major\":1,\"minor\":0}," +
    "\"requires\":[]," +
    "\"source\":{\"sha256\":\"" +
    test_sha +
    "\",\"profile\":\"p\",\"revision\":null,\"adapter\":\"a\"}," +
    "\"datasets\":{\"coverage\":\"complete\",\"items\":[],\"at\":[\"/datasets\"]}," +
    "\"relations\":{\"coverage\":\"complete\",\"items\":[],\"at\":[\"/relations\"]}," +
    "\"links\":{\"coverage\":\"complete\",\"items\":[{\"id\":[\"link\",\"l1\"],\"persistent_id\":{\"state\":\"known\",\"value\":null,\"at\":[\"/l\"]},\"at\":[\"/l\"],\"hub\":{\"state\":\"unavailable\",\"reason\":\"omitted\",\"at\":[\"/l\"]},\"participant\":{\"state\":\"unavailable\",\"reason\":\"omitted\",\"at\":[\"/l\"]},\"a_relation\":{\"state\":\"known\",\"value\":null,\"at\":[\"/l\"]},\"z_relation\":{\"state\":\"known\",\"value\":null,\"at\":[\"/l\"]},\"direction\":{\"state\":\"known\",\"value\":\"undirected\",\"at\":[\"/l\"]},\"guard\":{\"state\":\"known\",\"value\":{\"op\":\"comparison\",\"operand\":[\"field\",\"a\",\"x\"],\"operator\":\"eq\",\"input\":{\"kind\":\"number\",\"value\":1e-400}},\"at\":[\"/l\"]}}],\"at\":[\"/links\"]}" +
    "}"
  for raw in ["1e-400", "9007199254740993e0", "-1.0000000000000001"] {
    let text = bad_underflow.replace(old="1e-400", new=raw)
    let res = @codec.decode_str(text)
    assert_eq(res.diagnostics()[0].code, "lossy_number")
    assert_eq(
      res.diagnostics()[0].path.raw,
      "/links/items/0/guard/value/input/value",
    )
  }

  let empty_guard_any = "{" +
    "\"format\":\"ontolens/model-ir\"," +
    "\"version\":{\"major\":1,\"minor\":0}," +
    "\"requires\":[]," +
    "\"source\":{\"sha256\":\"" +
    test_sha +
    "\",\"profile\":\"p\",\"revision\":null,\"adapter\":\"a\"}," +
    "\"datasets\":{\"coverage\":\"complete\",\"items\":[],\"at\":[\"/datasets\"]}," +
    "\"relations\":{\"coverage\":\"complete\",\"items\":[],\"at\":[\"/relations\"]}," +
    "\"links\":{\"coverage\":\"complete\",\"items\":[{\"id\":[\"link\",\"l1\"],\"persistent_id\":{\"state\":\"known\",\"value\":null,\"at\":[\"/l\"]},\"at\":[\"/l\"],\"hub\":{\"state\":\"unavailable\",\"reason\":\"omitted\",\"at\":[\"/l\"]},\"participant\":{\"state\":\"unavailable\",\"reason\":\"omitted\",\"at\":[\"/l\"]},\"a_relation\":{\"state\":\"known\",\"value\":null,\"at\":[\"/l\"]},\"z_relation\":{\"state\":\"known\",\"value\":null,\"at\":[\"/l\"]},\"direction\":{\"state\":\"known\",\"value\":\"undirected\",\"at\":[\"/l\"]},\"guard\":{\"state\":\"known\",\"value\":{\"op\":\"any\",\"inputs\":[]},\"at\":[\"/l\"]}}],\"at\":[\"/links\"]}" +
    "}"
  let res_empty_any = @codec.decode_str(empty_guard_any)
  assert_eq(res_empty_any.diagnostics()[0].code, "invalid_arity")
  assert_eq(
    res_empty_any.diagnostics()[0].path.raw,
    "/links/items/0/guard/value/inputs",
  )

  let missing_source = "{\"format\":\"ontolens/model-ir\",\"version\":{\"major\":1,\"minor\":0},\"requires\":[]}"
  let res_missing = @codec.decode_str(missing_source)
  assert_eq(res_missing.diagnostics()[0].code, "missing_field")
  assert_eq(res_missing.diagnostics()[0].path.raw, "/source")
}
