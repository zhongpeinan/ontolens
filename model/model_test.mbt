///|
fn ptr(raw : String) -> @model.EvidencePaths raise @model.ModelError {
  @model.EvidencePaths::parse([raw])
}

///|
test "scoped references separate same-named members across owners and kinds" {
  let f_a = @model.FieldRef::new(dataset_id="owner_a", local_id="id")
  let f_b = @model.FieldRef::new(dataset_id="owner_b", local_id="id")
  assert_not_eq(f_a, f_b)
  assert_not_eq(f_a.owner(), f_b.owner())
  assert_eq(f_a.owner(), @model.DatasetRef::new("owner_a"))

  let d_a = @model.DimensionRef::new(dataset_id="owner_a", local_id="id")
  let m_a = @model.MeasureRef::new(dataset_id="owner_a", local_id="id")
  let ds_a = @model.DatasetRef::new("owner_a")
  let rel_a = @model.RelationRef::new("owner_a")
  let link_a = @model.LinkRef::new("owner_a")

  let s_field = @model.ScopedRef::Field(f_a)
  let s_dim = @model.ScopedRef::Dimension(d_a)
  let s_meas = @model.ScopedRef::Measure(m_a)
  let s_ds = @model.ScopedRef::Dataset(ds_a)
  let s_rel = @model.ScopedRef::Relation(rel_a)
  let s_link = @model.ScopedRef::Link(link_a)

  assert_not_eq(s_field, s_dim)
  assert_not_eq(s_field, s_meas)
  assert_not_eq(s_dim, s_meas)
  assert_not_eq(s_ds, s_rel)
  assert_not_eq(s_rel, s_link)
  assert_eq(s_field.kind_tag(), "field")
  assert_eq(s_dim.kind_tag(), "dimension")
  assert_eq(s_meas.kind_tag(), "measure")
  assert_eq(s_ds.kind_tag(), "dataset")
  assert_eq(s_rel.kind_tag(), "relation")
  assert_eq(s_link.kind_tag(), "link")
}

///|
test "persistent identity is separated from scoped IDs and public symbols" {
  let pid_1 = @model.PersistentId::new(
    namespace_="urn:example:v1",
    token="tok-1",
  )
  let pid_2 = @model.PersistentId::new(
    namespace_="urn:example:v2",
    token="tok-1",
  )
  assert_not_eq(pid_1, pid_2)

  let at = ptr("/datasets/0/dimensions/0")
  let ty = @model.TypeDescriptor::nominal("string")
  let dim_before = @model.Dimension::new(
    id=@model.DimensionRef::new(dataset_id="ds_1", local_id="m17"),
    persistent_id=@model.Fact::known(Some(pid_1), at~),
    at~,
    symbol=@model.Fact::known("legacy_name", at~),
    source_field=@model.Fact::known(
      Some(@model.FieldRef::new(dataset_id="ds_1", local_id="col_a")),
      at~,
    ),
    output_type=@model.Fact::known(ty, at~),
    groupable=@model.Fact::known(true, at~),
    filterable=@model.Fact::known(true, at~),
    projectable=@model.Fact::known(true, at~),
    operators=@model.Fact::known(@model.TokenSet::new(["eq"]), at~),
    utc_bucket=@model.Fact::known(None, at~),
  )
  let dim_renamed = @model.Dimension::new(
    id=dim_before.id,
    persistent_id=dim_before.persistent_id,
    at~,
    symbol=@model.Fact::known("new_public_name", at~),
    source_field=dim_before.source_field,
    output_type=dim_before.output_type,
    groupable=dim_before.groupable,
    filterable=dim_before.filterable,
    projectable=dim_before.projectable,
    operators=dim_before.operators,
    utc_bucket=dim_before.utc_bucket,
  )
  assert_eq(dim_before.id, dim_renamed.id)
  assert_eq(dim_before.persistent_id, dim_renamed.persistent_id)
  assert_not_eq(dim_before.symbol, dim_renamed.symbol)
}

