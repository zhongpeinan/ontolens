///|
let golden_sha : String = "0000000000000000000000000000000000000000000000000000000000000000"

///|
fn build_golden_snapshot() -> @validation.ValidatedSnapshot raise {
  let at_ds = @model.EvidencePaths::parse(["/datasets/0"])
  let at_rel = @model.EvidencePaths::parse(["/relations/0"])
  let at_lnk = @model.EvidencePaths::parse(["/links/0"])
  let pid = @model.PersistentId::new(namespace_="urn:golden:v1", token="ds-hub")

  let ds_hub_id = @model.DatasetRef::new("hub")
  let ds_part_id = @model.DatasetRef::new("participant")
  let f_hub_tenant = @model.FieldRef::new(
    dataset_id="hub",
    local_id="tenant_id",
  )
  let f_hub_id = @model.FieldRef::new(dataset_id="hub", local_id="id")
  let f_hub_kind = @model.FieldRef::new(dataset_id="hub", local_id="kind")
  let f_hub_alt = @model.FieldRef::new(dataset_id="hub", local_id="alt_key")
  let f_part_tenant = @model.FieldRef::new(
    dataset_id="participant",
    local_id="tenant_id",
  )
  let f_part_id = @model.FieldRef::new(dataset_id="participant", local_id="id")
  let f_part_serial = @model.FieldRef::new(
    dataset_id="participant",
    local_id="serial",
  )
  let f_part_state = @model.FieldRef::new(
    dataset_id="participant",
    local_id="state",
  )

  let str_ty = @model.TypeDescriptor::nominal("string")
  let struct_ty = @model.TypeDescriptor::structured(
    @model.ProfilePayload::new(
      profile="golden/type-v1",
      raw=@model.JsonValue::object([
        ("precision", @model.JsonValue::number(10.0)),
        ("signed", @model.JsonValue::boolean(false)),
      ]),
    ),
  )

  let make_field = (
    id : @model.FieldRef,
    ty : @model.TypeDescriptor,
    nullable : Bool,
  ) => {
    @model.Field::new(
      id~,
      persistent_id=@model.Fact::known(None, at=at_ds),
      at=at_ds,
      physical_column=@model.Fact::known(Some(id.local_id), at=at_ds),
      logical_type=@model.Fact::known(ty, at=at_ds),
      storage_type=@model.Fact::known(Some(ty), at=at_ds),
      nullable=@model.Fact::known(nullable, at=at_ds),
      unit=@model.Fact::unavailable(@model.UnavailableReason::Omitted, at=at_ds),
      declared_roles=@model.Fact::known(@model.TokenSet::new(["key"]), at=at_ds),
    )
  }

  let dim_hub_kind = @model.Dimension::new(
    id=@model.DimensionRef::new(dataset_id="hub", local_id="kind_dim"),
    persistent_id=@model.Fact::unavailable(
      @model.UnavailableReason::Redacted,
      at=at_ds,
    ),
    at=at_ds,
    symbol=@model.Fact::known("hub_kind", at=at_ds),
    source_field=@model.Fact::known(Some(f_hub_kind), at=at_ds),
    output_type=@model.Fact::known(str_ty, at=at_ds),
    groupable=@model.Fact::known(false, at=at_ds),
    filterable=@model.Fact::known(true, at=at_ds),
    projectable=@model.Fact::unavailable(
      @model.UnavailableReason::Unsupported,
      at=at_ds,
    ),
    operators=@model.Fact::known(@model.TokenSet::new(["eq", "in"]), at=at_ds),
    utc_bucket=@model.Fact::known(None, at=at_ds),
  )

  let meas_hub_count = @model.Measure::new(
    id=@model.MeasureRef::new(dataset_id="hub", local_id="hub_count"),
    persistent_id=@model.Fact::known(None, at=at_ds),
    at=at_ds,
    symbol=@model.Fact::known("hub_count", at=at_ds),
    anchor=@model.Fact::known(Some(f_hub_id), at=at_ds),
    aggregation=@model.Fact::known("count", at=at_ds),
    sampling=@model.Fact::known(
      Some(
        @model.ProfilePayload::new(
          profile="golden/sampling-v1",
          raw=@model.JsonValue::object([
            ("window_sec", @model.JsonValue::number(60.0)),
          ]),
        ),
      ),
      at=at_ds,
    ),
    statistics=@model.Fact::known(None, at=at_ds),
  )

  let ds_hub = @model.Dataset::new(
    id=ds_hub_id,
    persistent_id=@model.Fact::known(Some(pid), at=at_ds),
    at=at_ds,
    symbol=@model.Fact::known("Hub", at=at_ds),
    kind=@model.Fact::known("fact", at=at_ds),
    source=@model.Fact::known(Some("core.hub"), at=at_ds),
    subjects=@model.Fact::known(
      ReadOnlyArray::from_array([
        @model.SubjectBinding::new(entity="topology", field=f_hub_id),
      ]),
      at=at_ds,
    ),
    grain=@model.Fact::known(
      ReadOnlyArray::from_array([f_hub_tenant, f_hub_id]),
      at=at_ds,
    ),
    scope=@model.Fact::known(None, at=at_ds),
    parent=@model.Fact::known(None, at=at_ds),
    clock=@model.Fact::known(
      Some(
        @model.ProfilePayload::new(
          profile="golden/clock-v1",
          raw=@model.JsonValue::string("ts"),
        ),
      ),
      at=at_ds,
    ),
    fields=@model.Listing::complete(
      [
        make_field(f_hub_tenant, struct_ty, false),
        make_field(f_hub_id, str_ty, false),
        make_field(f_hub_kind, str_ty, true),
        make_field(f_hub_alt, str_ty, true),
      ],
      at=at_ds,
    ),
    dimensions=@model.Listing::complete([dim_hub_kind], at=at_ds),
    measures=@model.Listing::complete([meas_hub_count], at=at_ds),
  )

  let at_part = @model.EvidencePaths::parse(["/datasets/1"])
  let ds_part = @model.Dataset::new(
    id=ds_part_id,
    persistent_id=@model.Fact::unavailable(
      @model.UnavailableReason::Omitted,
      at=at_part,
    ),
    at=at_part,
    symbol=@model.Fact::known("Participant", at=at_part),
    kind=@model.Fact::known("entity", at=at_part),
    source=@model.Fact::known(Some("core.participant"), at=at_part),
    subjects=@model.Fact::known(
      ReadOnlyArray::from_array([@model.SubjectBinding::new(entity="inventory")]),
      at=at_part,
    ),
    grain=@model.Fact::known(
      ReadOnlyArray::from_array([f_part_tenant, f_part_id]),
      at=at_part,
    ),
    scope=@model.Fact::known(None, at=at_part),
    parent=@model.Fact::known(None, at=at_part),
    clock=@model.Fact::known(None, at=at_part),
    fields=@model.Listing::partial(
      [
        make_field(f_part_tenant, struct_ty, false),
        make_field(f_part_id, str_ty, false),
        make_field(f_part_serial, str_ty, true),
        make_field(f_part_state, str_ty, false),
      ],
      reason=@model.UnavailableReason::Redacted,
      at=at_part,
    ),
    dimensions=@model.Listing::complete([], at=at_part),
    measures=@model.Listing::unavailable(
      reason=@model.UnavailableReason::Omitted,
      at=at_part,
    ),
  )

  let key_origins = @sorted_map.SortedMap::from_iter(
    [
      (
        @model.JsonPointer::parse("/inputs/0"),
        @model.EvidencePaths::parse(["/raw/branches/primary"]),
      ),
      (
        @model.JsonPointer::parse("/inputs/1"),
        @model.EvidencePaths::parse(["/raw/branches/fallback"]),
      ),
    ].iter(),
  )
  let match_key = @model.MatchKey::prefer(
    primary=@model.MatchKey::and_([
      @model.MatchKey::eq(from=f_hub_id, to=f_part_id),
      @model.MatchKey::eq(from=f_hub_tenant, to=f_part_tenant),
    ]),
    fallback=@model.MatchKey::or_([
      @model.MatchKey::eq(from=f_hub_alt, to=f_part_serial),
      @model.MatchKey::opaque_(
        @model.ProfilePayload::new(
          profile="golden/match-ext",
          raw=@model.JsonValue::object([
            ("mode", @model.JsonValue::string("fuzzy")),
          ]),
        ),
      ),
    ]),
  )

  let rel_guard = @model.Guard::all([
    @model.Guard::comparison(
      operand=f_hub_kind,
      operator="in",
      input=@model.TypedLiteral::array([
        @model.TypedLiteral::string("primary"),
        @model.TypedLiteral::int(42L),
        @model.TypedLiteral::number(1.5),
        @model.TypedLiteral::boolean(true),
        @model.TypedLiteral::null(),
        @model.TypedLiteral::profile(
          @model.ProfilePayload::new(
            profile="golden/lit-v1",
            raw=@model.JsonValue::string("custom"),
          ),
        ),
      ]),
    ),
    @model.Guard::any([
      @model.Guard::comparison(
        operand=f_part_state,
        operator="eq",
        input=@model.TypedLiteral::string("active"),
      ),
      @model.Guard::opaque_(
        @model.ProfilePayload::new(
          profile="golden/guard-ext",
          raw=@model.JsonValue::boolean(true),
        ),
      ),
    ]),
  ])

  let rel_primary = @model.Relation::new(
    id=@model.RelationRef::new("hub_primary_participant"),
    persistent_id=@model.Fact::known(None, at=at_rel),
    at=at_rel,
    from=@model.Fact::known(ds_hub_id, at=at_rel),
    to=@model.Fact::known(ds_part_id, at=at_rel),
    from_cardinality=@model.Fact::known(
      @model.Cardinality::ZeroOrMore,
      at=at_rel,
    ),
    to_cardinality=@model.Fact::known(
      @model.Cardinality::Opaque(
        @model.ProfilePayload::new(
          profile="golden/card-v1",
          raw=@model.JsonValue::string("at_most_one_per_tenant"),
        ),
      ),
      at=at_rel,
    ),
    key=@model.Fact::known(match_key, at=at_rel, origins=key_origins),
    guard_=@model.Fact::known(Some(rel_guard), at=at_rel),
    from_role=@model.Fact::known(Some("hub"), at=at_rel),
    to_role=@model.Fact::known(Some("a_end"), at=at_rel),
  )

  let link_main = @model.Link::new(
    id=@model.LinkRef::new("hub_participant_link"),
    persistent_id=@model.Fact::known(None, at=at_lnk),
    at=at_lnk,
    hub=@model.Fact::known(ds_hub_id, at=at_lnk),
    participant=@model.Fact::known(ds_part_id, at=at_lnk),
    a_relation=@model.Fact::known(Some(rel_primary.id), at=at_lnk),
    z_relation=@model.Fact::known(None, at=at_lnk),
    direction=@model.Fact::known(
      @model.LinkDirection::Opaque(
        @model.ProfilePayload::new(
          profile="golden/dir-v1",
          raw=@model.JsonValue::string("a_only"),
        ),
      ),
      at=at_lnk,
    ),
    guard_=@model.Fact::known(None, at=at_lnk),
  )

  let snap = @model.Snapshot::new(
    requires=@model.TokenSet::new(["model-ir/core"]),
    source=@model.Source::new(
      sha256=golden_sha,
      profile="golden/v1",
      revision="2026.12",
      adapter="golden/1.0",
    ),
    datasets=@model.Listing::complete(
      [ds_part, ds_hub],
      at=@model.EvidencePaths::parse(["/datasets"]),
    ),
    relations=@model.Listing::complete(
      [rel_primary],
      at=@model.EvidencePaths::parse(["/relations"]),
    ),
    links=@model.Listing::complete(
      [link_main],
      at=@model.EvidencePaths::parse(["/links"]),
    ),
  )
  match
    @validation.validate(
      snap,
      supported_features=@model.TokenSet::new(["model-ir/core"]),
    ) {
    Valid(v) => v
    Invalid(diags) => fail("golden snapshot failed validation: " + repr(diags))
  }
}

