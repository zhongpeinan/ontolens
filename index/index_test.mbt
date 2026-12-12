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
    subjects=@model.Fact::known(ReadOnlyArray::from_array([]), at~),
    grain=@model.Fact::known(ReadOnlyArray::from_array([]), at~),
    scope=@model.Fact::known(None, at~),
    parent=@model.Fact::known(None, at~),
    clock=@model.Fact::known(None, at~),
    fields~,
    dimensions=@model.Listing::complete(
      [
        @model.Dimension::new(
          id=@model.DimensionRef::new(dataset_id=id, local_id="value"),
          persistent_id=@model.Fact::known(None, at~),
          at~,
          symbol=@model.Fact::known("value", at~),
          source_field=@model.Fact::known(None, at~),
          output_type=@model.Fact::known(
            @model.TypeDescriptor::nominal("string"),
            at~,
          ),
          groupable=@model.Fact::known(true, at~),
          filterable=@model.Fact::known(true, at~),
          projectable=@model.Fact::known(true, at~),
          operators=@model.Fact::known(@model.TokenSet::empty(), at~),
          utc_bucket=@model.Fact::known(None, at~),
        ),
      ],
      at~,
    ),
    measures=@model.Listing::complete(
      [
        @model.Measure::new(
          id=@model.MeasureRef::new(dataset_id=id, local_id="value"),
          persistent_id=@model.Fact::known(None, at~),
          at~,
          symbol=@model.Fact::known("value", at~),
          anchor=@model.Fact::known(None, at~),
          aggregation=@model.Fact::known("count", at~),
          sampling=@model.Fact::known(None, at~),
          statistics=@model.Fact::known(None, at~),
        ),
      ],
      at~,
    ),
  )
}

///|
fn make_relation(
  id : String,
  from : @model.DatasetRef,
  to : @model.DatasetRef?,
) -> @model.Relation raise {
  let at = ev("/relations/" + id)
  let target = match to {
    Some(dataset) => @model.Fact::known(dataset, at~)
    None =>
      @model.Fact::unavailable(Redacted, at=ev("/relations/" + id + "/to"))
  }
  @model.Relation::new(
    id=@model.RelationRef::new(id),
    persistent_id=@model.Fact::known(None, at~),
    at~,
    from=@model.Fact::known(from, at~),
    to=target,
    from_cardinality=@model.Fact::known(One, at~),
    to_cardinality=@model.Fact::known(One, at~),
    key=@model.Fact::known(
      @model.MatchKey::opaque_(
        @model.ProfilePayload::new(
          profile="test/key",
          raw=@model.JsonValue::null(),
        ),
      ),
      at~,
    ),
    guard_=@model.Fact::known(None, at~),
    from_role=@model.Fact::known(None, at~),
    to_role=@model.Fact::known(None, at~),
  )
}

///|
fn validated(
  datasets : @model.Listing[@model.Dataset],
  relations : @model.Listing[@model.Relation],
) -> @validation.ValidatedSnapshot raise {
  let source = @model.Source::new(
    sha256=zero_sha,
    profile="test/v1",
    adapter="test/1.0",
  )
  let snapshot = @model.Snapshot::new(
    source~,
    datasets~,
    relations~,
    links=@model.Listing::complete([], at=ev("/links")),
  )
  guard @validation.validate(snapshot) is Valid(result) else {
    fail("fixture invalid")
  }
  result
}

///|
fn[T, K : Compare + Eq + Debug] assert_inventory(
  observed : @index.Query[T],
  input : @model.Listing[T],
  get_id : (T) -> K,
  get_at : (T) -> @model.EvidencePaths,
  lookup : (K) -> @index.Lookup[T],
) -> Unit raise {
  let ids = input.items().iter().map(get_id).collect()
  ids.sort()
  assert_eq(observed.items.iter().map(get_id).collect(), ids)
  assert_eq(observed.evidence.coverage, input.coverage())
  assert_eq(observed.evidence.at, input.at())
  assert_eq(observed.evidence.reason, input.reason())
  for record in input.items() {
    guard lookup(get_id(record)) is Found(actual, at~) else {
      fail("observed ID missing")
    }
    assert_eq(get_id(actual), get_id(record))
    assert_eq(at, get_at(record))
  }
}