///|
test "utf8 comparison orders supplementary scalar values after BMP private-use" {
  // U+E000 (UTF-8: EE 80 80) < U+10000 (UTF-8: F0 90 80 80)
  // UTF-16 code-unit comparison would invert this because surrogate 0xD800 < 0xE000.
  assert_true(@model.compare_utf8("\u{E000}", "\u{10000}") < 0)
  assert_true(@model.compare_utf8("\u{10000}", "\u{E000}") > 0)
  assert_true(@model.compare_utf8("a", "ab") < 0)
  assert_eq(@model.compare_utf8("same", "same"), 0)

  let r_bmp = @model.ScopedRef::Dataset(@model.DatasetRef::new("\u{E000}"))
  let r_sup = @model.ScopedRef::Dataset(@model.DatasetRef::new("\u{10000}"))
  assert_true(Compare::compare(r_bmp, r_sup) < 0)
  assert_true(
    Compare::compare(
      @model.ScopedRef::Dataset(@model.DatasetRef::new("z")),
      @model.ScopedRef::Relation(@model.RelationRef::new("a")),
    ) <
    0,
  )
}

///|
test "known null vs omitted vs redacted vs unsupported facts remain distinct" {
  let at = ptr("/item")
  let known_null : @model.Fact[@model.Guard?] = @model.Fact::known(None, at~)
  let omitted : @model.Fact[@model.Guard?] = @model.Fact::unavailable(
    @model.UnavailableReason::Omitted,
    at~,
  )
  let redacted : @model.Fact[@model.Guard?] = @model.Fact::unavailable(
    @model.UnavailableReason::Redacted,
    at~,
  )
  let unsupported : @model.Fact[@model.Guard?] = @model.Fact::unavailable(
    @model.UnavailableReason::Unsupported,
    at~,
  )

  assert_true(known_null.is_known())
  assert_false(known_null.is_unavailable())
  assert_eq(known_null.value(), Some(None))
  assert_eq(known_null.reason(), None)

  assert_false(omitted.is_known())
  assert_true(omitted.is_unavailable())
  assert_eq(omitted.value(), None)
  assert_eq(omitted.reason(), Some(@model.UnavailableReason::Omitted))

  assert_not_eq(known_null, omitted)
  assert_not_eq(omitted, redacted)
  assert_not_eq(redacted, unsupported)

  // Known(false) vs Omitted vs Redacted for boolean capability
  let cap_false = @model.Fact::known(false, at=ptr("/groupable"))
  let cap_omitted : @model.Fact[Bool] = @model.Fact::unavailable(
    @model.UnavailableReason::Omitted,
    at=ptr("/"),
  )
  let cap_redacted : @model.Fact[Bool] = @model.Fact::unavailable(
    @model.UnavailableReason::Redacted,
    at=ptr("/"),
  )
  assert_not_eq(cap_false, cap_omitted)
  assert_not_eq(cap_omitted, cap_redacted)
  assert_eq(cap_false.map(fn(b) { !b }).value(), Some(true))
  assert_eq(
    cap_omitted.map(fn(b) { !b }).reason(),
    Some(@model.UnavailableReason::Omitted),
  )

  // Origins map preservation on Known, cleared by Fact::map, remapped by Fact::map_with_origins
  let origin_root = @model.JsonPointer::parse("/inputs/0")
  let origin_remapped = @model.JsonPointer::parse("/inputs/1")
  let origin_targets = @model.EvidencePaths::parse([
    "/entries/a/0/key", "/entries/b/1/key",
  ])
  let origins = @sorted_map.SortedMap::singleton(origin_root, origin_targets)
  let with_origins = @model.Fact::known("val", at~, origins~)
  assert_eq(with_origins.origins().get(origin_root), Some(origin_targets))
  assert_true(cap_omitted.origins().is_empty())

  let mapped = with_origins.map(s => s + "_transformed")
  assert_eq(mapped.value(), Some("val_transformed"))
  assert_eq(mapped.at(), at)
  assert_true(mapped.origins().is_empty())

  let remapped = with_origins.map_with_origins(s => s + "_swapped", old => {
    let mut next = @sorted_map.SortedMap::empty()
    match old.get(origin_root) {
      Some(ev) => next = next.insert(origin_remapped, ev)
      None => ()
    }
    next
  })
  assert_eq(remapped.origins().get(origin_root), None)
  assert_eq(remapped.origins().get(origin_remapped), Some(origin_targets))
}

