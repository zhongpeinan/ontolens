///|
/// Scoped reference to a dataset within a snapshot: `["dataset", dataset_id]`.
#derive(Eq, Hash, Debug)
pub struct DatasetRef {
  dataset_id : String
}

///|
pub impl Compare for DatasetRef with fn compare(self, other) {
  compare_utf8(self.dataset_id, other.dataset_id)
}

///|
/// Constructs a `DatasetRef`, rejecting an empty identifier.
pub fn DatasetRef::new(dataset_id : String) -> DatasetRef raise ModelError {
  ignore(require_non_empty(dataset_id, kind="dataset_id"))
  { dataset_id, }
}

///|
/// Scoped reference to a field owned by a dataset: `["field", dataset_id, local_id]`.
#derive(Eq, Hash, Debug)
pub struct FieldRef {
  dataset_id : String
  local_id : String
}

///|
pub impl Compare for FieldRef with fn compare(self, other) {
  let ord = compare_utf8(self.dataset_id, other.dataset_id)
  if ord != 0 {
    ord
  } else {
    compare_utf8(self.local_id, other.local_id)
  }
}

///|
/// Constructs a `FieldRef`, rejecting empty dataset or local identifiers.
pub fn FieldRef::new(
  dataset_id~ : String,
  local_id~ : String,
) -> FieldRef raise ModelError {
  ignore(require_non_empty(dataset_id, kind="dataset_id"))
  ignore(require_non_empty(local_id, kind="field_id"))
  { dataset_id, local_id, }
}

///|
/// Returns the owning `DatasetRef` for this field.
pub fn FieldRef::owner(self : FieldRef) -> DatasetRef {
  { dataset_id: self.dataset_id, }
}

///|
/// Scoped reference to a dimension owned by a dataset: `["dimension", dataset_id, local_id]`.
#derive(Eq, Hash, Debug)
pub struct DimensionRef {
  dataset_id : String
  local_id : String
}

///|
pub impl Compare for DimensionRef with fn compare(self, other) {
  let ord = compare_utf8(self.dataset_id, other.dataset_id)
  if ord != 0 {
    ord
  } else {
    compare_utf8(self.local_id, other.local_id)
  }
}

///|
/// Constructs a `DimensionRef`, rejecting empty dataset or local identifiers.
pub fn DimensionRef::new(
  dataset_id~ : String,
  local_id~ : String,
) -> DimensionRef raise ModelError {
  ignore(require_non_empty(dataset_id, kind="dataset_id"))
  ignore(require_non_empty(local_id, kind="dimension_id"))
  { dataset_id, local_id, }
}

///|
/// Returns the owning `DatasetRef` for this dimension.
pub fn DimensionRef::owner(self : DimensionRef) -> DatasetRef {
  { dataset_id: self.dataset_id, }
}

///|
/// Scoped reference to a measure owned by a dataset: `["measure", dataset_id, local_id]`.
#derive(Eq, Hash, Debug)
pub struct MeasureRef {
  dataset_id : String
  local_id : String
}

///|
pub impl Compare for MeasureRef with fn compare(self, other) {
  let ord = compare_utf8(self.dataset_id, other.dataset_id)
  if ord != 0 {
    ord
  } else {
    compare_utf8(self.local_id, other.local_id)
  }
}

///|
/// Constructs a `MeasureRef`, rejecting empty dataset or local identifiers.
pub fn MeasureRef::new(
  dataset_id~ : String,
  local_id~ : String,
) -> MeasureRef raise ModelError {
  ignore(require_non_empty(dataset_id, kind="dataset_id"))
  ignore(require_non_empty(local_id, kind="measure_id"))
  { dataset_id, local_id, }
}

///|
/// Returns the owning `DatasetRef` for this measure.
pub fn MeasureRef::owner(self : MeasureRef) -> DatasetRef {
  { dataset_id: self.dataset_id, }
}

///|
/// Scoped reference to a relation within a snapshot: `["relation", relation_id]`.
#derive(Eq, Hash, Debug)
pub struct RelationRef {
  relation_id : String
}

///|
pub impl Compare for RelationRef with fn compare(self, other) {
  compare_utf8(self.relation_id, other.relation_id)
}

///|
/// Constructs a `RelationRef`, rejecting an empty identifier.
pub fn RelationRef::new(relation_id : String) -> RelationRef raise ModelError {
  ignore(require_non_empty(relation_id, kind="relation_id"))
  { relation_id, }
}

///|
/// Scoped reference to a link within a snapshot: `["link", link_id]`.
#derive(Eq, Hash, Debug)
pub struct LinkRef {
  link_id : String
}

///|
pub impl Compare for LinkRef with fn compare(self, other) {
  compare_utf8(self.link_id, other.link_id)
}

///|
/// Constructs a `LinkRef`, rejecting an empty identifier.
pub fn LinkRef::new(link_id : String) -> LinkRef raise ModelError {
  ignore(require_non_empty(link_id, kind="link_id"))
  { link_id, }
}

///|
/// Unified typed reference covering all six Model IR record families.
#derive(Eq, Hash, Debug)
pub(all) enum ScopedRef {
  Dataset(DatasetRef)
  Field(FieldRef)
  Dimension(DimensionRef)
  Measure(MeasureRef)
  Relation(RelationRef)
  Link(LinkRef)
}

///|
/// Returns the canonical lowercase record-family tag for this reference.
pub fn ScopedRef::kind_tag(self : ScopedRef) -> String {
  match self {
    Dataset(_) => "dataset"
    Field(_) => "field"
    Dimension(_) => "dimension"
    Measure(_) => "measure"
    Relation(_) => "relation"
    Link(_) => "link"
  }
}

///|
pub impl Compare for ScopedRef with fn compare(self, other) {
  let ord = compare_utf8(self.kind_tag(), other.kind_tag())
  if ord != 0 {
    return ord
  }
  match (self, other) {
    (Dataset(a), Dataset(b)) => Compare::compare(a, b)
    (Field(a), Field(b)) => Compare::compare(a, b)
    (Dimension(a), Dimension(b)) => Compare::compare(a, b)
    (Measure(a), Measure(b)) => Compare::compare(a, b)
    (Relation(a), Relation(b)) => Compare::compare(a, b)
    (Link(a), Link(b)) => Compare::compare(a, b)
    _ => 0
  }
}

///|
/// Publisher-guaranteed persistent identifier separated from public symbols and
/// ordinary snapshot-scoped IDs.
#derive(Eq, Hash, Debug)
pub struct PersistentId {
  namespace_ : String
  token : String
}

///|
pub impl Compare for PersistentId with fn compare(self, other) {
  let ord = compare_utf8(self.namespace_, other.namespace_)
  if ord != 0 {
    ord
  } else {
    compare_utf8(self.token, other.token)
  }
}

///|
/// Constructs a `PersistentId`, rejecting an empty namespace or token.
pub fn PersistentId::new(
  namespace_~ : String,
  token~ : String,
) -> PersistentId raise ModelError {
  ignore(require_non_empty(namespace_, kind="persistent_id_namespace"))
  ignore(require_non_empty(token, kind="persistent_id_token"))
  { namespace_, token, }
}