///|
let golden_json : String =
  #|{"format":"ontolens/model-ir","version":{"major":1,"minor":0},"requires":["model-ir/core"],"source":{"sha256":"0000000000000000000000000000000000000000000000000000000000000000","profile":"golden/v1","revision":"2026.12","adapter":"golden/1.0"},"datasets":{"coverage":"complete","items":[{"id":["dataset","hub"],"persistent_id":{"state":"known","value":{"namespace":"urn:golden:v1","token":"ds-hub"},"at":["/datasets/0"]},"at":["/datasets/0"],"symbol":{"state":"known","value":"Hub","at":["/datasets/0"]},"kind":{"state":"known","value":"fact","at":["/datasets/0"]},"source":{"state":"known","value":"core.hub","at":["/datasets/0"]},"subjects":{"state":"known","value":[{"entity":"topology","field":["field","hub","id"]}],"at":["/datasets/0"]},"grain":{"state":"known","value":[["field","hub","tenant_id"],["field","hub","id"]],"at":["/datasets/0"]},"scope":{"state":"known","value":null,"at":["/datasets/0"]},"parent":{"state":"known","value":null,"at":["/datasets/0"]},"clock":{"state":"known","value":{"profile":"golden/clock-v1","raw":"ts"},"at":["/datasets/0"]},"fields":{"coverage":"complete","items":[{"id":["field","hub","alt_key"],"persistent_id":{"state":"known","value":null,"at":["/datasets/0"]},"at":["/datasets/0"],"physical_column":{"state":"known","value":"alt_key","at":["/datasets/0"]},"logical_type":{"state":"known","value":"string","at":["/datasets/0"]},"storage_type":{"state":"known","value":"string","at":["/datasets/0"]},"nullable":{"state":"known","value":true,"at":["/datasets/0"]},"unit":{"state":"unavailable","reason":"omitted","at":["/datasets/0"]},"declared_roles":{"state":"known","value":["key"],"at":["/datasets/0"]}},{"id":["field","hub","id"],"persistent_id":{"state":"known","value":null,"at":["/datasets/0"]},"at":["/datasets/0"],"physical_column":{"state":"known","value":"id","at":["/datasets/0"]},"logical_type":{"state":"known","value":"string","at":["/datasets/0"]},"storage_type":{"state":"known","value":"string","at":["/datasets/0"]},"nullable":{"state":"known","value":false,"at":["/datasets/0"]},"unit":{"state":"unavailable","reason":"omitted","at":["/datasets/0"]},"declared_roles":{"state":"known","value":["key"],"at":["/datasets/0"]}},{"id":["field","hub","kind"],"persistent_id":{"state":"known","value":null,"at":["/datasets/0"]},"at":["/datasets/0"],"physical_column":{"state":"known","value":"kind","at":["/datasets/0"]},"logical_type":{"state":"known","value":"string","at":["/datasets/0"]},"storage_type":{"state":"known","value":"string","at":["/datasets/0"]},"nullable":{"state":"known","value":true,"at":["/datasets/0"]},"unit":{"state":"unavailable","reason":"omitted","at":["/datasets/0"]},"declared_roles":{"state":"known","value":["key"],"at":["/datasets/0"]}},{"id":["field","hub","tenant_id"],"persistent_id":{"state":"known","value":null,"at":["/datasets/0"]},"at":["/datasets/0"],"physical_column":{"state":"known","value":"tenant_id","at":["/datasets/0"]},"logical_type":{"state":"known","value":{"profile":"golden/type-v1","raw":{"precision":10,"signed":false}},"at":["/datasets/0"]},"storage_type":{"state":"known","value":{"profile":"golden/type-v1","raw":{"precision":10,"signed":false}},"at":["/datasets/0"]},"nullable":{"state":"known","value":false,"at":["/datasets/0"]},"unit":{"state":"unavailable","reason":"omitted","at":["/datasets/0"]},"declared_roles":{"state":"known","value":["key"],"at":["/datasets/0"]}}],"at":["/datasets/0"]},"dimensions":{"coverage":"complete","items":[{"id":["dimension","hub","kind_dim"],"persistent_id":{"state":"unavailable","reason":"redacted","at":["/datasets/0"]},"at":["/datasets/0"],"symbol":{"state":"known","value":"hub_kind","at":["/datasets/0"]},"source_field":{"state":"known","value":["field","hub","kind"],"at":["/datasets/0"]},"output_type":{"state":"known","value":"string","at":["/datasets/0"]},"groupable":{"state":"known","value":false,"at":["/datasets/0"]},"filterable":{"state":"known","value":true,"at":["/datasets/0"]},"projectable":{"state":"unavailable","reason":"unsupported","at":["/datasets/0"]},"operators":{"state":"known","value":["eq","in"],"at":["/datasets/0"]},"utc_bucket":{"state":"known","value":null,"at":["/datasets/0"]}}],"at":["/datasets/0"]},"measures":{"coverage":"complete","items":[{"id":["measure","hub","hub_count"],"persistent_id":{"state":"known","value":null,"at":["/datasets/0"]},"at":["/datasets/0"],"symbol":{"state":"known","value":"hub_count","at":["/datasets/0"]},"anchor":{"state":"known","value":["field","hub","id"],"at":["/datasets/0"]},"aggregation":{"state":"known","value":"count","at":["/datasets/0"]},"sampling":{"state":"known","value":{"profile":"golden/sampling-v1","raw":{"window_sec":60}},"at":["/datasets/0"]},"statistics":{"state":"known","value":null,"at":["/datasets/0"]}}],"at":["/datasets/0"]}},{"id":["dataset","participant"],"persistent_id":{"state":"unavailable","reason":"omitted","at":["/datasets/1"]},"at":["/datasets/1"],"symbol":{"state":"known","value":"Participant","at":["/datasets/1"]},"kind":{"state":"known","value":"entity","at":["/datasets/1"]},"source":{"state":"known","value":"core.participant","at":["/datasets/1"]},"subjects":{"state":"known","value":[{"entity":"inventory","field":null}],"at":["/datasets/1"]},"grain":{"state":"known","value":[["field","participant","tenant_id"],["field","participant","id"]],"at":["/datasets/1"]},"scope":{"state":"known","value":null,"at":["/datasets/1"]},"parent":{"state":"known","value":null,"at":["/datasets/1"]},"clock":{"state":"known","value":null,"at":["/datasets/1"]},"fields":{"coverage":"partial","items":[{"id":["field","participant","id"],"persistent_id":{"state":"known","value":null,"at":["/datasets/0"]},"at":["/datasets/0"],"physical_column":{"state":"known","value":"id","at":["/datasets/0"]},"logical_type":{"state":"known","value":"string","at":["/datasets/0"]},"storage_type":{"state":"known","value":"string","at":["/datasets/0"]},"nullable":{"state":"known","value":false,"at":["/datasets/0"]},"unit":{"state":"unavailable","reason":"omitted","at":["/datasets/0"]},"declared_roles":{"state":"known","value":["key"],"at":["/datasets/0"]}},{"id":["field","participant","serial"],"persistent_id":{"state":"known","value":null,"at":["/datasets/0"]},"at":["/datasets/0"],"physical_column":{"state":"known","value":"serial","at":["/datasets/0"]},"logical_type":{"state":"known","value":"string","at":["/datasets/0"]},"storage_type":{"state":"known","value":"string","at":["/datasets/0"]},"nullable":{"state":"known","value":true,"at":["/datasets/0"]},"unit":{"state":"unavailable","reason":"omitted","at":["/datasets/0"]},"declared_roles":{"state":"known","value":["key"],"at":["/datasets/0"]}},{"id":["field","participant","state"],"persistent_id":{"state":"known","value":null,"at":["/datasets/0"]},"at":["/datasets/0"],"physical_column":{"state":"known","value":"state","at":["/datasets/0"]},"logical_type":{"state":"known","value":"string","at":["/datasets/0"]},"storage_type":{"state":"known","value":"string","at":["/datasets/0"]},"nullable":{"state":"known","value":false,"at":["/datasets/0"]},"unit":{"state":"unavailable","reason":"omitted","at":["/datasets/0"]},"declared_roles":{"state":"known","value":["key"],"at":["/datasets/0"]}},{"id":["field","participant","tenant_id"],"persistent_id":{"state":"known","value":null,"at":["/datasets/0"]},"at":["/datasets/0"],"physical_column":{"state":"known","value":"tenant_id","at":["/datasets/0"]},"logical_type":{"state":"known","value":{"profile":"golden/type-v1","raw":{"precision":10,"signed":false}},"at":["/datasets/0"]},"storage_type":{"state":"known","value":{"profile":"golden/type-v1","raw":{"precision":10,"signed":false}},"at":["/datasets/0"]},"nullable":{"state":"known","value":false,"at":["/datasets/0"]},"unit":{"state":"unavailable","reason":"omitted","at":["/datasets/0"]},"declared_roles":{"state":"known","value":["key"],"at":["/datasets/0"]}}],"reason":"redacted","at":["/datasets/1"]},"dimensions":{"coverage":"complete","items":[],"at":["/datasets/1"]},"measures":{"coverage":"unavailable","items":[],"reason":"omitted","at":["/datasets/1"]}}],"at":["/datasets"]},"relations":{"coverage":"complete","items":[{"id":["relation","hub_primary_participant"],"persistent_id":{"state":"known","value":null,"at":["/relations/0"]},"at":["/relations/0"],"from":{"state":"known","value":["dataset","hub"],"at":["/relations/0"]},"to":{"state":"known","value":["dataset","participant"],"at":["/relations/0"]},"from_cardinality":{"state":"known","value":"zero_or_more","at":["/relations/0"]},"to_cardinality":{"state":"known","value":{"profile":"golden/card-v1","raw":"at_most_one_per_tenant"},"at":["/relations/0"]},"key":{"state":"known","value":{"op":"prefer","inputs":[{"op":"and","inputs":[{"op":"eq","from":["field","hub","id"],"to":["field","participant","id"]},{"op":"eq","from":["field","hub","tenant_id"],"to":["field","participant","tenant_id"]}]},{"op":"or","inputs":[{"op":"eq","from":["field","hub","alt_key"],"to":["field","participant","serial"]},{"op":"opaque","profile":"golden/match-ext","raw":{"mode":"fuzzy"}}]}]},"at":["/relations/0"],"origins":{"/inputs/0":["/raw/branches/primary"],"/inputs/1":["/raw/branches/fallback"]}},"guard":{"state":"known","value":{"op":"all","inputs":[{"op":"comparison","operand":["field","hub","kind"],"operator":"in","input":{"kind":"array","items":[{"kind":"string","value":"primary"},{"kind":"int","value":"42"},{"kind":"number","value":1.5},{"kind":"bool","value":true},{"kind":"null"},{"kind":"profile","profile":"golden/lit-v1","raw":"custom"}]}},{"op":"any","inputs":[{"op":"comparison","operand":["field","participant","state"],"operator":"eq","input":{"kind":"string","value":"active"}},{"op":"opaque","profile":"golden/guard-ext","raw":true}]}]},"at":["/relations/0"]},"from_role":{"state":"known","value":"hub","at":["/relations/0"]},"to_role":{"state":"known","value":"a_end","at":["/relations/0"]}}],"at":["/relations"]},"links":{"coverage":"complete","items":[{"id":["link","hub_participant_link"],"persistent_id":{"state":"known","value":null,"at":["/links/0"]},"at":["/links/0"],"hub":{"state":"known","value":["dataset","hub"],"at":["/links/0"]},"participant":{"state":"known","value":["dataset","participant"],"at":["/links/0"]},"a_relation":{"state":"known","value":["relation","hub_primary_participant"],"at":["/links/0"]},"z_relation":{"state":"known","value":null,"at":["/links/0"]},"direction":{"state":"known","value":{"profile":"golden/dir-v1","raw":"a_only"},"at":["/links/0"]},"guard":{"state":"known","value":null,"at":["/links/0"]}}],"at":["/links"]}}

