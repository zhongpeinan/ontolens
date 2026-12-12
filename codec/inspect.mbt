///|
fn write_coverage_evidence(
  buf : StringBuilder,
  evidence : @index.CoverageEvidence,
) -> Unit {
  write_key(buf, "coverage", false)
  write_str(
    buf,
    match evidence.coverage {
      Complete => "complete"
      Partial => "partial"
      Unavailable => "unavailable"
    },
  )
  write_key(buf, "at", false)
  write_evidence_paths(buf, evidence.at)
  write_key(buf, "reason", false)
  write_nullable(buf, evidence.reason, write_reason)
}

///|
fn[T] write_query(
  buf : StringBuilder,
  name : String,
  query : @index.Query[T],
  write_ref : (StringBuilder, T) -> Unit,
) -> Unit {
  write_key(buf, name, false)
  buf.write_char('{')
  write_key(buf, "count", true)
  buf.write_string(query.items.length().to_string())
  write_key(buf, "items", false)
  write_readonly_array(buf, query.items, write_ref)
  write_coverage_evidence(buf, query.evidence)
  buf.write_char('}')
}

///|
fn start_inspection(
  index : @index.SemanticIndex,
  kind : String,
) -> StringBuilder {
  let buf = StringBuilder()
  buf.write_char('{')
  write_key(buf, "kind", true)
  write_str(buf, kind)
  write_key(buf, "source", false)
  write_source(buf, index.validated_snapshot().as_snapshot().source)
  buf
}

///|
/// Encodes the observed inventory and its coverage from a semantic index.
pub fn encode_inspection_overview(index : @index.SemanticIndex) -> String {
  let buf = start_inspection(index, "overview")
  write_query(buf, "datasets", index.datasets(), (b, v) => {
    write_dataset_ref(b, v.id)
  })
  write_query(buf, "relations", index.relations(), (b, v) => {
    write_relation_ref(b, v.id)
  })
  write_query(buf, "links", index.links(), (b, v) => write_link_ref(b, v.id))
  buf.write_char('}')
  buf.to_string()
}

///|
fn[T] write_lookup(
  buf : StringBuilder,
  id : String,
  lookup : @index.Lookup[T],
  write_found : (StringBuilder, T) -> Unit,
) -> Unit {
  write_key(buf, "id", false)
  write_str(buf, id)
  write_key(buf, "status", false)
  match lookup {
    Found(record, at~) => {
      write_str(buf, "found")
      write_key(buf, "at", false)
      write_evidence_paths(buf, at)
      write_found(buf, record)
    }
    Absent(evidence) => {
      write_str(buf, "absent")
      write_coverage_evidence(buf, evidence)
    }
    Unobserved(evidence) => {
      write_str(buf, "unobserved")
      write_coverage_evidence(buf, evidence)
    }
  }
}

///|
/// Encodes one dataset lookup and the coverage of each member and edge query.
pub fn encode_inspection_entity(
  index : @index.SemanticIndex,
  dataset : @model.DatasetRef,
) -> String {
  let buf = start_inspection(index, "entity")
  write_lookup(buf, dataset.dataset_id, index.dataset(dataset), (b, record) => {
    write_key(b, "record", false)
    write_dataset(b, record)
    write_query(b, "fields", index.fields(dataset), (b, v) => {
      write_field_ref(b, v.id)
    })
    write_query(b, "dimensions", index.dimensions(dataset), (b, v) => {
      write_dimension_ref(b, v.id)
    })
    write_query(b, "measures", index.measures(dataset), (b, v) => {
      write_measure_ref(b, v.id)
    })
    write_query(b, "incoming", index.incoming(dataset), (b, v) => {
      write_relation_ref(b, v.id)
    })
    write_query(b, "outgoing", index.outgoing(dataset), (b, v) => {
      write_relation_ref(b, v.id)
    })
  })
  buf.write_char('}')
  buf.to_string()
}

///|
/// Encodes one relation lookup with its evidence and provenance.
pub fn encode_inspection_relation(
  index : @index.SemanticIndex,
  relation : @model.RelationRef,
) -> String {
  let buf = start_inspection(index, "relation")
  write_lookup(buf, relation.relation_id, index.relation(relation), (b, record) => {
    write_key(b, "record", false)
    write_relation(b, record)
  })
  buf.write_char('}')
  buf.to_string()
}
