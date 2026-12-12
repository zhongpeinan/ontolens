///|
/// Compares two `Fact` values by observed value or unavailability reason,
/// ignoring evidence pointers (`at`) and `origins`.
pub fn[T] Fact::same_observation_by(
  self : Fact[T],
  other : Fact[T],
  eq : (T, T) -> Bool,
) -> Bool {
  match (self, other) {
    (Known(value=a, ..), Known(value=b, ..)) => eq(a, b)
    (Unavailable(reason=a, ..), Unavailable(reason=b, ..)) => a == b
    _ => false
  }
}

///|
/// Compares two `Fact` values structurally while ignoring `at` and `origins`.
pub fn[T : Eq] Fact::same_observation(self : Fact[T], other : Fact[T]) -> Bool {
  self.same_observation_by(other, (a, b) => a == b)
}

///|
fn[T : Eq] same_optional_fact(a : Fact[T]?, b : Fact[T]?) -> Bool {
  match (a, b) {
    (Some(a), Some(b)) => a.same_observation(b)
    (None, None) => true
    _ => false
  }
}

///|
fn[T] arrays_equal_by(
  a : ReadOnlyArray[T],
  b : ReadOnlyArray[T],
  eq : (T, T) -> Bool,
) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for i = 0; i < a.length(); i = i + 1 {
    if !eq(a[i], b[i]) {
      return false
    }
  }
  true
}

///|
/// Compares two `Listing` values by coverage, reason, and item order while
/// ignoring evidence pointers (`at`).
pub fn[T] Listing::same_observation_by(
  self : Listing[T],
  other : Listing[T],
  eq : (T, T) -> Bool,
) -> Bool {
  match (self, other) {
    (Complete(items=a, ..), Complete(items=b, ..)) => arrays_equal_by(a, b, eq)
    (Partial(items=a, reason=ra, ..), Partial(items=b, reason=rb, ..)) =>
      ra == rb && arrays_equal_by(a, b, eq)
    (Unavailable(reason=ra, ..), Unavailable(reason=rb, ..)) => ra == rb
    _ => false
  }
}

///|
/// Compares two `Listing` values structurally while ignoring `at`.
pub fn[T : Eq] Listing::same_observation(
  self : Listing[T],
  other : Listing[T],
) -> Bool {
  self.same_observation_by(other, (a, b) => a == b)
}

///|
fn[T] sorted_by_ref(
  items : ReadOnlyArray[T],
  get_ref : (T) -> ScopedRef,
) -> ReadOnlyArray[T] {
  let copy : Array[T] = []
  for item in items {
    copy.push(item)
  }
  copy.sort_by((a, b) => Compare::compare(get_ref(a), get_ref(b)))
  ReadOnlyArray::from_array(copy)
}

///|
fn[T] same_listing_by_ref(
  a : Listing[T],
  b : Listing[T],
  get_ref : (T) -> ScopedRef,
  eq : (T, T) -> Bool,
) -> Bool {
  match (a, b) {
    (Complete(items=ia, ..), Complete(items=ib, ..)) =>
      arrays_equal_by(
        sorted_by_ref(ia, get_ref),
        sorted_by_ref(ib, get_ref),
        eq,
      )
    (Partial(items=ia, reason=ra, ..), Partial(items=ib, reason=rb, ..)) =>
      ra == rb &&
      arrays_equal_by(
        sorted_by_ref(ia, get_ref),
        sorted_by_ref(ib, get_ref),
        eq,
      )
    (Unavailable(reason=ra, ..), Unavailable(reason=rb, ..)) => ra == rb
    _ => false
  }
}

///|
/// Snapshot-scoped identity equality for `Field`.
pub fn Field::same_identity(self : Field, other : Field) -> Bool {
  self.id == other.id
}

///|
/// Compares two `Field` records on observed facts, ignoring evidence paths.
pub fn Field::same_observation(self : Field, other : Field) -> Bool {
  self.id == other.id &&
  self.persistent_id.same_observation(other.persistent_id) &&
  self.physical_column.same_observation(other.physical_column) &&
  self.logical_type.same_observation(other.logical_type) &&
  self.storage_type.same_observation(other.storage_type) &&
  self.nullable.same_observation(other.nullable) &&
  self.unit.same_observation(other.unit) &&
  self.declared_roles.same_observation(other.declared_roles) &&
  same_optional_fact(self.key, other.key) &&
  same_optional_fact(self.time, other.time)
}

///|
/// Snapshot-scoped identity equality for `Dimension`.
pub fn Dimension::same_identity(self : Dimension, other : Dimension) -> Bool {
  self.id == other.id
}

///|
/// Compares two `Dimension` records on observed facts, ignoring evidence paths.
pub fn Dimension::same_observation(self : Dimension, other : Dimension) -> Bool {
  self.id == other.id &&
  self.persistent_id.same_observation(other.persistent_id) &&
  self.symbol.same_observation(other.symbol) &&
  self.source_field.same_observation(other.source_field) &&
  self.output_type.same_observation(other.output_type) &&
  self.groupable.same_observation(other.groupable) &&
  self.filterable.same_observation(other.filterable) &&
  self.projectable.same_observation(other.projectable) &&
  self.operators.same_observation(other.operators) &&
  self.utc_bucket.same_observation(other.utc_bucket) &&
  same_optional_fact(self.computed, other.computed)
}