///|
fn assert_adjacency(
  observed : @index.Query[@model.Relation],
  input : @model.Listing[@model.Relation],
  dataset : @model.DatasetRef,
  get_endpoint : (@model.Relation) -> @model.Fact[@model.DatasetRef],
) -> Unit raise {
  let ids : Array[@model.RelationRef] = []
  let mut has_unknown = false
  for relation in input.items() {
    match get_endpoint(relation).value() {
      Some(endpoint) => if endpoint == dataset { ids.push(relation.id) }
      None => has_unknown = true
    }
  }
  ids.sort()
  assert_eq(observed.items.iter().map(relation => relation.id).collect(), ids)
  assert_eq(
    observed.evidence.coverage,
    if has_unknown {
      Partial
    } else {
      input.coverage()
    },
  )
}

///|
fn assert_matches_scan(
  indexed : @index.SemanticIndex,
  snapshot : @model.Snapshot,
) -> Unit raise {
  assert_inventory(
    indexed.datasets(),
    snapshot.datasets,
    row => row.id,
    row => row.at,
    record_id => indexed.dataset(record_id),
  )
  assert_inventory(
    indexed.relations(),
    snapshot.relations,
    row => row.id,
    row => row.at,
    record_id => indexed.relation(record_id),
  )
  assert_inventory(
    indexed.links(),
    snapshot.links,
    row => row.id,
    row => row.at,
    record_id => indexed.link(record_id),
  )
  for dataset in snapshot.datasets.items() {
    let id = dataset.id
    assert_inventory(
      indexed.fields(id),
      dataset.fields,
      row => row.id,
      row => row.at,
      record_id => indexed.field(record_id),
    )
    assert_inventory(
      indexed.dimensions(id),
      dataset.dimensions,
      row => row.id,
      row => row.at,
      record_id => indexed.dimension(record_id),
    )
    assert_inventory(
      indexed.measures(id),
      dataset.measures,
      row => row.id,
      row => row.at,
      record_id => indexed.measure(record_id),
    )
    assert_adjacency(indexed.incoming(id), snapshot.relations, id, row => row.to)
    assert_adjacency(indexed.outgoing(id), snapshot.relations, id, row => {
      row.from
    })
  }
}

///|
test "scoped identity and directional edges agree with a scan across rebuilds" {
  let datasets = ev("/datasets")
  let relations = ev("/relations")
  let a_id = make_field("a", "id")
  let a_kind = make_field("a", "kind")
  let private_use = make_field("a", "")
  let supplementary = make_field("a", "😀")
  let b_id = make_field("b", "id")
  let a = make_dataset(
    "a",
    @model.Listing::complete(
      [supplementary, a_kind, a_id, private_use],
      at=datasets,
    ),
  )
  let a_reordered = make_dataset(
    "a",
    @model.Listing::complete(
      [a_id, a_kind, private_use, supplementary],
      at=datasets,
    ),
  )
  let b = make_dataset("b", @model.Listing::complete([b_id], at=datasets))
  let self_loop = make_relation("loop", a.id, Some(a.id))
  let parallel_1 = make_relation("parallel_1", a.id, Some(b.id))
  let parallel_2 = make_relation("parallel_2", a.id, Some(b.id))
  let unknown = make_relation("unknown", b.id, None)
  let initial = validated(
    @model.Listing::complete([b, a], at=datasets),
    @model.Listing::complete(
      [parallel_2, unknown, parallel_1, self_loop],
      at=relations,
    ),
  )
  let reordered = validated(
    @model.Listing::complete([a_reordered, b], at=datasets),
    @model.Listing::complete(
      [self_loop, parallel_1, parallel_2, unknown],
      at=relations,
    ),
  )
  let first = @index.SemanticIndex::new(initial)
  let second = @index.SemanticIndex::new(reordered)
  assert_matches_scan(first, initial.as_snapshot())
  assert_matches_scan(second, reordered.as_snapshot())
  assert_eq(first.fields(a.id), second.fields(a.id))
  assert_eq(first.fields(a.id).items[2].id, private_use.id)
  assert_eq(first.fields(a.id).items[3].id, supplementary.id)
  assert_eq(first.incoming(a.id), second.incoming(a.id))
  assert_eq(first.outgoing(a.id), second.outgoing(a.id))
  assert_true(first.field(a_id.id) is Found(record, ..) && record.id == a_id.id)
  assert_true(first.field(b_id.id) is Found(record, ..) && record.id == b_id.id)
  assert_eq(first.incoming(a.id).items[0].id, self_loop.id)
  assert_eq(first.outgoing(a.id).items[0].id, self_loop.id)
  assert_eq(first.incoming(b.id).items.length(), 2)
  assert_eq(first.incoming(a.id).evidence.coverage, Partial)
  assert_eq(first.incoming(a.id).evidence.reason, Some(Redacted))
  assert_eq(
    first.incoming(a.id).evidence.at,
    @model.EvidencePaths::parse(["/relations", "/relations/unknown/to"]),
  )
  assert_eq(first.outgoing(b.id).evidence.coverage, Complete)
  assert_eq(first.outgoing(b.id).items[0].id, unknown.id)
  assert_true(first.relation(unknown.id) is Found(_, ..))
}

