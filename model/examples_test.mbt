///|
let zero_sha256 : String = "0000000000000000000000000000000000000000000000000000000000000000"

///|
/// Example 1: Limited-export minimal snapshot mirroring RFC 002 Section 4.1.
test "example: limited-export snapshot with explicit coverage boundaries" {
  let source = @model.Source::new(
    sha256=zero_sha256,
    profile="fixture/summary-v1",
    adapter="fixture/1.0",
  )
  let snapshot = @model.Snapshot::new(
    source~,
    datasets=@model.Listing::partial(
      [],
      reason=@model.UnavailableReason::Redacted,
      at=@model.EvidencePaths::parse(["/datasets"]),
    ),
    relations=@model.Listing::complete(
      [],
      at=@model.EvidencePaths::parse(["/relations"]),
    ),
    links=@model.Listing::unavailable(
      reason=@model.UnavailableReason::Omitted,
      at=@model.EvidencePaths::parse([""]),
    ),
  )

  assert_eq(snapshot.format, @model.snapshot_format)
  assert_eq(snapshot.version, @model.Version::v1_0())
  assert_eq(snapshot.datasets.coverage(), @model.Coverage::Partial)
  assert_eq(
    snapshot.datasets.reason(),
    Some(@model.UnavailableReason::Redacted),
  )
  assert_true(snapshot.relations.is_complete())
  assert_eq(snapshot.links.coverage(), @model.Coverage::Unavailable)
}

///|
/// Example 2: Guarded fallback relation using Prefer(And(Eq, Eq), And(Eq, Eq)).
test "example: guarded fallback relation with origins map" {
  let at = @model.EvidencePaths::parse(["/relations/0"])
  let src_key = @model.FieldRef::new(dataset_id="event", local_id="target_key")
  let src_tenant = @model.FieldRef::new(
    dataset_id="event",
    local_id="tenant_id",
  )
  let src_cat = @model.FieldRef::new(dataset_id="event", local_id="category")
  let dst_id = @model.FieldRef::new(dataset_id="asset", local_id="id")
  let dst_serial = @model.FieldRef::new(dataset_id="asset", local_id="serial")
  let dst_tenant = @model.FieldRef::new(
    dataset_id="asset",
    local_id="tenant_id",
  )

  let primary_branch = @model.MatchKey::and_([
    @model.MatchKey::eq(from=src_key, to=dst_id),
    @model.MatchKey::eq(from=src_tenant, to=dst_tenant),
  ])
  let fallback_branch = @model.MatchKey::and_([
    @model.MatchKey::eq(from=src_key, to=dst_serial),
    @model.MatchKey::eq(from=src_tenant, to=dst_tenant),
  ])
  let match_key = @model.MatchKey::prefer(
    primary=primary_branch,
    fallback=fallback_branch,
  )
  let origins = @sorted_map.SortedMap::from_iter(
    [
      (
        @model.JsonPointer::parse("/primary"),
        @model.EvidencePaths::parse(["/raw/matches/0"]),
      ),
      (
        @model.JsonPointer::parse("/fallback"),
        @model.EvidencePaths::parse(["/raw/matches/1"]),
      ),
    ].iter(),
  )
  let guard_expr = @model.Guard::comparison(
    operand=src_cat,
    operator="eq",
    input=@model.TypedLiteral::string("Primary"),
  )

  let relation = @model.Relation::new(
    id=@model.RelationRef::new("event_primary_asset"),
    persistent_id=@model.Fact::unavailable(
      @model.UnavailableReason::Omitted,
      at~,
    ),
    at~,
    from=@model.Fact::known(@model.DatasetRef::new("event"), at~),
    to=@model.Fact::known(@model.DatasetRef::new("asset"), at~),
    from_cardinality=@model.Fact::known(@model.Cardinality::ZeroOrMore, at~),
    to_cardinality=@model.Fact::known(@model.Cardinality::ZeroOrOne, at~),
    key=@model.Fact::known(match_key, at~, origins~),
    guard_=@model.Fact::known(Some(guard_expr), at~),
    from_role=@model.Fact::known(Some("event"), at~),
    to_role=@model.Fact::known(Some("primary_asset"), at~),
  )

  assert_true(relation.key.is_known())
  assert_eq(relation.key.value().map(@model.MatchKey::branch_count), Some(2))
  assert_eq(
    relation.key.origins().get(@model.JsonPointer::parse("/fallback")),
    Some(@model.EvidencePaths::parse(["/raw/matches/1"])),
  )
}

