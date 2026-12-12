///|
let fixture_sha : String = "1111111111111111111111111111111111111111111111111111111111111111"

///|
let merged_alternative : String =
  #|{"id":"link_attached_device","choices":[{"from":{"dataset":"link_tbl","role":"a_device"},"to":{"dataset":"device","role":"id"}},{"from":{"dataset":"link_tbl","role":"z_device"},"to":{"dataset":"device","role":"id"}}]}

///|
fn full_fixture_json(
  reordered~ : Bool = false,
  alternative_declarations~ : String = merged_alternative,
) -> String {
  let ds_alarm =
    #|["dataset",{"id":"alarm","kind":"Event","source":"alarm_src","subjects":[{"entity":"Alarm","field":"id"}],"grain":["tenant_id","id"],"scope":[],"clock":"ts","fields":[{"name":"id","column":"id","type":"String","storage_type":"String","nullable":false,"unit":null,"roles":["Key"]},{"name":"res_id","column":"res_id","type":"String","storage_type":"String","nullable":true,"unit":null,"roles":[]},{"name":"tenant_id","column":"tenant_id","type":"String","storage_type":"String","nullable":false,"unit":null,"roles":[]},{"name":"mecategory","column":"mecategory","type":"String","storage_type":"String","nullable":true,"unit":null,"roles":[]}]}]
  let ds_device =
    #|["dataset",{"id":"device","kind":"Entity","source":"dev_src","subjects":[{"entity":"Device","field":"id"}],"grain":["tenant_id","id"],"scope":[],"clock":null,"fields":[{"name":"id","column":"id","type":"String","storage_type":"String","nullable":false,"unit":null,"roles":["Key"]},{"name":"serial_identity","column":"serial_no","type":"String","storage_type":"String","nullable":true,"unit":null,"roles":[]},{"name":"tenant_id","column":"tenant_id","type":"String","storage_type":"String","nullable":false,"unit":null,"roles":[]},{"name":"alias","column":"alias","type":"String","storage_type":"String","nullable":true,"unit":{"quantity":"bit_rate","scale":1,"symbol":"bit/s"},"roles":["Appellation"]},{"name":"classification","column":"cls","type":"String","storage_type":"String","nullable":true,"unit":null,"roles":[]}]}]
  let ds_link =
    #|["dataset",{"id":"link_tbl","kind":"Entity","source":"link_src","subjects":[{"entity":"Link","field":"id"}],"grain":["id"],"scope":[{"field":"id","op":"Ne","input":{"Text":""}}],"clock":null,"fields":[{"name":"id","column":"id","type":"String","storage_type":"String","nullable":false,"unit":null,"roles":[]},{"name":"a_ne_res_id","column":"a_ne","type":"String","storage_type":"String","nullable":true,"unit":null,"roles":[]},{"name":"z_ne_res_id","column":"z_ne","type":"String","storage_type":"String","nullable":true,"unit":null,"roles":[]},{"name":"direction","column":"dir","type":"String","storage_type":"String","nullable":false,"unit":null,"roles":[]}]}]
  let caps =
    #|["capabilities",{
    #|  "dimensions":[
    #|    {"dataset":"device","id":"device_alias","field":"alias","output_type":"Text","groupable":false,"filterable":true,"projectable":true,"ops":["Eq","Contains"],"utc_bucket":null},
    #|    {"dataset":"device","id":"device_ts_hour","field":"alias","output_type":"Text","groupable":true,"filterable":true,"projectable":true,"ops":["Eq"],"utc_bucket":{"id":"device_ts_hour","unit":"Hour"}},
    #|    {"dataset":"device","id":"device_unobserved","field":"classification","output_type":"Text"}
    #|  ],
    #|  "measures":[
    #|    {"dataset":"alarm","id":"alarm_count","anchor_field":"id","aggregate":"Count","sampling":{"window":"60s"},"statistics":{"weighting":"Equal"}}
    #|  ],
    #|  "relations":[
    #|    {"id":"alarm_main_device","from_dataset":"alarm","to_dataset":"device","cardinality":{"from":"Many0","to":"Optional"},"guard":{"field":"mecategory","op":"Eq","input":{"Text":"NetworkElement"}},"key":{"op":"prefer","inputs":[{"op":"and","inputs":[{"op":"eq","from":"res_id","to":"id"},{"op":"eq","from":"tenant_id","to":"tenant_id"}]},{"op":"and","inputs":[{"op":"eq","from":"res_id","to":"serial_identity"},{"op":"eq","from":"tenant_id","to":"tenant_id"}]}]}},
    #|    {"id":"link_attached_device","from_dataset":"link_tbl","to_dataset":"device","cardinality":{"from":"Many0","to":"Many0"},"guard":null,"key":{"op":"or","inputs":[{"op":"eq","from":"a_ne_res_id","to":"id"},{"op":"eq","from":"z_ne_res_id","to":"id"}]}},
    #|    {"id":"link_a_device","from_dataset":"link_tbl","to_dataset":"device","cardinality":{"from":"Many0","to":"Optional"},"guard":{"any":[{"to":{"field":"classification","op":"Eq","input":{"Text":"AP"}}},{"field":"direction","op":"Eq","input":{"Text":"bidirectional"}}]},"key":{"op":"prefer","inputs":[{"op":"eq","from":"a_ne_res_id","to":"id"},{"op":"custom_fuzzy","threshold":0.9}]}}
    #|  ],
    #|  "links":[
    #|    {"id":"peer_link","hub":"link_tbl","participant":"device","a_relation":"link_a_device","z_relation":null,"direction":"Undirected","guard":{"field":"direction","op":"Eq","input":{"Text":"bidirectional"}}},
    #|    {"id":"down_link","hub":"link_tbl","participant":"device","a_relation":"link_a_device","z_relation":null,"direction":"Directed","guard":null}
    #|  ]
    #|}]
  let rels_start =
    #|["relations",{
    #|  "relations":[
    #|    {"id":"alarm_main_device","from":{"dataset":"alarm","role":"device"},"to":{"dataset":"device","role":"id"}},
    #|    {"id":"link_a_device","from":{"dataset":"link_tbl","role":"a_device"},"to":{"dataset":"device","role":"id"}},
    #|    {"id":"link_a_device","from":{"dataset":"link_tbl","role":"a_device"},"to":{"dataset":"device","role":"id"}}
    #|  ],
    #|  "alternatives":[
    #|    {"id":"alt_only_never_graph","choices":[{"from":{"dataset":"alarm","role":"x"},"to":{"dataset":"device","role":"id"}}]},
  let rels_end =
    #|  ]
    #|}]
  let rels = rels_start + alternative_declarations + rels_end
  let ignored =
    #|["types",{}]
  let insts = if reordered {
    [ignored, rels, caps, ds_link, ds_device, ds_alarm]
  } else {
    [ignored, ds_alarm, ds_device, ds_link, caps, rels]
  }
  let joined = insts.join(",")
  "{\"version\":1,\"entries\":{\"ontology.knowledge\":{\"knowledge_contract\":\"ontology-knowledge-javascript-v1\",\"data\":{\"revision\":\"rev-test-v1\",\"instructions\":[" +
  joined +
  "]}}}}"
}

