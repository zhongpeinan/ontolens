///|
/// Published field record owned by a dataset.
#derive(Eq, Debug)
pub struct Field {
  id : FieldRef
  persistent_id : Fact[PersistentId?]
  at : EvidencePaths
  physical_column : Fact[String?]
  logical_type : Fact[TypeDescriptor]
  storage_type : Fact[TypeDescriptor?]
  nullable : Fact[Bool]
  unit : Fact[String?]
  declared_roles : Fact[TokenSet]
  key : Fact[Bool]?
  time : Fact[ProfilePayload?]?
}

///|
/// Constructs an immutable `Field` record.
pub fn Field::new(
  id~ : FieldRef,
  persistent_id~ : Fact[PersistentId?],
  at~ : EvidencePaths,
  physical_column~ : Fact[String?],
  logical_type~ : Fact[TypeDescriptor],
  storage_type~ : Fact[TypeDescriptor?],
  nullable~ : Fact[Bool],
  unit~ : Fact[String?],
  declared_roles~ : Fact[TokenSet],
  key? : Fact[Bool],
  time? : Fact[ProfilePayload?],
) -> Field {
  {
    id,
    persistent_id,
    at,
    physical_column,
    logical_type,
    storage_type,
    nullable,
    unit,
    declared_roles,
    key,
    time,
  }
}

///|
/// Returns the unified `ScopedRef` for this field.
pub fn Field::scoped_ref(self : Field) -> ScopedRef {
  Field(self.id)
}

///|
/// Published dimension record owned by a dataset.
#derive(Eq, Debug)
pub struct Dimension {
  id : DimensionRef
  persistent_id : Fact[PersistentId?]
  at : EvidencePaths
  symbol : Fact[String]
  source_field : Fact[FieldRef?]
  output_type : Fact[TypeDescriptor]
  groupable : Fact[Bool]
  filterable : Fact[Bool]
  projectable : Fact[Bool]
  operators : Fact[TokenSet]
  utc_bucket : Fact[String?]
  computed : Fact[Bool]?
}

///|
/// Constructs an immutable `Dimension` record.
pub fn Dimension::new(
  id~ : DimensionRef,
  persistent_id~ : Fact[PersistentId?],
  at~ : EvidencePaths,
  symbol~ : Fact[String],
  source_field~ : Fact[FieldRef?],
  output_type~ : Fact[TypeDescriptor],
  groupable~ : Fact[Bool],
  filterable~ : Fact[Bool],
  projectable~ : Fact[Bool],
  operators~ : Fact[TokenSet],
  utc_bucket~ : Fact[String?],
  computed? : Fact[Bool],
) -> Dimension {
  {
    id,
    persistent_id,
    at,
    symbol,
    source_field,
    output_type,
    groupable,
    filterable,
    projectable,
    operators,
    utc_bucket,
    computed,
  }
}

///|
/// Returns the unified `ScopedRef` for this dimension.
pub fn Dimension::scoped_ref(self : Dimension) -> ScopedRef {
  Dimension(self.id)
}

///|
/// Published measure record owned by a dataset.
#derive(Eq, Debug)
pub struct Measure {
  id : MeasureRef
  persistent_id : Fact[PersistentId?]
  at : EvidencePaths
  symbol : Fact[String]
  anchor : Fact[FieldRef?]
  aggregation : Fact[String]
  sampling : Fact[ProfilePayload?]
  statistics : Fact[ProfilePayload?]
}

///|
/// Constructs an immutable `Measure` record.
pub fn Measure::new(
  id~ : MeasureRef,
  persistent_id~ : Fact[PersistentId?],
  at~ : EvidencePaths,
  symbol~ : Fact[String],
  anchor~ : Fact[FieldRef?],
  aggregation~ : Fact[String],
  sampling~ : Fact[ProfilePayload?],
  statistics~ : Fact[ProfilePayload?],
) -> Measure {
  { id, persistent_id, at, symbol, anchor, aggregation, sampling, statistics, }
}

///|
/// Returns the unified `ScopedRef` for this measure.
pub fn Measure::scoped_ref(self : Measure) -> ScopedRef {
  Measure(self.id)
}

///|
/// Anchored subject binding on a dataset, pairing a non-empty entity token with
/// an optional dataset-owned field reference.
#derive(Eq, Hash, Debug)
pub struct SubjectBinding {
  entity : String
  field : FieldRef?
}

///|
pub impl Compare for SubjectBinding with fn compare(self, other) {
  let ord = compare_utf8(self.entity, other.entity)
  if ord != 0 {
    return ord
  }
  match (self.field, other.field) {
    (None, None) => 0
    (None, Some(_)) => -1
    (Some(_), None) => 1
    (Some(a), Some(b)) => Compare::compare(a, b)
  }
}

///|
/// Constructs a `SubjectBinding`, rejecting an empty `entity` token.
pub fn SubjectBinding::new(
  entity~ : String,
  field? : FieldRef,
) -> SubjectBinding raise ModelError {
  ignore(require_non_empty(entity, kind="subject_entity"))
  { entity, field, }
}

