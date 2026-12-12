///|
/// Evidence for the membership coverage of an inventory or filtered query.
#derive(Eq, Debug)
pub struct CoverageEvidence {
  coverage : @model.Coverage
  at : @model.EvidencePaths
  reason : @model.UnavailableReason?
}

///|
/// Observed records in scoped ID order, with the coverage of their enumeration.
#derive(Eq, Debug)
pub struct Query[T] {
  items : ReadOnlyArray[T]
  evidence : CoverageEvidence
}

///|
/// An identity match, a proven absence, or a miss under incomplete coverage.
#derive(Eq, Debug)
pub(all) enum Lookup[T] {
  Found(T, at~ : @model.EvidencePaths)
  Absent(CoverageEvidence)
  Unobserved(CoverageEvidence)
}

///|
priv struct Inventory[K, T] {
  by_id : @sorted_map.SortedMap[K, T]
  query : Query[T]
}

///|
fn[T] listing_evidence(listing : @model.Listing[T]) -> CoverageEvidence {
  { coverage: listing.coverage(), at: listing.at(), reason: listing.reason(), }
}

///|
fn[K : Compare, T] inventory(
  listing : @model.Listing[T],
  get_id : (T) -> K,
) -> Inventory[K, T] {
  let by_id = @sorted_map.SortedMap::from_iter(
    listing.items().iter().map(item => (get_id(item), item)),
  )
  let ordered = by_id.iter().map(entry => entry.1).collect()
  {
    by_id,
    query: {
      items: ReadOnlyArray::from_array(ordered),
      evidence: listing_evidence(listing),
    },
  }
}

///|
fn[T] missing(evidence : CoverageEvidence) -> Lookup[T] {
  match evidence.coverage {
    Complete => Absent(evidence)
    Partial | Unavailable => Unobserved(evidence)
  }
}

///|
fn[K : Compare, T] Inventory::lookup(
  self : Inventory[K, T],
  id : K,
  get_at : (T) -> @model.EvidencePaths,
) -> Lookup[T] {
  match self.by_id.get(id) {
    Some(record) => Found(record, at=get_at(record))
    None => missing(self.query.evidence)
  }
}

///|
priv struct Members {
  fields : Inventory[@model.FieldRef, @model.Field]
  dimensions : Inventory[@model.DimensionRef, @model.Dimension]
  measures : Inventory[@model.MeasureRef, @model.Measure]
}

///|
priv struct Adjacency {
  by_dataset : @sorted_map.SortedMap[
    @model.DatasetRef,
    ReadOnlyArray[@model.Relation],
  ]
  evidence : CoverageEvidence
}

///|
/// Read-only identity and adjacency indexes derived from one validated snapshot.
pub struct SemanticIndex {
  priv validated : @validation.ValidatedSnapshot
  priv datasets : Inventory[@model.DatasetRef, @model.Dataset]
  priv members : @sorted_map.SortedMap[@model.DatasetRef, Members]
  priv relations : Inventory[@model.RelationRef, @model.Relation]
  priv links : Inventory[@model.LinkRef, @model.Link]
  priv incoming : Adjacency
  priv outgoing : Adjacency
}

///|
fn adjacency(
  relations : Query[@model.Relation],
  endpoint : (@model.Relation) -> @model.Fact[@model.DatasetRef],
) -> Adjacency {
  let buckets : Map[@model.DatasetRef, Array[@model.Relation]] = Map([])
  let paths : Array[@model.JsonPointer] = []
  for path in relations.evidence.at.paths {
    paths.push(path)
  }
  let mut reason = relations.evidence.reason
  let mut has_unknown_endpoint = false
  for relation in relations.items {
    let fact = endpoint(relation)
    match fact.value() {
      Some(id) =>
        match buckets.get(id) {
          Some(bucket) => bucket.push(relation)
          None => buckets[id] = [relation]
        }
      None => {
        has_unknown_endpoint = true
        if reason is None {
          reason = fact.reason()
        }
        for path in fact.at().paths {
          paths.push(path)
        }
      }
    }
  }
  let evidence = if has_unknown_endpoint {
    {
      coverage: Partial,
      at: @model.EvidencePaths::new(paths) catch {
        _ => relations.evidence.at
      },
      reason,
    }
  } else {
    relations.evidence
  }
  let by_dataset = @sorted_map.SortedMap::from_iter(
    buckets.iter().map(entry => (entry.0, ReadOnlyArray::from_array(entry.1))),
  )
  { by_dataset, evidence, }
}