///|
test "golden snapshot round-trips identically and matches canonical encoding" {
  let validated = build_golden_snapshot()
  let encoded = @codec.encode_validated_str(validated)
  assert_eq(encoded, golden_json)
  let bytes = @codec.encode_validated_utf8(validated)
  let features = @model.TokenSet::new(["model-ir/core"])
  let decoded = @codec.decode_utf8(bytes, supported_features=features)
  assert_true(decoded.is_ok())
  let round_tripped = decoded.value().unwrap()
  assert_true(
    validated.as_snapshot().same_observation(round_tripped.as_snapshot()),
  )
  let re_encoded = @codec.encode_validated_str(round_tripped)
  assert_eq(re_encoded, golden_json)
  let second = @codec.decode_str(re_encoded, supported_features=features)
  assert_true(second.is_ok())
  assert_eq(second.value(), Some(round_tripped))
}

///|
test "inspection reports found records and query-specific coverage" {
  let index = @index.SemanticIndex::new(build_golden_snapshot())
  let dataset = @model.DatasetRef::new("participant")
  let entity = @json.parse(@codec.encode_inspection_entity(index, dataset))
  assert_true(
    entity
    is {
      "status": String("found"),
      "at": Array([String("/datasets/1")]),
      "record": { "id": Array([String("dataset"), String("participant")]), .. },
      "fields": { "count": Number(4.0, ..), "coverage": String("partial"), .. },
      "measures": {
        "count": Number(0.0, ..),
        "coverage": String("unavailable"),
        ..
      },
      "incoming": {
        "count": Number(1.0, ..),
        "coverage": String("complete"),
        ..
      },
      "outgoing": {
        "count": Number(0.0, ..),
        "coverage": String("complete"),
        ..
      },
      ..
    },
  )
  let relation = @model.RelationRef::new("hub_primary_participant")
  let detail = @json.parse(@codec.encode_inspection_relation(index, relation))
  assert_true(
    detail
    is {
      "status": String("found"),
      "record": {
        "key": {
          "value": { "op": String("prefer"), .. },
          "origins": {
            "/inputs/0": Array([String("/raw/branches/primary")]),
            ..
          },
          ..
        },
        ..
      },
      ..
    },
  )
}