///|
/// Example 3: Full 6-record-family snapshot (Dataset, Field, Dimension, Measure, Relation, Link).
test "example: complete six-family snapshot with hub-participant link" {
  let ds_at = @model.EvidencePaths::parse(["/datasets/0"])
  let node_ds_id = @model.DatasetRef::new("node")
  let edge_ds_id = @model.DatasetRef::new("edge")

  let node_pk = @model.FieldRef::new(dataset_id="node", local_id="id")
  let node_vendor = @model.FieldRef::new(dataset_id="node", local_id="vendor")
  let edge_pk = @model.FieldRef::new(dataset_id="edge", local_id="id")
  let edge_a = @model.FieldRef::new(dataset_id="edge", local_id="a_node_id")
  let edge_z = @model.FieldRef::new(dataset_id="edge", local_id="z_node_id")

  let str_type = @model.TypeDescriptor::nominal("string")
  let no_pid : @model.Fact[@model.PersistentId?] = @model.Fact::unavailable(
    @model.UnavailableReason::Omitted,
    at=ds_at,
  )

  let node_field_pk = @model.Field::new(
    id=node_pk,
    persistent_id=no_pid,
    at=ds_at,
    physical_column=@model.Fact::known(Some("node_id"), at=ds_at),
    logical_type=@model.Fact::known(str_type, at=ds_at),
    storage_type=@model.Fact::known(Some(str_type), at=ds_at),
    nullable=@model.Fact::known(false, at=ds_at),
    unit=@model.Fact::known(None, at=ds_at),
    declared_roles=@model.Fact::known(
      @model.TokenSet::new(["primary_key"]),
      at=ds_at,
    ),
  )
  let node_dim_vendor = @model.Dimension::new(
    id=@model.DimensionRef::new(dataset_id="node", local_id="vendor_dim"),
    persistent_id=no_pid,
    at=ds_at,
    symbol=@model.Fact::known("vendor_name", at=ds_at),
    source_field=@model.Fact::known(Some(node_vendor), at=ds_at),
    output_type=@model.Fact::known(str_type, at=ds_at),
    groupable=@model.Fact::known(true, at=ds_at),
    filterable=@model.Fact::known(true, at=ds_at),
    projectable=@model.Fact::known(true, at=ds_at),
    operators=@model.Fact::known(@model.TokenSet::new(["eq", "in"]), at=ds_at),
    utc_bucket=@model.Fact::known(None, at=ds_at),
  )
  let node_measure_count = @model.Measure::new(
    id=@model.MeasureRef::new(dataset_id="node", local_id="node_count"),
    persistent_id=no_pid,
    at=ds_at,
    symbol=@model.Fact::known("node_count", at=ds_at),
    anchor=@model.Fact::known(Some(node_pk), at=ds_at),
    aggregation=@model.Fact::known("count_distinct", at=ds_at),
    sampling=@model.Fact::known(None, at=ds_at),
    statistics=@model.Fact::known(None, at=ds_at),
  )

  let node_ds = @model.Dataset::new(
    id=node_ds_id,
    persistent_id=no_pid,
    at=ds_at,
    symbol=@model.Fact::known("Node", at=ds_at),
    kind=@model.Fact::known("entity", at=ds_at),
    source=@model.Fact::known(Some("inventory.nodes"), at=ds_at),
    subjects=@model.Fact::known(
      ReadOnlyArray::from_array([
        @model.SubjectBinding::new(entity="topology", field=node_pk),
      ]),
      at=ds_at,
    ),
    grain=@model.Fact::known(ReadOnlyArray::from_array([node_pk]), at=ds_at),
    scope=@model.Fact::known(None, at=ds_at),
    parent=@model.Fact::known(None, at=ds_at),
    clock=@model.Fact::known(None, at=ds_at),
    fields=@model.Listing::complete([node_field_pk], at=ds_at),
    dimensions=@model.Listing::complete([node_dim_vendor], at=ds_at),
    measures=@model.Listing::complete([node_measure_count], at=ds_at),
  )

  let edge_at = @model.EvidencePaths::parse(["/datasets/1"])
  let edge_ds = @model.Dataset::new(
    id=edge_ds_id,
    persistent_id=@model.Fact::unavailable(
      @model.UnavailableReason::Omitted,
      at=edge_at,
    ),
    at=edge_at,
    symbol=@model.Fact::known("Edge", at=edge_at),
    kind=@model.Fact::known("link_hub", at=edge_at),
    source=@model.Fact::known(Some("inventory.edges"), at=edge_at),
    subjects=@model.Fact::known(
      ReadOnlyArray::from_array([
        @model.SubjectBinding::new(entity="topology", field=edge_pk),
      ]),
      at=edge_at,
    ),
    grain=@model.Fact::known(ReadOnlyArray::from_array([edge_pk]), at=edge_at),
    scope=@model.Fact::known(None, at=edge_at),
    parent=@model.Fact::known(None, at=edge_at),
    clock=@model.Fact::known(None, at=edge_at),
    fields=@model.Listing::partial(
      [],
      reason=@model.UnavailableReason::Omitted,
      at=edge_at,
    ),
    dimensions=@model.Listing::complete([], at=edge_at),
    measures=@model.Listing::complete([], at=edge_at),
  )

  let rel_a_id = @model.RelationRef::new("edge_a_node")
  let rel_z_id = @model.RelationRef::new("edge_z_node")
  let rel_a = @model.Relation::new(
    id=rel_a_id,
    persistent_id=no_pid,
    at=@model.EvidencePaths::parse(["/relations/0"]),
    from=@model.Fact::known(edge_ds_id, at=ds_at),
    to=@model.Fact::known(node_ds_id, at=ds_at),
    from_cardinality=@model.Fact::known(
      @model.Cardinality::ZeroOrMore,
      at=ds_at,
    ),
    to_cardinality=@model.Fact::known(@model.Cardinality::One, at=ds_at),
    key=@model.Fact::known(
      @model.MatchKey::eq(from=edge_a, to=node_pk),
      at=ds_at,
    ),
    guard_=@model.Fact::known(None, at=ds_at),
    from_role=@model.Fact::known(Some("edge"), at=ds_at),
    to_role=@model.Fact::known(Some("a_end"), at=ds_at),
  )
  let rel_z = @model.Relation::new(
    id=rel_z_id,
    persistent_id=no_pid,
    at=@model.EvidencePaths::parse(["/relations/1"]),
    from=@model.Fact::known(edge_ds_id, at=ds_at),
    to=@model.Fact::known(node_ds_id, at=ds_at),
    from_cardinality=@model.Fact::known(
      @model.Cardinality::ZeroOrMore,
      at=ds_at,
    ),
    to_cardinality=@model.Fact::known(@model.Cardinality::One, at=ds_at),
    key=@model.Fact::known(
      @model.MatchKey::eq(from=edge_z, to=node_pk),
      at=ds_at,
    ),
    guard_=@model.Fact::known(None, at=ds_at),
    from_role=@model.Fact::known(Some("edge"), at=ds_at),
    to_role=@model.Fact::known(Some("z_end"), at=ds_at),
  )
  let rel_merged = @model.Relation::new(
    id=@model.RelationRef::new("edge_attached_node"),
    persistent_id=no_pid,
    at=@model.EvidencePaths::parse(["/relations/2"]),
    from=@model.Fact::known(edge_ds_id, at=ds_at),
    to=@model.Fact::known(node_ds_id, at=ds_at),
    from_cardinality=@model.Fact::known(
      @model.Cardinality::ZeroOrMore,
      at=ds_at,
    ),
    to_cardinality=@model.Fact::known(@model.Cardinality::ZeroOrMore, at=ds_at),
    key=@model.Fact::known(
      @model.MatchKey::or_([
        @model.MatchKey::eq(from=edge_a, to=node_pk),
        @model.MatchKey::eq(from=edge_z, to=node_pk),
      ]),
      at=ds_at,
    ),
    guard_=@model.Fact::known(None, at=ds_at),
    from_role=@model.Fact::known(Some("edge"), at=ds_at),
    to_role=@model.Fact::known(Some("attached_node"), at=ds_at),
  )

  let link = @model.Link::new(
    id=@model.LinkRef::new("edge_node_link"),
    persistent_id=no_pid,
    at=@model.EvidencePaths::parse(["/links/0"]),
    hub=@model.Fact::known(edge_ds_id, at=ds_at),
    participant=@model.Fact::known(node_ds_id, at=ds_at),
    a_relation=@model.Fact::known(Some(rel_a_id), at=ds_at),
    z_relation=@model.Fact::known(Some(rel_z_id), at=ds_at),
    direction=@model.Fact::known(@model.LinkDirection::Undirected, at=ds_at),
    guard_=@model.Fact::known(None, at=ds_at),
  )

  let snapshot = @model.Snapshot::new(
    requires=@model.TokenSet::new(["model-ir/core"]),
    source=@model.Source::new(
      sha256=zero_sha256,
      profile="fixture/full-v1",
      revision="rev-1",
      adapter="fixture/1.0",
    ),
    datasets=@model.Listing::complete(
      [node_ds, edge_ds],
      at=@model.EvidencePaths::parse(["/datasets"]),
    ),
    relations=@model.Listing::complete(
      [rel_a, rel_z, rel_merged],
      at=@model.EvidencePaths::parse(["/relations"]),
    ),
    links=@model.Listing::complete(
      [link],
      at=@model.EvidencePaths::parse(["/links"]),
    ),
  )

  assert_eq(snapshot.datasets.length(), 2)
  assert_eq(snapshot.relations.length(), 3)
  assert_eq(snapshot.links.length(), 1)
  assert_eq(node_ds.scoped_ref(), @model.ScopedRef::Dataset(node_ds_id))
  assert_eq(link.scoped_ref(), @model.ScopedRef::Link(link.id))
  assert_eq(
    snapshot.links.items()[0].direction.value(),
    Some(@model.LinkDirection::Undirected),
  )
}