///|
pub fn SemanticIndex::new(
  validated : @validation.ValidatedSnapshot,
) -> SemanticIndex {
  let snapshot = validated.as_snapshot()
  let datasets = inventory(snapshot.datasets, dataset => dataset.id)
  let members = @sorted_map.SortedMap::from_iter(
    datasets.by_id
    .iter()
    .map(entry => {
      let (id, dataset) = entry
      (
        id,
        {
          fields: inventory(dataset.fields, field => field.id),
          dimensions: inventory(dataset.dimensions, dimension => dimension.id),
          measures: inventory(dataset.measures, measure => measure.id),
        },
      )
    }),
  )
  let relations = inventory(snapshot.relations, relation => relation.id)
  let links = inventory(snapshot.links, link => link.id)
  {
    validated,
    datasets,
    members,
    relations,
    links,
    incoming: adjacency(relations.query, relation => relation.to),
    outgoing: adjacency(relations.query, relation => relation.from),
  }
}

///|
/// Returns the authoritative snapshot used to construct this index.
pub fn SemanticIndex::validated_snapshot(
  self : SemanticIndex,
) -> @validation.ValidatedSnapshot {
  self.validated
}

///|
pub fn SemanticIndex::dataset(
  self : SemanticIndex,
  id : @model.DatasetRef,
) -> Lookup[@model.Dataset] {
  self.datasets.lookup(id, record => record.at)
}

///|
pub fn SemanticIndex::datasets(self : SemanticIndex) -> Query[@model.Dataset] {
  self.datasets.query
}

///|
pub fn SemanticIndex::relation(
  self : SemanticIndex,
  id : @model.RelationRef,
) -> Lookup[@model.Relation] {
  self.relations.lookup(id, record => record.at)
}

///|
pub fn SemanticIndex::relations(self : SemanticIndex) -> Query[@model.Relation] {
  self.relations.query
}

///|
pub fn SemanticIndex::link(
  self : SemanticIndex,
  id : @model.LinkRef,
) -> Lookup[@model.Link] {
  self.links.lookup(id, record => record.at)
}

///|
pub fn SemanticIndex::links(self : SemanticIndex) -> Query[@model.Link] {
  self.links.query
}

///|
pub fn SemanticIndex::field(
  self : SemanticIndex,
  id : @model.FieldRef,
) -> Lookup[@model.Field] {
  match self.members.get(id.owner()) {
    Some(members) => members.fields.lookup(id, record => record.at)
    None => missing(self.datasets.query.evidence)
  }
}

///|
pub fn SemanticIndex::fields(
  self : SemanticIndex,
  owner : @model.DatasetRef,
) -> Query[@model.Field] {
  match self.members.get(owner) {
    Some(members) => members.fields.query
    None =>
      {
        items: ReadOnlyArray::from_array([]),
        evidence: self.datasets.query.evidence,
      }
  }
}

///|
pub fn SemanticIndex::dimension(
  self : SemanticIndex,
  id : @model.DimensionRef,
) -> Lookup[@model.Dimension] {
  match self.members.get(id.owner()) {
    Some(members) => members.dimensions.lookup(id, record => record.at)
    None => missing(self.datasets.query.evidence)
  }
}

///|
pub fn SemanticIndex::dimensions(
  self : SemanticIndex,
  owner : @model.DatasetRef,
) -> Query[@model.Dimension] {
  match self.members.get(owner) {
    Some(members) => members.dimensions.query
    None =>
      {
        items: ReadOnlyArray::from_array([]),
        evidence: self.datasets.query.evidence,
      }
  }
}

///|
pub fn SemanticIndex::measure(
  self : SemanticIndex,
  id : @model.MeasureRef,
) -> Lookup[@model.Measure] {
  match self.members.get(id.owner()) {
    Some(members) => members.measures.lookup(id, record => record.at)
    None => missing(self.datasets.query.evidence)
  }
}

///|
pub fn SemanticIndex::measures(
  self : SemanticIndex,
  owner : @model.DatasetRef,
) -> Query[@model.Measure] {
  match self.members.get(owner) {
    Some(members) => members.measures.query
    None =>
      {
        items: ReadOnlyArray::from_array([]),
        evidence: self.datasets.query.evidence,
      }
  }
}

///|
fn Adjacency::query(
  self : Adjacency,
  dataset : @model.DatasetRef,
) -> Query[@model.Relation] {
  {
    items: self.by_dataset.get(dataset).unwrap_or(ReadOnlyArray::from_array([])),
    evidence: self.evidence,
  }
}

///|
/// Enumerates observed target positions, including self-loops.
pub fn SemanticIndex::incoming(
  self : SemanticIndex,
  dataset : @model.DatasetRef,
) -> Query[@model.Relation] {
  self.incoming.query(dataset)
}

///|
/// Enumerates observed source positions, including self-loops.
pub fn SemanticIndex::outgoing(
  self : SemanticIndex,
  dataset : @model.DatasetRef,
) -> Query[@model.Relation] {
  self.outgoing.query(dataset)
}