///|
test "listings distinguish complete empty, partial empty, and unavailable" {
  let at = ptr("/relations")
  let complete_empty : @model.Listing[@model.RelationRef] = @model.Listing::complete(
    [],
    at~,
  )
  let partial_empty : @model.Listing[@model.RelationRef] = @model.Listing::partial(
    [],
    reason=@model.UnavailableReason::Redacted,
    at~,
  )
  let unavail : @model.Listing[@model.RelationRef] = @model.Listing::unavailable(
    reason=@model.UnavailableReason::Omitted,
    at=ptr(""),
  )

  assert_not_eq(complete_empty, partial_empty)
  assert_not_eq(partial_empty, unavail)

  assert_eq(complete_empty.coverage(), @model.Coverage::Complete)
  assert_true(complete_empty.is_complete())
  assert_eq(complete_empty.reason(), None)
  assert_true(complete_empty.is_empty())

  assert_eq(partial_empty.coverage(), @model.Coverage::Partial)
  assert_false(partial_empty.is_complete())
  assert_eq(partial_empty.reason(), Some(@model.UnavailableReason::Redacted))
  assert_eq(partial_empty.length(), 0)

  assert_eq(unavail.coverage(), @model.Coverage::Unavailable)
  assert_false(unavail.is_complete())
  assert_eq(unavail.reason(), Some(@model.UnavailableReason::Omitted))
  assert_true(unavail.items().is_empty())
}

///|
test "match keys preserve fallback order, combinator nesting, duplicates, and opaque nodes" {
  let left_a = @model.FieldRef::new(dataset_id="src", local_id="key_a")
  let left_b = @model.FieldRef::new(dataset_id="src", local_id="key_b")
  let right_a = @model.FieldRef::new(dataset_id="dst", local_id="id")
  let right_b = @model.FieldRef::new(dataset_id="dst", local_id="alt_id")

  let eq_a = @model.MatchKey::eq(from=left_a, to=right_a)
  let eq_b = @model.MatchKey::eq(from=left_b, to=right_b)

  let prefer_ab = @model.MatchKey::prefer(primary=eq_a, fallback=eq_b)
  let prefer_ba = @model.MatchKey::prefer(primary=eq_b, fallback=eq_a)
  let or_ab = @model.MatchKey::or_([eq_a, eq_b])
  let or_ba = @model.MatchKey::or_([eq_b, eq_a])

  assert_not_eq(prefer_ab, prefer_ba)
  assert_not_eq(prefer_ab, or_ab)
  assert_not_eq(or_ab, or_ba)
  assert_eq(prefer_ab.branch_count(), 2)
  assert_false(prefer_ab.contains_opaque())

  // Never flatten, sort, or deduplicate And/Or
  let nested_and = @model.MatchKey::and_([
    eq_a,
    @model.MatchKey::and_([eq_a, eq_b]),
  ])
  let flat_and = @model.MatchKey::and_([eq_a, eq_a, eq_b])
  let dedup_and = @model.MatchKey::and_([eq_a, eq_b])
  assert_not_eq(nested_and, flat_and)
  assert_not_eq(flat_and, dedup_and)
  assert_eq(nested_and.branch_count(), 2)
  assert_eq(flat_and.branch_count(), 3)

  // Opaque subtree keeps outer Prefer inspectable
  let opaque_node = @model.MatchKey::opaque_(
    @model.ProfilePayload::new(
      profile="ext/v1",
      raw=@model.JsonValue::object([("op", @model.JsonValue::string("fuzzy"))]),
    ),
  )
  let prefer_with_opaque = @model.MatchKey::prefer(
    primary=eq_a,
    fallback=opaque_node,
  )
  assert_true(prefer_with_opaque.contains_opaque())
  assert_eq(prefer_with_opaque.branch_count(), 2)
}