///|
test "inspection reports absence with complete coverage evidence" {
  let index = @index.SemanticIndex::new(build_golden_snapshot())
  let missing = @model.RelationRef::new("missing")
  let detail = @json.parse(@codec.encode_inspection_relation(index, missing))
  assert_true(
    detail
    is {
      "status": String("absent"),
      "coverage": String("complete"),
      "at": Array([String("/relations")]),
      "reason": Null,
      ..
    },
  )
}

///|
test "inspection reports unobserved identifiers with partial coverage evidence" {
  let golden = build_golden_snapshot().as_snapshot()
  let snapshot = @model.Snapshot::new(
    requires=golden.requires,
    source=golden.source,
    datasets=@model.Listing::partial(
      [..golden.datasets.items()],
      reason=Redacted,
      at=@model.EvidencePaths::parse(["/datasets"]),
    ),
    relations=golden.relations,
    links=golden.links,
  )
  guard @validation.validate(snapshot, supported_features=golden.requires)
    is Valid(validated) else {
    fail("partial snapshot failed validation")
  }
  let index = @index.SemanticIndex::new(validated)
  let missing = @model.DatasetRef::new("missing")
  let detail = @json.parse(@codec.encode_inspection_entity(index, missing))
  assert_true(
    detail
    is {
      "status": String("unobserved"),
      "coverage": String("partial"),
      "at": Array([String("/datasets")]),
      "reason": String("redacted"),
      ..
    },
  )
}
