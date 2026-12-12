///|
let zero_sha : String = "0000000000000000000000000000000000000000000000000000000000000000"

///|
fn ev(raw : String) -> @model.EvidencePaths raise @model.ModelError {
  @model.EvidencePaths::parse([raw])
}

///|
fn make_field(
  ds_id : String,
  local_id : String,
) -> @model.Field raise @model.ModelError {
  let at = ev("/fields")
  @model.Field::new(
    id=@model.FieldRef::new(dataset_id=ds_id, local_id~),
    persistent_id=@model.Fact::unavailable(
      @model.UnavailableReason::Omitted,
      at~,
    ),
    at~,
    physical_column=@model.Fact::known(Some(local_id), at~),
    logical_type=@model.Fact::known(
      @model.TypeDescriptor::nominal("string"),
      at~,
    ),
    storage_type=@model.Fact::known(None, at~),
    nullable=@model.Fact::known(false, at~),
    unit=@model.Fact::known(None, at~),
    declared_roles=@model.Fact::known(@model.TokenSet::empty(), at~),
  )
}

///|
fn make_dataset(
  id : String,
  fields : @model.Listing[@model.Field],
  subjects~ : ReadOnlyArray[@model.SubjectBinding] = ReadOnlyArray::from_array([]),
  grain~ : ReadOnlyArray[@model.FieldRef] = ReadOnlyArray::from_array([]),
  parent~ : @model.DatasetRef? = None,
) -> @model.Dataset raise @model.ModelError {
  let at = ev("/datasets")
  @model.Dataset::new(
    id=@model.DatasetRef::new(id),
    persistent_id=@model.Fact::unavailable(
      @model.UnavailableReason::Omitted,
      at~,
    ),
    at~,
    symbol=@model.Fact::known(id, at~),
    kind=@model.Fact::known("entity", at~),
    source=@model.Fact::known(None, at~),
    subjects=@model.Fact::known(subjects, at~),
    grain=@model.Fact::known(grain, at~),
    scope=@model.Fact::known(None, at~),
    parent=@model.Fact::known(parent, at~),
    clock=@model.Fact::known(None, at~),
    fields~,
    dimensions=@model.Listing::complete([], at~),
    measures=@model.Listing::complete([], at~),
  )
}

///|
fn make_source() -> @model.Source raise @model.ModelError {
  @model.Source::new(sha256=zero_sha, profile="test/v1", adapter="test/1.0")
}

///|
test "valid complete snapshot with compound guard referencing both endpoints" {
  let at = ev("/relations/0")
  let f_a = make_field("a", "id")
  let f_a_kind = make_field("a", "kind")
  let f_b = make_field("b", "id")
  let f_b_cls = make_field("b", "cls")
  let ds_a = make_dataset(
    "a",
    @model.Listing::complete([f_a, f_a_kind], at~),
    subjects=ReadOnlyArray::from_array([
      @model.SubjectBinding::new(entity="A", field=f_a.id),
    ]),
    grain=ReadOnlyArray::from_array([f_a.id]),
  )
  let ds_b = make_dataset(
    "b",
    @model.Listing::complete([f_b, f_b_cls], at~),
    grain=ReadOnlyArray::from_array([f_b.id]),
  )
  let guard_expr = @model.Guard::any([
    @model.Guard::comparison(
      operand=f_a_kind.id,
      operator="eq",
      input=@model.TypedLiteral::string("x"),
    ),
    @model.Guard::comparison(
      operand=f_b_cls.id,
      operator="eq",
      input=@model.TypedLiteral::string("y"),
    ),
  ])
  let rel = @model.Relation::new(
    id=@model.RelationRef::new("rel_ab"),
    persistent_id=@model.Fact::known(None, at~),
    at~,
    from=@model.Fact::known(ds_a.id, at~),
    to=@model.Fact::known(ds_b.id, at~),
    from_cardinality=@model.Fact::known(@model.Cardinality::ZeroOrMore, at~),
    to_cardinality=@model.Fact::known(@model.Cardinality::ZeroOrOne, at~),
    key=@model.Fact::known(@model.MatchKey::eq(from=f_a.id, to=f_b.id), at~),
    guard_=@model.Fact::known(Some(guard_expr), at~),
    from_role=@model.Fact::known(None, at~),
    to_role=@model.Fact::known(None, at~),
  )
  let snap = @model.Snapshot::new(
    source=make_source(),
    datasets=@model.Listing::complete([ds_a, ds_b], at~),
    relations=@model.Listing::complete([rel], at~),
    links=@model.Listing::complete([], at~),
  )
  let outcome = @validation.validate(snap)
  assert_true(outcome.is_valid())
  assert_eq(
    outcome.snapshot().map(@validation.ValidatedSnapshot::as_snapshot),
    Some(snap),
  )
}