///|
test "relations preserve guards, independent cardinalities, parallel edges, and self-loops" {
  let at = ptr("/relations/0")
  let ds_hub = @model.DatasetRef::new("hub")
  let ds_leaf = @model.DatasetRef::new("leaf")
  let key_1 = @model.MatchKey::eq(
    from=@model.FieldRef::new(dataset_id="hub", local_id="k1"),
    to=@model.FieldRef::new(dataset_id="leaf", local_id="id"),
  )
  let key_2 = @model.MatchKey::eq(
    from=@model.FieldRef::new(dataset_id="hub", local_id="k2"),
    to=@model.FieldRef::new(dataset_id="leaf", local_id="id"),
  )
  let guard_cmp = @model.Guard::comparison(
    operand=@model.FieldRef::new(dataset_id="hub", local_id="kind"),
    operator="eq",
    input=@model.TypedLiteral::string("primary"),
  )

  let rel_parallel_1 = @model.Relation::new(
    id=@model.RelationRef::new("rel_1"),
    persistent_id=@model.Fact::unavailable(
      @model.UnavailableReason::Omitted,
      at~,
    ),
    at~,
    from=@model.Fact::known(ds_hub, at~),
    to=@model.Fact::known(ds_leaf, at~),
    from_cardinality=@model.Fact::known(@model.Cardinality::ZeroOrMore, at~),
    to_cardinality=@model.Fact::known(@model.Cardinality::ZeroOrOne, at~),
    key=@model.Fact::known(key_1, at~),
    guard_=@model.Fact::known(Some(guard_cmp), at~),
    from_role=@model.Fact::known(Some("a_end"), at~),
    to_role=@model.Fact::known(None, at~),
  )
  let rel_parallel_2 = @model.Relation::new(
    id=@model.RelationRef::new("rel_2"),
    persistent_id=@model.Fact::unavailable(
      @model.UnavailableReason::Omitted,
      at~,
    ),
    at~,
    from=@model.Fact::known(ds_hub, at~),
    to=@model.Fact::known(ds_leaf, at~),
    from_cardinality=@model.Fact::known(@model.Cardinality::One, at~),
    to_cardinality=@model.Fact::unavailable(
      @model.UnavailableReason::Unsupported,
      at~,
    ),
    key=@model.Fact::known(key_2, at~),
    guard_=@model.Fact::known(None, at~),
    from_role=@model.Fact::known(Some("z_end"), at~),
    to_role=@model.Fact::unavailable(@model.UnavailableReason::Omitted, at~),
  )
  assert_not_eq(rel_parallel_1, rel_parallel_2)
  assert_not_eq(rel_parallel_1.id, rel_parallel_2.id)

  // Self-loop preserves distinct source/target field positions and redacted target
  let self_loop = @model.Relation::new(
    id=@model.RelationRef::new("self_rel"),
    persistent_id=@model.Fact::known(None, at~),
    at~,
    from=@model.Fact::known(ds_hub, at~),
    to=@model.Fact::known(ds_hub, at~),
    from_cardinality=@model.Fact::known(@model.Cardinality::ZeroOrMore, at~),
    to_cardinality=@model.Fact::known(@model.Cardinality::ZeroOrOne, at~),
    key=@model.Fact::known(
      @model.MatchKey::eq(
        from=@model.FieldRef::new(dataset_id="hub", local_id="parent_id"),
        to=@model.FieldRef::new(dataset_id="hub", local_id="id"),
      ),
      at~,
    ),
    guard_=@model.Fact::known(None, at~),
    from_role=@model.Fact::known(Some("child"), at~),
    to_role=@model.Fact::known(Some("parent"), at~),
  )
  assert_eq(self_loop.from.value(), self_loop.to.value())
  assert_not_eq(self_loop.from_role, self_loop.to_role)

  let incomplete_target_rel = @model.Relation::new(
    id=@model.RelationRef::new("partial_rel"),
    persistent_id=@model.Fact::known(None, at~),
    at~,
    from=@model.Fact::known(ds_hub, at~),
    to=@model.Fact::unavailable(@model.UnavailableReason::Redacted, at~),
    from_cardinality=@model.Fact::known(@model.Cardinality::One, at~),
    to_cardinality=@model.Fact::unavailable(
      @model.UnavailableReason::Redacted,
      at~,
    ),
    key=@model.Fact::unavailable(@model.UnavailableReason::Redacted, at~),
    guard_=@model.Fact::unavailable(@model.UnavailableReason::Omitted, at~),
    from_role=@model.Fact::known(None, at~),
    to_role=@model.Fact::known(None, at~),
  )
  assert_true(incomplete_target_rel.to.is_unavailable())
}