///|
/// Published dataset record with ordered grain and child listings.
#derive(Eq, Debug)
pub struct Dataset {
  id : DatasetRef
  persistent_id : Fact[PersistentId?]
  at : EvidencePaths
  symbol : Fact[String]
  kind : Fact[String]
  source : Fact[String?]
  subjects : Fact[ReadOnlyArray[SubjectBinding]]
  grain : Fact[ReadOnlyArray[FieldRef]]
  scope : Fact[ProfilePayload?]
  parent : Fact[DatasetRef?]
  clock : Fact[ProfilePayload?]
  fields : Listing[Field]
  dimensions : Listing[Dimension]
  measures : Listing[Measure]
  group_identity : Fact[ProfilePayload?]?
  samples : Fact[ProfilePayload]?
}

///|
/// Constructs an immutable `Dataset` record, preserving ordered grain references.
pub fn Dataset::new(
  id~ : DatasetRef,
  persistent_id~ : Fact[PersistentId?],
  at~ : EvidencePaths,
  symbol~ : Fact[String],
  kind~ : Fact[String],
  source~ : Fact[String?],
  subjects~ : Fact[ReadOnlyArray[SubjectBinding]],
  grain~ : Fact[ReadOnlyArray[FieldRef]],
  scope~ : Fact[ProfilePayload?],
  parent~ : Fact[DatasetRef?],
  clock~ : Fact[ProfilePayload?],
  fields~ : Listing[Field],
  dimensions~ : Listing[Dimension],
  measures~ : Listing[Measure],
  group_identity? : Fact[ProfilePayload?],
  samples? : Fact[ProfilePayload],
) -> Dataset {
  {
    id,
    persistent_id,
    at,
    symbol,
    kind,
    source,
    subjects,
    grain,
    scope,
    parent,
    clock,
    fields,
    dimensions,
    measures,
    group_identity,
    samples,
  }
}

///|
/// Returns the unified `ScopedRef` for this dataset.
pub fn Dataset::scoped_ref(self : Dataset) -> ScopedRef {
  Dataset(self.id)
}

///|
/// Published directed relationship record with endpoint cardinalities, key, guard, and roles.
#derive(Eq, Debug)
pub struct Relation {
  id : RelationRef
  persistent_id : Fact[PersistentId?]
  at : EvidencePaths
  from : Fact[DatasetRef]
  to : Fact[DatasetRef]
  from_cardinality : Fact[Cardinality]
  to_cardinality : Fact[Cardinality]
  key : Fact[MatchKey]
  guard_ : Fact[Guard?]
  from_role : Fact[String?]
  to_role : Fact[String?]
}

///|
/// Constructs an immutable `Relation` record.
pub fn Relation::new(
  id~ : RelationRef,
  persistent_id~ : Fact[PersistentId?],
  at~ : EvidencePaths,
  from~ : Fact[DatasetRef],
  to~ : Fact[DatasetRef],
  from_cardinality~ : Fact[Cardinality],
  to_cardinality~ : Fact[Cardinality],
  key~ : Fact[MatchKey],
  guard_~ : Fact[Guard?],
  from_role~ : Fact[String?],
  to_role~ : Fact[String?],
) -> Relation {
  {
    id,
    persistent_id,
    at,
    from,
    to,
    from_cardinality,
    to_cardinality,
    key,
    guard_,
    from_role,
    to_role,
  }
}

///|
/// Returns the unified `ScopedRef` for this relation.
pub fn Relation::scoped_ref(self : Relation) -> ScopedRef {
  Relation(self.id)
}

///|
/// Published link record connecting a hub and participant via A/Z relation references.
#derive(Eq, Debug)
pub struct Link {
  id : LinkRef
  persistent_id : Fact[PersistentId?]
  at : EvidencePaths
  hub : Fact[DatasetRef]
  participant : Fact[DatasetRef]
  a_relation : Fact[RelationRef?]
  z_relation : Fact[RelationRef?]
  direction : Fact[LinkDirection]
  guard_ : Fact[Guard?]
}

///|
/// Constructs an immutable `Link` record.
pub fn Link::new(
  id~ : LinkRef,
  persistent_id~ : Fact[PersistentId?],
  at~ : EvidencePaths,
  hub~ : Fact[DatasetRef],
  participant~ : Fact[DatasetRef],
  a_relation~ : Fact[RelationRef?],
  z_relation~ : Fact[RelationRef?],
  direction~ : Fact[LinkDirection],
  guard_~ : Fact[Guard?],
) -> Link {
  {
    id,
    persistent_id,
    at,
    hub,
    participant,
    a_relation,
    z_relation,
    direction,
    guard_,
  }
}

///|
/// Returns the unified `ScopedRef` for this link.
pub fn Link::scoped_ref(self : Link) -> ScopedRef {
  Link(self.id)
}