///|
/// Snapshot-scoped identity equality for `Measure`.
pub fn Measure::same_identity(self : Measure, other : Measure) -> Bool {
  self.id == other.id
}

///|
/// Compares two `Measure` records on observed facts, ignoring evidence paths.
pub fn Measure::same_observation(self : Measure, other : Measure) -> Bool {
  self.id == other.id &&
  self.persistent_id.same_observation(other.persistent_id) &&
  self.symbol.same_observation(other.symbol) &&
  self.anchor.same_observation(other.anchor) &&
  self.aggregation.same_observation(other.aggregation) &&
  self.sampling.same_observation(other.sampling) &&
  self.statistics.same_observation(other.statistics)
}

///|
/// Snapshot-scoped identity equality for `Dataset`.
pub fn Dataset::same_identity(self : Dataset, other : Dataset) -> Bool {
  self.id == other.id
}

///|
/// Compares two `Dataset` records on observed facts and canonically ordered
/// child listings, ignoring evidence paths while preserving ordered `grain`.
pub fn Dataset::same_observation(self : Dataset, other : Dataset) -> Bool {
  self.id == other.id &&
  self.persistent_id.same_observation(other.persistent_id) &&
  self.symbol.same_observation(other.symbol) &&
  self.kind.same_observation(other.kind) &&
  self.source.same_observation(other.source) &&
  self.subjects.same_observation(other.subjects) &&
  self.grain.same_observation(other.grain) &&
  self.scope.same_observation(other.scope) &&
  self.parent.same_observation(other.parent) &&
  self.clock.same_observation(other.clock) &&
  same_optional_fact(self.group_identity, other.group_identity) &&
  same_optional_fact(self.samples, other.samples) &&
  same_listing_by_ref(
    self.fields,
    other.fields,
    Field::scoped_ref,
    Field::same_observation,
  ) &&
  same_listing_by_ref(
    self.dimensions,
    other.dimensions,
    Dimension::scoped_ref,
    Dimension::same_observation,
  ) &&
  same_listing_by_ref(
    self.measures,
    other.measures,
    Measure::scoped_ref,
    Measure::same_observation,
  )
}

///|
/// Snapshot-scoped identity equality for `Relation`.
pub fn Relation::same_identity(self : Relation, other : Relation) -> Bool {
  self.id == other.id
}

///|
/// Compares two `Relation` records on observed facts, ignoring evidence paths
/// while preserving ordered `key` and `guard_` expressions.
pub fn Relation::same_observation(self : Relation, other : Relation) -> Bool {
  self.id == other.id &&
  self.persistent_id.same_observation(other.persistent_id) &&
  self.from.same_observation(other.from) &&
  self.to.same_observation(other.to) &&
  self.from_cardinality.same_observation(other.from_cardinality) &&
  self.to_cardinality.same_observation(other.to_cardinality) &&
  self.key.same_observation(other.key) &&
  self.guard_.same_observation(other.guard_) &&
  self.from_role.same_observation(other.from_role) &&
  self.to_role.same_observation(other.to_role)
}

///|
/// Snapshot-scoped identity equality for `Link`.
pub fn Link::same_identity(self : Link, other : Link) -> Bool {
  self.id == other.id
}

///|
/// Compares two `Link` records on observed facts, ignoring evidence paths.
pub fn Link::same_observation(self : Link, other : Link) -> Bool {
  self.id == other.id &&
  self.persistent_id.same_observation(other.persistent_id) &&
  self.hub.same_observation(other.hub) &&
  self.participant.same_observation(other.participant) &&
  self.a_relation.same_observation(other.a_relation) &&
  self.z_relation.same_observation(other.z_relation) &&
  self.direction.same_observation(other.direction) &&
  self.guard_.same_observation(other.guard_)
}

///|
/// Compares two `Source` values by underlying artifact digest (`sha256`).
pub fn Source::same_artifact(self : Source, other : Source) -> Bool {
  self.sha256 == other.sha256
}

///|
/// Compares two `Snapshot` values by underlying artifact identity (`source.sha256`).
pub fn Snapshot::same_artifact(self : Snapshot, other : Snapshot) -> Bool {
  self.source.same_artifact(other.source)
}

///|
/// Compares two `Snapshot` values on observed model facts and coverage levels,
/// ignoring source artifact metadata, evidence pointers (`at`, `origins`), and
/// record listing order.
pub fn Snapshot::same_observation(self : Snapshot, other : Snapshot) -> Bool {
  self.format == other.format &&
  self.version == other.version &&
  self.requires == other.requires &&
  same_listing_by_ref(
    self.datasets,
    other.datasets,
    Dataset::scoped_ref,
    Dataset::same_observation,
  ) &&
  same_listing_by_ref(
    self.relations,
    other.relations,
    Relation::scoped_ref,
    Relation::same_observation,
  ) &&
  same_listing_by_ref(
    self.links,
    other.links,
    Link::scoped_ref,
    Link::same_observation,
  )
}