///|
test "adapts guarded Prefer, merged Or, compound to-guard, supplemental roles, and conservative coverage" {
  let json_str = full_fixture_json()
  let outcome = @telora.adapt_telora_str(json_str, sha256=fixture_sha)
  assert_true(outcome.is_ok())
  let validated = outcome.snapshot().unwrap()
  let snap = validated.as_snapshot()

  assert_eq(snap.source.sha256, fixture_sha)
  assert_eq(snap.source.profile, @telora.telora_profile)
  assert_eq(snap.source.revision, Some("rev-test-v1"))
  assert_eq(snap.datasets.coverage(), @model.Coverage::Partial)
  assert_eq(snap.relations.coverage(), @model.Coverage::Partial)
  assert_eq(snap.links.coverage(), @model.Coverage::Partial)
  assert_eq(snap.datasets.length(), 3)
  // relations.alternatives ("alt_only_never_graph") is NOT added to relations graph
  assert_eq(snap.relations.length(), 3)
  assert_eq(snap.links.length(), 2)

  // Check device dataset details: subject bindings, grain order, unit symbol, empty scope vs omitted parent, omitted dimension capabilities
  let dev = snap.datasets.items()[1]
  assert_eq(dev.id, @model.DatasetRef::new("device"))
  assert_eq(
    dev.subjects.value(),
    Some(
      ReadOnlyArray::from_array([
        @model.SubjectBinding::new(
          entity="Device",
          field=@model.FieldRef::new(dataset_id="device", local_id="id"),
        ),
      ]),
    ),
  )
  assert_eq(
    dev.grain.value(),
    Some(
      ReadOnlyArray::from_array([
        @model.FieldRef::new(dataset_id="device", local_id="tenant_id"),
        @model.FieldRef::new(dataset_id="device", local_id="id"),
      ]),
    ),
  )
  assert_eq(dev.scope.value(), Some(None))
  assert_eq(dev.parent.reason(), Some(@model.UnavailableReason::Omitted))
  assert_eq(dev.fields.coverage(), @model.Coverage::Partial)
  assert_eq(dev.fields.items()[3].unit.value(), Some(Some("bit/s")))

  let dim_alias = dev.dimensions.items()[0]
  assert_eq(dim_alias.groupable.value(), Some(false))
  let dim_utc = dev.dimensions.items()[1]
  assert_eq(dim_utc.utc_bucket.value(), Some(Some("Hour")))
  let dim_unobs = dev.dimensions.items()[2]
  assert_eq(
    dim_unobs.groupable.reason(),
    Some(@model.UnavailableReason::Omitted),
  )
  assert_eq(
    dim_unobs.operators.reason(),
    Some(@model.UnavailableReason::Omitted),
  )

  // Check alarm_main_device: guard, Prefer(And, And) order, supplemental roles & pointer
  let rel_alarm = snap.relations.items()[0]
  assert_eq(rel_alarm.id, @model.RelationRef::new("alarm_main_device"))
  let expected_guard = @model.Guard::comparison(
    operand=@model.FieldRef::new(dataset_id="alarm", local_id="mecategory"),
    operator="Eq",
    input=@model.TypedLiteral::string("NetworkElement"),
  )
  assert_eq(rel_alarm.guard_.value(), Some(Some(expected_guard)))
  let expected_prefer = @model.MatchKey::prefer(
    primary=@model.MatchKey::and_([
      @model.MatchKey::eq(
        from=@model.FieldRef::new(dataset_id="alarm", local_id="res_id"),
        to=@model.FieldRef::new(dataset_id="device", local_id="id"),
      ),
      @model.MatchKey::eq(
        from=@model.FieldRef::new(dataset_id="alarm", local_id="tenant_id"),
        to=@model.FieldRef::new(dataset_id="device", local_id="tenant_id"),
      ),
    ]),
    fallback=@model.MatchKey::and_([
      @model.MatchKey::eq(
        from=@model.FieldRef::new(dataset_id="alarm", local_id="res_id"),
        to=@model.FieldRef::new(dataset_id="device", local_id="serial_identity"),
      ),
      @model.MatchKey::eq(
        from=@model.FieldRef::new(dataset_id="alarm", local_id="tenant_id"),
        to=@model.FieldRef::new(dataset_id="device", local_id="tenant_id"),
      ),
    ]),
  )
  assert_eq(rel_alarm.key.value(), Some(expected_prefer))
  assert_eq(rel_alarm.from_role.value(), Some(Some("device")))
  assert_eq(rel_alarm.to_role.value(), Some(Some("id")))
  assert_eq(
    rel_alarm.from_role.at(),
    @model.EvidencePaths::parse([
      "/entries/ontology.knowledge/data/instructions/5/1/relations/0/from/role",
    ]),
  )

  // Check merged Or relation
  let rel_merged = snap.relations.items()[1]
  assert_eq(rel_merged.from_role.value(), Some(None))
  assert_eq(rel_merged.to_role.value(), Some(None))
  let choices_at = @model.EvidencePaths::parse([
    "/entries/ontology.knowledge/data/instructions/5/1/alternatives/1/choices",
  ])
  assert_eq(rel_merged.from_role.at(), choices_at)
  assert_eq(rel_merged.to_role.at(), choices_at)
  assert_eq(
    rel_merged.key.value(),
    Some(
      @model.MatchKey::or_([
        @model.MatchKey::eq(
          from=@model.FieldRef::new(
            dataset_id="link_tbl",
            local_id="a_ne_res_id",
          ),
          to=@model.FieldRef::new(dataset_id="device", local_id="id"),
        ),
        @model.MatchKey::eq(
          from=@model.FieldRef::new(
            dataset_id="link_tbl",
            local_id="z_ne_res_id",
          ),
          to=@model.FieldRef::new(dataset_id="device", local_id="id"),
        ),
      ]),
    ),
  )

  // Check compound Any guard with to-side operand, opaque match fallback, and agreeing duplicate decl pointers
  let rel_a = snap.relations.items()[2]
  assert_true(rel_a.key.value().unwrap().contains_opaque())
  assert_eq(rel_a.key.value().unwrap().branch_count(), 2)
  assert_eq(
    rel_a.guard_.value(),
    Some(
      Some(
        @model.Guard::any([
          @model.Guard::comparison(
            operand=@model.FieldRef::new(
              dataset_id="device",
              local_id="classification",
            ),
            operator="Eq",
            input=@model.TypedLiteral::string("AP"),
          ),
          @model.Guard::comparison(
            operand=@model.FieldRef::new(
              dataset_id="link_tbl",
              local_id="direction",
            ),
            operator="Eq",
            input=@model.TypedLiteral::string("bidirectional"),
          ),
        ]),
      ),
    ),
  )
  assert_eq(rel_a.from_role.at().length(), 2)

  // Check links
  assert_eq(
    snap.links.items()[0].direction.value(),
    Some(@model.LinkDirection::Undirected),
  )
  assert_eq(
    snap.links.items()[1].direction.value(),
    Some(@model.LinkDirection::AToZ),
  )
}