///|
test "dataset grain preserves order and empty scope does not imply parent" {
  let at = ptr("/datasets/0")
  let ds_id = @model.DatasetRef::new("events")
  let f1 = @model.FieldRef::new(dataset_id="events", local_id="tenant_id")
  let f2 = @model.FieldRef::new(dataset_id="events", local_id="event_id")

  let make_ds = fn(grain : ReadOnlyArray[@model.FieldRef]) {
    @model.Dataset::new(
      id=ds_id,
      persistent_id=@model.Fact::unavailable(
        @model.UnavailableReason::Omitted,
        at~,
      ),
      at~,
      symbol=@model.Fact::known("events", at~),
      kind=@model.Fact::known("fact", at~),
      source=@model.Fact::known(None, at~),
      subjects=@model.Fact::known(ReadOnlyArray::from_array([]), at~),
      grain=@model.Fact::known(grain, at~),
      scope=@model.Fact::known(None, at~),
      parent=@model.Fact::unavailable(@model.UnavailableReason::Omitted, at~),
      clock=@model.Fact::known(None, at~),
      fields=@model.Listing::complete([], at~),
      dimensions=@model.Listing::complete([], at~),
      measures=@model.Listing::complete([], at~),
    )
  }

  let ds_12 = make_ds(ReadOnlyArray::from_array([f1, f2]))
  let ds_21 = make_ds(ReadOnlyArray::from_array([f2, f1]))
  assert_not_eq(ds_12, ds_21)
  assert_eq(ds_12.scope.value(), Some(None))
  assert_eq(ds_12.parent.reason(), Some(@model.UnavailableReason::Omitted))
}

///|
test "evidence pointers, token sets, and json values canonicalize cleanly" {
  let root = @model.JsonPointer::parse("")
  assert_eq(root, @model.JsonPointer::root())
  let slash = @model.JsonPointer::parse("/")
  assert_eq(slash.raw, "/")
  let escaped = @model.JsonPointer::parse("/a~0b/c~1d")
  assert_eq(escaped.raw, "/a~0b/c~1d")

  let ev = @model.EvidencePaths::parse(["/z", "/a", "/z", ""])
  assert_eq(ev.length(), 3)
  assert_eq(ev.paths[0].raw, "")
  assert_eq(ev.paths[1].raw, "/a")
  assert_eq(ev.paths[2].raw, "/z")

  let tokens = @model.TokenSet::new(["gte", "eq", "gte", "in"])
  assert_eq(tokens.length(), 3)
  assert_true(tokens.contains("eq"))
  assert_true(tokens.contains("gte"))
  assert_false(tokens.contains("lt"))

  // JsonValue order-insensitive object equality and Json round-trip
  let obj_a = @model.JsonValue::object([
    ("b", @model.JsonValue::number(2.0, repr="2.0")),
    ("a", @model.JsonValue::boolean(true)),
  ])
  let obj_b = @model.JsonValue::object([
    ("a", @model.JsonValue::boolean(true)),
    ("b", @model.JsonValue::number(2.0)),
  ])
  assert_eq(obj_a, obj_b)
  let round_trip = @model.JsonValue::from_json(obj_a.to_json())
  assert_eq(round_trip, obj_a)
}