///|
test "empty inventories preserve complete, partial and unavailable coverage" {
  let dataset_at = ev("/datasets")
  let relation_at = ev("/relations")
  let member_at = ev("/datasets/a/fields")
  let nonmember = @model.FieldRef::new(dataset_id="other", local_id="id")
  let missing = @model.FieldRef::new(dataset_id="a", local_id="id")
  let missing_relation = @model.RelationRef::new("missing")
  let a = make_dataset(
    "a",
    @model.Listing::partial([], reason=Redacted, at=member_at),
  )
  let partial = validated(
    @model.Listing::partial([a], reason=Redacted, at=dataset_at),
    @model.Listing::partial([], reason=Omitted, at=relation_at),
  )
  let index = @index.SemanticIndex::new(partial)
  assert_matches_scan(index, partial.as_snapshot())
  assert_true(
    index.field(missing) is Unobserved(evidence) && evidence.at == member_at,
  )
  assert_true(
    index.field(nonmember) is Unobserved(evidence) && evidence.at == dataset_at,
  )
  assert_true(
    index.relation(missing_relation) is Unobserved(evidence) &&
    evidence.at == relation_at,
  )
  assert_eq(index.incoming(a.id).items.length(), 0)
  assert_eq(index.incoming(a.id).evidence.reason, Some(Omitted))
  let complete = validated(
    @model.Listing::complete([], at=dataset_at),
    @model.Listing::complete([], at=relation_at),
  )
  let index = @index.SemanticIndex::new(complete)
  assert_matches_scan(index, complete.as_snapshot())
  assert_true(
    index.dataset(a.id) is Absent(evidence) && evidence.at == dataset_at,
  )
  assert_true(
    index.field(missing) is Absent(evidence) && evidence.at == dataset_at,
  )
  assert_true(
    index.relation(missing_relation) is Absent(evidence) &&
    evidence.at == relation_at,
  )
  assert_eq(index.fields(a.id).evidence.coverage, Complete)
  assert_eq(index.outgoing(a.id).evidence.coverage, Complete)
  let unavailable = validated(
    @model.Listing::unavailable(reason=Omitted, at=dataset_at),
    @model.Listing::unavailable(reason=Unsupported, at=relation_at),
  )
  let index = @index.SemanticIndex::new(unavailable)
  assert_matches_scan(index, unavailable.as_snapshot())
  assert_eq(index.outgoing(a.id).evidence.coverage, Unavailable)
  assert_true(
    index.dataset(a.id) is Unobserved(evidence) &&
    evidence.coverage is Unavailable,
  )
}

///|
test "adapted minimal snapshot agrees with an independent scan" {
  let section =
    #| {"version":1,"entries":{"ontology.knowledge":{"knowledge_contract":"ontology-knowledge-javascript-v1","data":{"instructions":[["dataset",{"id":"sample","kind":"Entity","fields":[]}],["capabilities",{"dimensions":[],"measures":[],"relations":[],"links":[]}]]}}}}
  guard @telora.adapt_telora_str(section, sha256=zero_sha) is Adapted(snapshot) else {
    fail("minimal Telora fixture failed adaptation or validation")
  }
  assert_matches_scan(
    @index.SemanticIndex::new(snapshot),
    snapshot.as_snapshot(),
  )
}