///|
test "unusable supplemental alternatives leave relation roles unavailable" {
  let missing_choices =
    #|{"id":"link_attached_device"}
  let empty_choices =
    #|{"id":"link_attached_device","choices":[]}
  let malformed_choices =
    #|{"id":"link_attached_device","choices":{}}
  let malformed_choice =
    #|{"id":"link_attached_device","choices":[null]}
  let missing_role =
    #|{"id":"link_attached_device","choices":[{"from":{"dataset":"link_tbl"},"to":{"dataset":"device","role":"id"}}]}
  let mismatched_endpoints =
    #|{"id":"link_attached_device","choices":[{"from":{"dataset":"link_tbl","role":"a_device"},"to":{"dataset":"device","role":"id"}},{"from":{"dataset":"device","role":"id"},"to":{"dataset":"link_tbl","role":"z_device"}}]}
  let alternatives = [
    missing_choices,
    empty_choices,
    malformed_choices,
    malformed_choice,
    missing_role,
    mismatched_endpoints,
    merged_alternative + "," + merged_alternative,
  ]
  for alternative_declarations in alternatives {
    let outcome = @telora.adapt_telora_str(
      full_fixture_json(alternative_declarations~),
      sha256=fixture_sha,
    )
    let relations = outcome.snapshot().unwrap().as_snapshot().relations
    let merged = relations.items()[1]
    assert_eq(
      merged.from_role.reason(),
      Some(@model.UnavailableReason::Omitted),
    )
    assert_eq(merged.to_role.reason(), Some(@model.UnavailableReason::Omitted))
  }
}