///|
fn expect_model_error(
  f : () -> Unit raise @model.ModelError,
  expected : @model.ModelError,
) -> Unit raise {
  let caught = try {
    f()
    false
  } catch {
    e => {
      assert_eq(e, expected)
      true
    }
  }
  assert_true(caught)
}

///|
test "invalid inputs raise specific ModelError variants" {
  expect_model_error(
    () => ignore(@model.DatasetRef::new("")),
    @model.EmptyIdentifier(kind="dataset_id"),
  )
  expect_model_error(
    () => ignore(@model.FieldRef::new(dataset_id="ds", local_id="")),
    @model.EmptyIdentifier(kind="field_id"),
  )
  expect_model_error(
    () => ignore(@model.JsonPointer::parse("missing_slash")),
    @model.InvalidJsonPointer(raw="missing_slash"),
  )
  expect_model_error(
    () => ignore(@model.JsonPointer::parse("/bad~2escape")),
    @model.InvalidJsonPointer(raw="/bad~2escape"),
  )
  expect_model_error(
    () => ignore(@model.JsonPointer::parse("/trailing~")),
    @model.InvalidJsonPointer(raw="/trailing~"),
  )
  expect_model_error(
    () => ignore(@model.EvidencePaths::new([])),
    @model.EmptyEvidencePaths,
  )
  expect_model_error(
    () => ignore(@model.Version::new(major=-1, minor=0)),
    @model.InvalidVersion(major=-1, minor=0),
  )
  expect_model_error(
    () => ignore(@model.Source::new(sha256="ABCD", profile="p", adapter="a")),
    @model.InvalidSha256(raw="ABCD"),
  )
  expect_model_error(
    () => ignore(@model.MatchKey::and_([])),
    @model.EmptyMatchInputs(op="and"),
  )
  expect_model_error(
    () => ignore(@model.MatchKey::or_([])),
    @model.EmptyMatchInputs(op="or"),
  )
  expect_model_error(
    () => ignore(@model.TokenSet::new(["ok", ""])),
    @model.EmptyToken(kind="token"),
  )
  expect_model_error(
    () => {
      ignore(
        @model.Guard::comparison(
          operand=@model.FieldRef::new(dataset_id="ds", local_id="f"),
          operator="",
          input=@model.TypedLiteral::null(),
        ),
      )
    },
    @model.EmptyToken(kind="guard_operator"),
  )
  expect_model_error(
    () => {
      ignore(
        @model.JsonValue::object([
          ("dup", @model.JsonValue::null()),
          ("dup", @model.JsonValue::boolean(false)),
        ]),
      )
    },
    @model.DuplicateKey(key="dup"),
  )
  expect_model_error(
    () => ignore(@model.Guard::all([])),
    @model.EmptyGuardInputs(op="all"),
  )
  expect_model_error(
    () => ignore(@model.Guard::any([])),
    @model.EmptyGuardInputs(op="any"),
  )
}

///|
test "compound guards preserve order, nesting, duplicates, and opaque nodes" {
  let op_a = @model.Guard::comparison(
    operand=@model.FieldRef::new(dataset_id="src", local_id="kind"),
    operator="eq",
    input=@model.TypedLiteral::string("A"),
  )
  let op_b = @model.Guard::comparison(
    operand=@model.FieldRef::new(dataset_id="dst", local_id="status"),
    operator="eq",
    input=@model.TypedLiteral::string("active"),
  )
  let any_ab = @model.Guard::any([op_a, op_b])
  let any_ba = @model.Guard::any([op_b, op_a])
  assert_not_eq(any_ab, any_ba)

  let nested_all = @model.Guard::all([op_a, @model.Guard::all([op_a, op_b])])
  let flat_all = @model.Guard::all([op_a, op_a, op_b])
  let dedup_all = @model.Guard::all([op_a, op_b])
  assert_not_eq(nested_all, flat_all)
  assert_not_eq(flat_all, dedup_all)
  assert_false(nested_all.contains_opaque())

  let opaque_branch = @model.Guard::opaque_(
    @model.ProfilePayload::new(
      profile="ext/v1",
      raw=@model.JsonValue::boolean(true),
    ),
  )
  let compound_opaque = @model.Guard::any([op_a, opaque_branch])
  assert_true(compound_opaque.contains_opaque())
}