///|
test "validated snapshot permits partial listings, unavailable facts, and unresolved refs into partial listings" {
  let at = ev("/partial")
  let f_a = make_field("a", "id")
  // Dataset a has a partial fields listing missing "unlisted_k", plus parent pointing to unlisted "missing_parent".
  let ds_a = make_dataset(
    "a",
    @model.Listing::partial(
      [f_a],
      reason=@model.UnavailableReason::Redacted,
      at~,
    ),
    grain=ReadOnlyArray::from_array([
      @model.FieldRef::new(dataset_id="a", local_id="unlisted_k"),
    ]),
    parent=Some(@model.DatasetRef::new("missing_parent")),
  )
  let rel = @model.Relation::new(
    id=@model.RelationRef::new("rel_partial"),
    persistent_id=@model.Fact::unavailable(
      @model.UnavailableReason::Omitted,
      at~,
    ),
    at~,
    from=@model.Fact::known(ds_a.id, at~),
    to=@model.Fact::unavailable(@model.UnavailableReason::Redacted, at~),
    from_cardinality=@model.Fact::known(@model.Cardinality::One, at~),
    to_cardinality=@model.Fact::unavailable(
      @model.UnavailableReason::Omitted,
      at~,
    ),
    key=@model.Fact::known(
      @model.MatchKey::eq(
        from=@model.FieldRef::new(dataset_id="a", local_id="unlisted_k"),
        to=@model.FieldRef::new(dataset_id="missing_b", local_id="id"),
      ),
      at~,
    ),
    guard_=@model.Fact::known(
      Some(
        @model.Guard::comparison(
          operand=@model.FieldRef::new(dataset_id="other", local_id="flag"),
          operator="eq",
          input=@model.TypedLiteral::boolean(true),
        ),
      ),
      at~,
    ),
    from_role=@model.Fact::known(None, at~),
    to_role=@model.Fact::known(None, at~),
  )
  let link = @model.Link::new(
    id=@model.LinkRef::new("link_partial"),
    persistent_id=@model.Fact::known(None, at~),
    at~,
    hub=@model.Fact::known(ds_a.id, at~),
    participant=@model.Fact::known(@model.DatasetRef::new("missing_b"), at~),
    a_relation=@model.Fact::known(
      Some(@model.RelationRef::new("missing_rel")),
      at~,
    ),
    z_relation=@model.Fact::known(None, at~),
    direction=@model.Fact::known(@model.LinkDirection::Undirected, at~),
    guard_=@model.Fact::known(None, at~),
  )
  let snap = @model.Snapshot::new(
    source=make_source(),
    datasets=@model.Listing::partial(
      [ds_a],
      reason=@model.UnavailableReason::Redacted,
      at~,
    ),
    relations=@model.Listing::partial(
      [rel],
      reason=@model.UnavailableReason::Omitted,
      at~,
    ),
    links=@model.Listing::complete([link], at~),
  )
  let outcome = @validation.validate(snap)
  assert_true(outcome.is_valid())
}

///|
test "header validation rejects unsupported format, major version, and required features" {
  let at = ev("/")
  let bad = @model.Snapshot::new(
    format="other/format",
    version=@model.Version::new(major=2, minor=0),
    requires=@model.TokenSet::new(["unknown-feature"]),
    source=make_source(),
    datasets=@model.Listing::complete([], at~),
    relations=@model.Listing::complete([], at~),
    links=@model.Listing::complete([], at~),
  )
  let outcome = @validation.validate(bad)
  assert_false(outcome.is_valid())
  let diags = outcome.diagnostics()
  assert_eq(diags.length(), 3)
  assert_eq(diags[0].stage, @diagnostic.Stage::Version)
  assert_eq(diags[0].code, "unsupported_format")
  assert_eq(diags[0].path.raw, "/format")
  assert_eq(diags[1].code, "unsupported_major_version")
  assert_eq(diags[1].path.raw, "/version/major")
  assert_eq(diags[2].code, "unsupported_required_feature")
  assert_eq(diags[2].path.raw, "/requires/0")
}