///|
test "reordered instructions update evidence pointers without changing model observations" {
  let other_sha = "2222222222222222222222222222222222222222222222222222222222222222"
  let orig = @telora.adapt_telora_str(
    full_fixture_json(reordered=false),
    sha256=fixture_sha,
  )
  let reord = @telora.adapt_telora_str(
    full_fixture_json(reordered=true),
    sha256=other_sha,
  )
  let snap_a = orig.snapshot().unwrap().as_snapshot()
  let snap_b = reord.snapshot().unwrap().as_snapshot()
  assert_not_eq(snap_a, snap_b)
  assert_false(snap_a.same_artifact(snap_b))
  assert_true(snap_a.same_observation(snap_b))
  let rel_a = snap_a.relations.items()[0]
  let rel_b = snap_b.relations
    .items()
    .iter()
    .find_first(r => r.id == rel_a.id)
    .unwrap()
  assert_not_eq(rel_a.at, rel_b.at)
  assert_eq(
    rel_b.from_role.at(),
    @model.EvidencePaths::parse([
      "/entries/ontology.knowledge/data/instructions/1/1/relations/0/from/role",
    ]),
  )
}

///|
test "adapter rejects invalid utf8, duplicates, unsupported profiles, conflicts, and limit breaches" {
  // 1. Invalid UTF-8
  let bad_utf8 = @telora.adapt_telora_bytes(b"\xff\xfe", sha256=fixture_sha)
  assert_eq(bad_utf8.diagnostics()[0].stage, @diagnostic.Stage::Utf8)
  assert_eq(bad_utf8.diagnostics()[0].code, "invalid_utf8")

  // 2. Duplicate JSON key
  let dup_json = @telora.adapt_telora_str(
    "{\"version\":1,\"version\":1}",
    sha256=fixture_sha,
  )
  assert_eq(dup_json.diagnostics()[0].stage, @diagnostic.Stage::JsonParse)
  assert_eq(dup_json.diagnostics()[0].code, "duplicate_json_key")

  // 3. Unsupported version
  let bad_ver = @telora.adapt_telora_str(
    "{\"version\":2,\"entries\":{}}",
    sha256=fixture_sha,
  )
  assert_eq(bad_ver.diagnostics()[0].stage, @diagnostic.Stage::Adapt)
  assert_eq(bad_ver.diagnostics()[0].code, "unsupported_build_info_version")
  assert_eq(bad_ver.diagnostics()[0].path.raw, "/version")

  // 4. Unsupported knowledge_contract
  let bad_prof = @telora.adapt_telora_str(
    "{\"version\":1,\"entries\":{\"ontology.knowledge\":{\"knowledge_contract\":\"other-v2\",\"data\":{\"instructions\":[]}}}}",
    sha256=fixture_sha,
  )
  assert_eq(bad_prof.diagnostics()[0].code, "unsupported_profile")
  assert_eq(
    bad_prof.diagnostics()[0].path.raw,
    "/entries/ontology.knowledge/knowledge_contract",
  )

  // 5. Missing capabilities instruction
  let missing_caps = @telora.adapt_telora_str(
    "{\"version\":1,\"entries\":{\"ontology.knowledge\":{\"knowledge_contract\":\"ontology-knowledge-javascript-v1\",\"data\":{\"instructions\":[]}}}}",
    sha256=fixture_sha,
  )
  assert_eq(missing_caps.diagnostics()[0].code, "missing_instruction")

  // 6. Duplicate capabilities instruction
  let dup_caps = @telora.adapt_telora_str(
    "{\"version\":1,\"entries\":{\"ontology.knowledge\":{\"knowledge_contract\":\"ontology-knowledge-javascript-v1\",\"data\":{\"instructions\":[[\"capabilities\",{\"relations\":[]}],[\"capabilities\",{\"relations\":[]}]]}}}}",
    sha256=fixture_sha,
  )
  assert_eq(dup_caps.diagnostics()[0].code, "duplicate_instruction")
  assert_eq(
    dup_caps.diagnostics()[0].path.raw,
    "/entries/ontology.knowledge/data/instructions/1",
  )

  // 7. Conflicting supplemental relation roles
  let conflict_roles =
    #|{"version":1,"entries":{"ontology.knowledge":{"knowledge_contract":"ontology-knowledge-javascript-v1","data":{"instructions":[
    #|  ["dataset",{"id":"a","kind":"Entity","fields":[{"name":"id","type":"String","nullable":false}]}],
    #|  ["dataset",{"id":"b","kind":"Entity","fields":[{"name":"id","type":"String","nullable":false}]}],
    #|  ["capabilities",{"dimensions":[],"measures":[],"relations":[{"id":"r1","from_dataset":"a","to_dataset":"b","cardinality":{"from":"Many0","to":"One"},"guard":null,"key":{"op":"eq","from":"id","to":"id"}}],"links":[]}],
    #|  ["relations",{"relations":[
    #|    {"id":"r1","from":{"dataset":"a","role":"role_1"},"to":{"dataset":"b","role":"id"}},
    #|    {"id":"r1","from":{"dataset":"a","role":"role_2"},"to":{"dataset":"b","role":"id"}}
    #|  ]}]
    #|]}}}}
  let res_conflict = @telora.adapt_telora_str(
    conflict_roles,
    sha256=fixture_sha,
  )
  assert_eq(res_conflict.diagnostics()[0].stage, @diagnostic.Stage::Adapt)
  assert_eq(res_conflict.diagnostics()[0].code, "conflicting_facts")
  assert_eq(
    res_conflict.diagnostics()[0].path.raw,
    "/entries/ontology.knowledge/data/instructions/3/1/relations/1/from/role",
  )

  // 8. Malformed prefer arity
  let bad_prefer =
    #|{"version":1,"entries":{"ontology.knowledge":{"knowledge_contract":"ontology-knowledge-javascript-v1","data":{"instructions":[
    #|  ["dataset",{"id":"a","kind":"Entity","fields":[{"name":"id","type":"String","nullable":false}]}],
    #|  ["capabilities",{"dimensions":[],"measures":[],"relations":[{"id":"r1","from_dataset":"a","to_dataset":"a","cardinality":{"from":"Many0","to":"One"},"guard":null,"key":{"op":"prefer","inputs":[{"op":"eq","from":"id","to":"id"}]}}],"links":[]}]
    #|]}}}}
  let res_prefer = @telora.adapt_telora_str(bad_prefer, sha256=fixture_sha)
  assert_eq(res_prefer.diagnostics()[0].code, "invalid_arity")

  // 9. Duplicate capability relation ID caught by shared validation
  let dup_rel_id =
    #|{"version":1,"entries":{"ontology.knowledge":{"knowledge_contract":"ontology-knowledge-javascript-v1","data":{"instructions":[
    #|  ["dataset",{"id":"a","kind":"Entity","fields":[{"name":"id","type":"String","nullable":false}]}],
    #|  ["capabilities",{"dimensions":[],"measures":[],"relations":[
    #|    {"id":"r1","from_dataset":"a","to_dataset":"a","cardinality":{"from":"Many0","to":"One"},"guard":null,"key":{"op":"eq","from":"id","to":"id"}},
    #|    {"id":"r1","from_dataset":"a","to_dataset":"a","cardinality":{"from":"Many0","to":"One"},"guard":null,"key":{"op":"eq","from":"id","to":"id"}}
    #|  ],"links":[]}]
    #|]}}}}
  let res_dup_rel = @telora.adapt_telora_str(dup_rel_id, sha256=fixture_sha)
  assert_eq(res_dup_rel.diagnostics()[0].stage, @diagnostic.Stage::Validate)
  assert_eq(res_dup_rel.diagnostics()[0].code, "duplicate_id")

  // 10. Resource limits (section bytes, records, expression depth)
  let over_bytes = @telora.adapt_telora_str(
    full_fixture_json(),
    sha256=fixture_sha,
    limits=@telora.Limits::new(max_section_bytes=64),
  )
  assert_eq(over_bytes.diagnostics()[0].code, "resource_limit_exceeded")

  let over_records = @telora.adapt_telora_str(
    full_fixture_json(),
    sha256=fixture_sha,
    limits=@telora.Limits::new(max_records=2),
  )
  assert_eq(over_records.diagnostics()[0].code, "resource_limit_exceeded")

  let over_depth = @telora.adapt_telora_str(
    full_fixture_json(),
    sha256=fixture_sha,
    limits=@telora.Limits::new(max_expression_depth=1),
  )
  assert_eq(over_depth.diagnostics()[0].code, "resource_limit_exceeded")
}