///|
test "same_identity and same_observation separate provenance from structural equality" {
  let at_1 = ptr("/instructions/88/relations/31")
  let at_2 = ptr("/instructions/89/relations/32")
  let origins_1 = @sorted_map.SortedMap::singleton(
    @model.JsonPointer::parse("/primary"),
    ptr("/instructions/88/key"),
  )
  let origins_2 = @sorted_map.SortedMap::singleton(
    @model.JsonPointer::parse("/primary"),
    ptr("/instructions/89/key"),
  )
  let ds_a = @model.DatasetRef::new("a")
  let ds_b = @model.DatasetRef::new("b")
  let f_a1 = @model.FieldRef::new(dataset_id="a", local_id="k1")
  let f_a2 = @model.FieldRef::new(dataset_id="a", local_id="k2")
  let f_b = @model.FieldRef::new(dataset_id="b", local_id="id")
  let key_ab = @model.MatchKey::prefer(
    primary=@model.MatchKey::eq(from=f_a1, to=f_b),
    fallback=@model.MatchKey::eq(from=f_a2, to=f_b),
  )
  let key_ba = @model.MatchKey::prefer(
    primary=@model.MatchKey::eq(from=f_a2, to=f_b),
    fallback=@model.MatchKey::eq(from=f_a1, to=f_b),
  )

  let make_rel = (
    id : String,
    at : @model.EvidencePaths,
    origins : @sorted_map.SortedMap[@model.JsonPointer, @model.EvidencePaths],
    key : @model.MatchKey,
  ) => {
    @model.Relation::new(
      id=@model.RelationRef::new(id),
      persistent_id=@model.Fact::unavailable(
        @model.UnavailableReason::Omitted,
        at~,
      ),
      at~,
      from=@model.Fact::known(ds_a, at~),
      to=@model.Fact::known(ds_b, at~),
      from_cardinality=@model.Fact::known(@model.Cardinality::ZeroOrMore, at~),
      to_cardinality=@model.Fact::known(@model.Cardinality::ZeroOrOne, at~),
      key=@model.Fact::known(key, at~, origins~),
      guard_=@model.Fact::known(None, at~),
      from_role=@model.Fact::known(None, at~),
      to_role=@model.Fact::known(None, at~),
    )
  }

  let rel_1 = make_rel("rel_1", at_1, origins_1, key_ab)
  let rel_1_moved = make_rel("rel_1", at_2, origins_2, key_ab)
  let rel_1_flipped = make_rel("rel_1", at_1, origins_1, key_ba)
  let rel_2 = make_rel("rel_2", at_1, origins_1, key_ab)

  // Exact structural Eq differs when provenance changes
  assert_not_eq(rel_1, rel_1_moved)
  assert_true(rel_1.same_identity(rel_1_moved))
  assert_true(rel_1.same_observation(rel_1_moved))

  // Semantic/order change preserves identity but breaks observation equality
  assert_true(rel_1.same_identity(rel_1_flipped))
  assert_false(rel_1.same_observation(rel_1_flipped))

  // Different identity breaks both
  assert_false(rel_1.same_identity(rel_2))
  assert_false(rel_1.same_observation(rel_2))

  // Snapshot::same_observation ignores artifact digest, listing order, and provenance paths
  let sha_1 = "0000000000000000000000000000000000000000000000000000000000000000"
  let sha_2 = "2222222222222222222222222222222222222222222222222222222222222222"
  let source_1 = @model.Source::new(
    sha256=sha_1,
    profile="test/v1",
    adapter="t/1",
  )
  let source_2 = @model.Source::new(
    sha256=sha_2,
    profile="test/v2",
    adapter="t/2",
  )
  let snap_1 = @model.Snapshot::new(
    source=source_1,
    datasets=@model.Listing::complete([], at=at_1),
    relations=@model.Listing::complete([rel_1, rel_2], at=at_1),
    links=@model.Listing::unavailable(
      reason=@model.UnavailableReason::Omitted,
      at=at_1,
    ),
  )
  let snap_2 = @model.Snapshot::new(
    source=source_2,
    datasets=@model.Listing::complete([], at=at_2),
    relations=@model.Listing::complete([rel_2, rel_1_moved], at=at_2),
    links=@model.Listing::unavailable(
      reason=@model.UnavailableReason::Omitted,
      at=at_2,
    ),
  )
  assert_not_eq(snap_1, snap_2)
  assert_false(snap_1.same_artifact(snap_2))
  assert_true(snap_1.same_artifact(snap_1))
  assert_true(snap_1.same_observation(snap_2))

  // Coverage difference breaks observation equality even for same artifact
  let snap_partial = @model.Snapshot::new(
    source=source_1,
    datasets=@model.Listing::complete([], at=at_1),
    relations=@model.Listing::partial(
      [rel_1, rel_2],
      reason=@model.UnavailableReason::Redacted,
      at=at_1,
    ),
    links=@model.Listing::unavailable(
      reason=@model.UnavailableReason::Omitted,
      at=at_1,
    ),
  )
  assert_true(snap_1.same_artifact(snap_partial))
  assert_false(snap_1.same_observation(snap_partial))
}