///|
test "validation rejects duplicate IDs, wrong owners, and dangling refs into complete listings" {
  let at = ev("/")
  let f_a = make_field("a", "id")
  let f_b_wrong = make_field("b", "id")
  // Dataset a has wrong-owner field f_b_wrong, duplicate field f_a, wrong-owner grain, and wrong/dangling subject fields.
  let ds_a1 = make_dataset(
    "a",
    @model.Listing::complete([f_a, f_a, f_b_wrong], at~),
    subjects=ReadOnlyArray::from_array([
      @model.SubjectBinding::new(entity="Wrong", field=f_b_wrong.id),
      @model.SubjectBinding::new(
        entity="Dangling",
        field=@model.FieldRef::new(dataset_id="a", local_id="missing_subj"),
      ),
    ]),
    grain=ReadOnlyArray::from_array([f_b_wrong.id]),
  )
  // Duplicate dataset "a"
  let ds_a2 = make_dataset("a", @model.Listing::complete([], at~))
  // Relation with wrong-owner key fields, wrong-owner guard field, and dangling dataset ref
  let rel = @model.Relation::new(
    id=@model.RelationRef::new("rel_bad"),
    persistent_id=@model.Fact::known(None, at~),
    at~,
    from=@model.Fact::known(ds_a1.id, at~),
    to=@model.Fact::known(@model.DatasetRef::new("missing_ds"), at~),
    from_cardinality=@model.Fact::known(@model.Cardinality::One, at~),
    to_cardinality=@model.Fact::known(@model.Cardinality::One, at~),
    key=@model.Fact::known(
      @model.MatchKey::prefer(
        primary=@model.MatchKey::eq(
          from=@model.FieldRef::new(dataset_id="c", local_id="x"),
          to=@model.FieldRef::new(dataset_id="a", local_id="missing_f"),
        ),
        fallback=@model.MatchKey::eq(from=f_a.id, to=f_b_wrong.id),
      ),
      at~,
    ),
    guard_=@model.Fact::known(
      Some(
        @model.Guard::all([
          @model.Guard::comparison(
            operand=@model.FieldRef::new(dataset_id="c", local_id="flag"),
            operator="eq",
            input=@model.TypedLiteral::boolean(true),
          ),
        ]),
      ),
      at~,
    ),
    from_role=@model.Fact::known(None, at~),
    to_role=@model.Fact::known(None, at~),
  )
  // Link with dangling relation ref and wrong-owner guard field
  let link = @model.Link::new(
    id=@model.LinkRef::new("link_bad"),
    persistent_id=@model.Fact::known(None, at~),
    at~,
    hub=@model.Fact::known(ds_a1.id, at~),
    participant=@model.Fact::known(ds_a1.id, at~),
    a_relation=@model.Fact::known(
      Some(@model.RelationRef::new("missing_rel")),
      at~,
    ),
    z_relation=@model.Fact::known(None, at~),
    direction=@model.Fact::known(@model.LinkDirection::AToZ, at~),
    guard_=@model.Fact::known(
      Some(
        @model.Guard::comparison(
          operand=f_b_wrong.id,
          operator="eq",
          input=@model.TypedLiteral::string("x"),
        ),
      ),
      at~,
    ),
  )

  let snap = @model.Snapshot::new(
    source=make_source(),
    datasets=@model.Listing::complete([ds_a1, ds_a2], at~),
    relations=@model.Listing::complete([rel], at~),
    links=@model.Listing::complete([link], at~),
  )
  let outcome = @validation.validate(snap)
  assert_false(outcome.is_valid())
  let diags = outcome.diagnostics()
  let has = (code : String, path : String) => {
    diags.any(d => d.code == code && d.path.raw == path)
  }
  assert_true(has("duplicate_id", "/datasets/items/0/fields/items/1/id"))
  assert_true(has("invalid_owner", "/datasets/items/0/fields/items/2/id"))
  assert_true(has("invalid_owner", "/datasets/items/0/grain/value/0"))
  assert_true(has("invalid_owner", "/datasets/items/0/subjects/value/0/field"))
  assert_true(
    has("dangling_reference", "/datasets/items/0/subjects/value/1/field"),
  )
  assert_true(has("duplicate_id", "/datasets/items/1/id"))
  assert_true(has("dangling_reference", "/relations/items/0/to/value"))
  assert_true(
    has("invalid_owner", "/relations/items/0/key/value/inputs/0/from"),
  )
  assert_true(
    has("dangling_reference", "/relations/items/0/key/value/inputs/0/to"),
  )
  assert_true(
    has("invalid_owner", "/relations/items/0/guard/value/inputs/0/operand"),
  )
  assert_true(has("dangling_reference", "/links/items/0/a_relation/value"))
  assert_true(has("invalid_owner", "/links/items/0/guard/value/operand"))
}