///|
test "subject binding mutation changes model observations even with identical digest" {
  let make_doc = (subj_field : String) => {
    "{\"version\":1,\"entries\":{\"ontology.knowledge\":{\"knowledge_contract\":\"ontology-knowledge-javascript-v1\",\"data\":{\"instructions\":[" +
    "[\"dataset\",{\"id\":\"device\",\"kind\":\"Entity\",\"subjects\":[{\"entity\":\"Device\",\"field\":\"" +
    subj_field +
    "\"}],\"fields\":[{\"name\":\"id\",\"type\":\"String\",\"nullable\":false},{\"name\":\"alias\",\"type\":\"String\",\"nullable\":true}]}]," +
    "[\"capabilities\",{\"dimensions\":[],\"measures\":[],\"relations\":[],\"links\":[]}]" +
    "]}}}}"
  }
  let res_id = @telora.adapt_telora_str(make_doc("id"), sha256=fixture_sha)
  let res_alias = @telora.adapt_telora_str(
    make_doc("alias"),
    sha256=fixture_sha,
  )
  assert_true(res_id.is_ok())
  assert_true(res_alias.is_ok())
  let snap_id = res_id.snapshot().unwrap().as_snapshot()
  let snap_alias = res_alias.snapshot().unwrap().as_snapshot()
  assert_true(snap_id.same_artifact(snap_alias))
  assert_not_eq(snap_id, snap_alias)
  assert_false(snap_id.same_observation(snap_alias))
}