///|
test "subject bindings distinguish field anchors and numeric constructors reject lossy numbers" {
  let sb_id = @model.SubjectBinding::new(
    entity="Device",
    field=@model.FieldRef::new(dataset_id="device", local_id="id"),
  )
  let sb_alias = @model.SubjectBinding::new(
    entity="Device",
    field=@model.FieldRef::new(dataset_id="device", local_id="alias"),
  )
  let sb_none = @model.SubjectBinding::new(entity="Device")
  assert_not_eq(sb_id, sb_alias)
  assert_not_eq(sb_id, sb_none)

  expect_model_error(
    () => ignore(@model.SubjectBinding::new(entity="")),
    @model.EmptyIdentifier(kind="subject_entity"),
  )
  expect_model_error(
    () => {
      ignore(
        @model.JsonValue::number(9007199254740992.0, repr="9007199254740992"),
      )
    },
    @model.LossyNumber(raw="9007199254740992"),
  )
  expect_model_error(
    () => {
      ignore(
        @model.TypedLiteral::number(9007199254740992.0, repr="9007199254740993"),
      )
    },
    @model.LossyNumber(raw="9007199254740993"),
  )
  expect_model_error(
    () => ignore(@model.TypedLiteral::number(0.0, repr="1e-400")),
    @model.LossyNumber(raw="1e-400"),
  )
  expect_model_error(
    () => ignore(@model.JsonValue::number(1.0 / 0.0, repr="1e400")),
    @model.LossyNumber(raw="1e400"),
  )
}

///|
test "number constructors compare the source decimal with the stored Double" {
  for
    (value, raw) in [
      (9007199254740992.0, "9007199254740993.0"),
      (-9007199254740992.0, "-9007199254740993e0"),
      (1.0, "1.0000000000000001"),
      (-1.0, "-1.0000000000000001"),
      (1.0, "2"),
      (1.0, "01"),
    ] {
    expect_model_error(
      () => ignore(@model.JsonValue::number(value, repr=raw)),
      @model.LossyNumber(raw~),
    )
    expect_model_error(
      () => ignore(@model.TypedLiteral::number(value, repr=raw)),
      @model.LossyNumber(raw~),
    )
  }

  assert_eq(
    @model.JsonValue::number(9007199254740991.0, repr="9.007199254740991E+15"),
    @model.JsonValue::number(9007199254740991.0),
  )
  assert_eq(
    @model.TypedLiteral::number(-0.5, repr="-50.000E-02"),
    @model.TypedLiteral::number(-0.5),
  )
  assert_eq(
    @model.TypedLiteral::number(1.0, repr="1e0"),
    @model.TypedLiteral::number(1.0),
  )
}