///|
test "adapter enforces same lossless numeric precision rules as codec" {
  let make_guard_doc = (input_json : String) => {
    "{\"version\":1,\"entries\":{\"ontology.knowledge\":{\"knowledge_contract\":\"ontology-knowledge-javascript-v1\",\"data\":{\"instructions\":[" +
    "[\"dataset\",{\"id\":\"a\",\"kind\":\"Entity\",\"fields\":[{\"name\":\"id\",\"type\":\"String\",\"nullable\":false}]}]," +
    "[\"capabilities\",{\"dimensions\":[],\"measures\":[],\"relations\":[{\"id\":\"r1\",\"from_dataset\":\"a\",\"to_dataset\":\"a\",\"cardinality\":{\"from\":\"Many0\",\"to\":\"One\"},\"guard\":{\"field\":\"id\",\"op\":\"Eq\",\"input\":" +
    input_json +
    "},\"key\":{\"op\":\"eq\",\"from\":\"id\",\"to\":\"id\"}}],\"links\":[]}]" +
    "]}}}}"
  }

  for
    big in [
      "9007199254740992", "9007199254740993", "9007199254740993.0", "-9007199254740993e0",
      "1.0000000000000001", "1e-400",
    ] {
    let res = @telora.adapt_telora_str(make_guard_doc(big), sha256=fixture_sha)
    assert_false(res.is_ok())
    assert_eq(res.diagnostics()[0].stage, @diagnostic.Stage::Adapt)
    assert_eq(res.diagnostics()[0].code, "lossy_number")
    assert_eq(
      res.diagnostics()[0].path.raw,
      "/entries/ontology.knowledge/data/instructions/1/1/relations/0/guard/input",
    )
  }

  let res_wrapped = @telora.adapt_telora_str(
    make_guard_doc("{\"Number\":9007199254740993e0}"),
    sha256=fixture_sha,
  )
  assert_eq(res_wrapped.diagnostics()[0].code, "lossy_number")
  assert_eq(
    res_wrapped.diagnostics()[0].path.raw,
    "/entries/ontology.knowledge/data/instructions/1/1/relations/0/guard/input/Number",
  )

  let lossy_sampling =
    #|{"version":1,"entries":{"ontology.knowledge":{"knowledge_contract":"ontology-knowledge-javascript-v1","data":{"instructions":[
    #|  ["dataset",{"id":"a","kind":"Entity","fields":[{"name":"id","type":"String","nullable":false}]}],
    #|  ["capabilities",{"dimensions":[],"measures":[{"dataset":"a","id":"m1","anchor_field":"id","aggregate":"Count","sampling":{"limit":1.0000000000000001},"statistics":null}],"relations":[],"links":[]}]
    #|]}}}}
  let res_sampling = @telora.adapt_telora_str(
    lossy_sampling,
    sha256=fixture_sha,
  )
  assert_eq(res_sampling.diagnostics()[0].code, "lossy_number")
  assert_eq(
    res_sampling.diagnostics()[0].path.raw,
    "/entries/ontology.knowledge/data/instructions/1/1/measures/0/sampling/limit",
  )

  let lossy_version = make_guard_doc("0.5").replace(
    old="\"version\":1",
    new="\"version\":1.0000000000000001",
  )
  let res_version = @telora.adapt_telora_str(lossy_version, sha256=fixture_sha)
  assert_eq(res_version.diagnostics()[0].code, "lossy_number")
  assert_eq(res_version.diagnostics()[0].path.raw, "/version")
}
