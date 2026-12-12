///|
fn write_str(buf : StringBuilder, s : String) -> Unit {
  buf.write_string(@json.Json::string(s).stringify())
}

///|
fn write_bool(buf : StringBuilder, b : Bool) -> Unit {
  buf.write_string(if b { "true" } else { "false" })
}

///|
fn write_number(buf : StringBuilder, value : Double, repr : String?) -> Unit {
  match repr {
    Some(r) => buf.write_string(r)
    None => buf.write_string(@json.Json::number(value).stringify())
  }
}

///|
fn[T] write_array(
  buf : StringBuilder,
  items : ArrayView[T],
  write_item : (StringBuilder, T) -> Unit,
) -> Unit {
  buf.write_char('[')
  for i, item in items {
    if i > 0 {
      buf.write_char(',')
    }
    write_item(buf, item)
  }
  buf.write_char(']')
}

///|
fn[T] write_readonly_array(
  buf : StringBuilder,
  items : ReadOnlyArray[T],
  write_item : (StringBuilder, T) -> Unit,
) -> Unit {
  buf.write_char('[')
  for i, item in items {
    if i > 0 {
      buf.write_char(',')
    }
    write_item(buf, item)
  }
  buf.write_char(']')
}

///|
fn[T] write_nullable(
  buf : StringBuilder,
  value : T?,
  write_inner : (StringBuilder, T) -> Unit,
) -> Unit {
  match value {
    None => buf.write_string("null")
    Some(v) => write_inner(buf, v)
  }
}

///|
fn write_key(buf : StringBuilder, key : String, first : Bool) -> Unit {
  if !first {
    buf.write_char(',')
  }
  write_str(buf, key)
  buf.write_char(':')
}

///|
fn write_json_value(buf : StringBuilder, value : @model.JsonValue) -> Unit {
  match value {
    Null => buf.write_string("null")
    Bool(b) => write_bool(buf, b)
    Number(n, repr~) => write_number(buf, n, repr)
    String(s) => write_str(buf, s)
    Array(items) => write_readonly_array(buf, items, write_json_value)
    Object(entries) => {
      let pairs : Array[(String, @model.JsonValue)] = []
      entries.each((k, v) => pairs.push((k, v)))
      pairs.sort_by((a, b) => @model.compare_utf8(a.0, b.0))
      buf.write_char('{')
      for i, pair in pairs {
        if i > 0 {
          buf.write_char(',')
        }
        write_str(buf, pair.0)
        buf.write_char(':')
        write_json_value(buf, pair.1)
      }
      buf.write_char('}')
    }
  }
}

///|
fn write_profile_payload(
  buf : StringBuilder,
  payload : @model.ProfilePayload,
) -> Unit {
  buf.write_char('{')
  write_key(buf, "profile", true)
  write_str(buf, payload.profile)
  write_key(buf, "raw", false)
  write_json_value(buf, payload.raw)
  buf.write_char('}')
}

///|
fn write_token_set(buf : StringBuilder, tokens : @model.TokenSet) -> Unit {
  write_readonly_array(buf, tokens.items, write_str)
}

///|
fn write_evidence_paths(
  buf : StringBuilder,
  paths : @model.EvidencePaths,
) -> Unit {
  write_readonly_array(buf, paths.paths, (b, p) => write_str(b, p.raw))
}

///|
fn write_reason(buf : StringBuilder, reason : @model.UnavailableReason) -> Unit {
  match reason {
    Omitted => write_str(buf, "omitted")
    Unsupported => write_str(buf, "unsupported")
    Redacted => write_str(buf, "redacted")
  }
}

///|
fn write_dataset_ref(buf : StringBuilder, ref_ : @model.DatasetRef) -> Unit {
  write_array(buf, ["dataset", ref_.dataset_id], write_str)
}

///|
fn write_field_ref(buf : StringBuilder, ref_ : @model.FieldRef) -> Unit {
  write_array(buf, ["field", ref_.dataset_id, ref_.local_id], write_str)
}

///|
fn write_dimension_ref(buf : StringBuilder, ref_ : @model.DimensionRef) -> Unit {
  write_array(buf, ["dimension", ref_.dataset_id, ref_.local_id], write_str)
}

///|
fn write_measure_ref(buf : StringBuilder, ref_ : @model.MeasureRef) -> Unit {
  write_array(buf, ["measure", ref_.dataset_id, ref_.local_id], write_str)
}

///|
fn write_relation_ref(buf : StringBuilder, ref_ : @model.RelationRef) -> Unit {
  write_array(buf, ["relation", ref_.relation_id], write_str)
}

///|
fn write_link_ref(buf : StringBuilder, ref_ : @model.LinkRef) -> Unit {
  write_array(buf, ["link", ref_.link_id], write_str)
}

///|
fn write_persistent_id(buf : StringBuilder, pid : @model.PersistentId) -> Unit {
  buf.write_char('{')
  write_key(buf, "namespace", true)
  write_str(buf, pid.namespace_)
  write_key(buf, "token", false)
  write_str(buf, pid.token)
  buf.write_char('}')
}

///|
fn[T] write_fact(
  buf : StringBuilder,
  fact : @model.Fact[T],
  write_val : (StringBuilder, T) -> Unit,
) -> Unit {
  buf.write_char('{')
  match fact {
    Known(value~, at~, origins~) => {
      write_key(buf, "state", true)
      write_str(buf, "known")
      write_key(buf, "value", false)
      write_val(buf, value)
      write_key(buf, "at", false)
      write_evidence_paths(buf, at)
      if !origins.is_empty() {
        write_key(buf, "origins", false)
        let pairs : Array[(@model.JsonPointer, @model.EvidencePaths)] = []
        origins.each((k, v) => pairs.push((k, v)))
        pairs.sort_by((a, b) => Compare::compare(a.0, b.0))
        buf.write_char('{')
        for i, pair in pairs {
          if i > 0 {
            buf.write_char(',')
          }
          write_str(buf, pair.0.raw)
          buf.write_char(':')
          write_evidence_paths(buf, pair.1)
        }
        buf.write_char('}')
      }
    }
    Unavailable(reason~, at~) => {
      write_key(buf, "state", true)
      write_str(buf, "unavailable")
      write_key(buf, "reason", false)
      write_reason(buf, reason)
      write_key(buf, "at", false)
      write_evidence_paths(buf, at)
    }
  }
  buf.write_char('}')
}

///|
fn[T] write_record_listing(
  buf : StringBuilder,
  listing : @model.Listing[T],
  get_ref : (T) -> @model.ScopedRef,
  write_item : (StringBuilder, T) -> Unit,
) -> Unit {
  let sort_items = (items : ReadOnlyArray[T]) => {
    let copy : Array[T] = []
    for item in items {
      copy.push(item)
    }
    copy.sort_by((a, b) => Compare::compare(get_ref(a), get_ref(b)))
    copy
  }
  buf.write_char('{')
  match listing {
    Complete(items~, at~) => {
      write_key(buf, "coverage", true)
      write_str(buf, "complete")
      write_key(buf, "items", false)
      write_array(buf, sort_items(items), write_item)
      write_key(buf, "at", false)
      write_evidence_paths(buf, at)
    }
    Partial(items~, reason~, at~) => {
      write_key(buf, "coverage", true)
      write_str(buf, "partial")
      write_key(buf, "items", false)
      write_array(buf, sort_items(items), write_item)
      write_key(buf, "reason", false)
      write_reason(buf, reason)
      write_key(buf, "at", false)
      write_evidence_paths(buf, at)
    }
    Unavailable(reason~, at~) => {
      write_key(buf, "coverage", true)
      write_str(buf, "unavailable")
      write_key(buf, "items", false)
      buf.write_string("[]")
      write_key(buf, "reason", false)
      write_reason(buf, reason)
      write_key(buf, "at", false)
      write_evidence_paths(buf, at)
    }
  }
  buf.write_char('}')
}

///|
fn write_type_descriptor(
  buf : StringBuilder,
  ty : @model.TypeDescriptor,
) -> Unit {
  match ty {
    Nominal(name) => write_str(buf, name)
    Structured(payload) => write_profile_payload(buf, payload)
  }
}

///|
fn write_typed_literal(buf : StringBuilder, lit : @model.TypedLiteral) -> Unit {
  buf.write_char('{')
  match lit {
    Null => {
      write_key(buf, "kind", true)
      write_str(buf, "null")
    }
    Bool(b) => {
      write_key(buf, "kind", true)
      write_str(buf, "bool")
      write_key(buf, "value", false)
      write_bool(buf, b)
    }
    Int(i) => {
      write_key(buf, "kind", true)
      write_str(buf, "int")
      write_key(buf, "value", false)
      write_str(buf, i.to_string())
    }
    Number(n, repr~) => {
      write_key(buf, "kind", true)
      write_str(buf, "number")
      write_key(buf, "value", false)
      write_number(buf, n, repr)
    }
    String(s) => {
      write_key(buf, "kind", true)
      write_str(buf, "string")
      write_key(buf, "value", false)
      write_str(buf, s)
    }
    Array(items) => {
      write_key(buf, "kind", true)
      write_str(buf, "array")
      write_key(buf, "items", false)
      write_readonly_array(buf, items, write_typed_literal)
    }
    Profile(payload) => {
      write_key(buf, "kind", true)
      write_str(buf, "profile")
      write_key(buf, "profile", false)
      write_str(buf, payload.profile)
      write_key(buf, "raw", false)
      write_json_value(buf, payload.raw)
    }
  }
  buf.write_char('}')
}

///|
fn write_cardinality(buf : StringBuilder, card : @model.Cardinality) -> Unit {
  match card {
    ZeroOrOne => write_str(buf, "zero_or_one")
    One => write_str(buf, "one")
    ZeroOrMore => write_str(buf, "zero_or_more")
    OneOrMore => write_str(buf, "one_or_more")
    Opaque(payload) => write_profile_payload(buf, payload)
  }
}

///|
fn write_link_direction(
  buf : StringBuilder,
  dir : @model.LinkDirection,
) -> Unit {
  match dir {
    Undirected => write_str(buf, "undirected")
    AToZ => write_str(buf, "a_to_z")
    ZToA => write_str(buf, "z_to_a")
    Bidirectional => write_str(buf, "bidirectional")
    Opaque(payload) => write_profile_payload(buf, payload)
  }
}

///|
fn write_guard(buf : StringBuilder, guard_expr : @model.Guard) -> Unit {
  buf.write_char('{')
  match guard_expr {
    Comparison(operand~, operator~, input~) => {
      write_key(buf, "op", true)
      write_str(buf, "comparison")
      write_key(buf, "operand", false)
      write_field_ref(buf, operand)
      write_key(buf, "operator", false)
      write_str(buf, operator)
      write_key(buf, "input", false)
      write_typed_literal(buf, input)
    }
    All(inputs) => {
      write_key(buf, "op", true)
      write_str(buf, "all")
      write_key(buf, "inputs", false)
      write_readonly_array(buf, inputs, write_guard)
    }
    Any(inputs) => {
      write_key(buf, "op", true)
      write_str(buf, "any")
      write_key(buf, "inputs", false)
      write_readonly_array(buf, inputs, write_guard)
    }
    Opaque(payload) => {
      write_key(buf, "op", true)
      write_str(buf, "opaque")
      write_key(buf, "profile", false)
      write_str(buf, payload.profile)
      write_key(buf, "raw", false)
      write_json_value(buf, payload.raw)
    }
  }
  buf.write_char('}')
}

///|
fn write_match_key(buf : StringBuilder, key : @model.MatchKey) -> Unit {
  buf.write_char('{')
  match key {
    Eq(from~, to~) => {
      write_key(buf, "op", true)
      write_str(buf, "eq")
      write_key(buf, "from", false)
      write_field_ref(buf, from)
      write_key(buf, "to", false)
      write_field_ref(buf, to)
    }
    And(inputs) => {
      write_key(buf, "op", true)
      write_str(buf, "and")
      write_key(buf, "inputs", false)
      write_readonly_array(buf, inputs, write_match_key)
    }
    Or(inputs) => {
      write_key(buf, "op", true)
      write_str(buf, "or")
      write_key(buf, "inputs", false)
      write_readonly_array(buf, inputs, write_match_key)
    }
    Prefer(primary~, fallback~) => {
      write_key(buf, "op", true)
      write_str(buf, "prefer")
      write_key(buf, "inputs", false)
      write_array(buf, [primary, fallback], write_match_key)
    }
    Opaque(payload) => {
      write_key(buf, "op", true)
      write_str(buf, "opaque")
      write_key(buf, "profile", false)
      write_str(buf, payload.profile)
      write_key(buf, "raw", false)
      write_json_value(buf, payload.raw)
    }
  }
  buf.write_char('}')
}

///|
fn write_field(buf : StringBuilder, field : @model.Field) -> Unit {
  buf.write_char('{')
  write_key(buf, "id", true)
  write_field_ref(buf, field.id)
  write_key(buf, "persistent_id", false)
  write_fact(buf, field.persistent_id, (b, v) => {
    write_nullable(b, v, write_persistent_id)
  })
  write_key(buf, "at", false)
  write_evidence_paths(buf, field.at)
  write_key(buf, "physical_column", false)
  write_fact(buf, field.physical_column, (b, v) => {
    write_nullable(b, v, write_str)
  })
  write_key(buf, "logical_type", false)
  write_fact(buf, field.logical_type, write_type_descriptor)
  write_key(buf, "storage_type", false)
  write_fact(buf, field.storage_type, (b, v) => {
    write_nullable(b, v, write_type_descriptor)
  })
  write_key(buf, "nullable", false)
  write_fact(buf, field.nullable, write_bool)
  write_key(buf, "unit", false)
  write_fact(buf, field.unit, (b, v) => write_nullable(b, v, write_str))
  write_key(buf, "declared_roles", false)
  write_fact(buf, field.declared_roles, write_token_set)
  if field.key is Some(key) {
    write_key(buf, "key", false)
    write_fact(buf, key, write_bool)
  }
  if field.time is Some(time) {
    write_key(buf, "time", false)
    write_fact(buf, time, (b, v) => write_nullable(b, v, write_profile_payload))
  }
  buf.write_char('}')
}

///|
fn write_dimension(buf : StringBuilder, dim : @model.Dimension) -> Unit {
  buf.write_char('{')
  write_key(buf, "id", true)
  write_dimension_ref(buf, dim.id)
  write_key(buf, "persistent_id", false)
  write_fact(buf, dim.persistent_id, (b, v) => {
    write_nullable(b, v, write_persistent_id)
  })
  write_key(buf, "at", false)
  write_evidence_paths(buf, dim.at)
  write_key(buf, "symbol", false)
  write_fact(buf, dim.symbol, write_str)
  write_key(buf, "source_field", false)
  write_fact(buf, dim.source_field, (b, v) => {
    write_nullable(b, v, write_field_ref)
  })
  write_key(buf, "output_type", false)
  write_fact(buf, dim.output_type, write_type_descriptor)
  write_key(buf, "groupable", false)
  write_fact(buf, dim.groupable, write_bool)
  write_key(buf, "filterable", false)
  write_fact(buf, dim.filterable, write_bool)
  write_key(buf, "projectable", false)
  write_fact(buf, dim.projectable, write_bool)
  write_key(buf, "operators", false)
  write_fact(buf, dim.operators, write_token_set)
  write_key(buf, "utc_bucket", false)
  write_fact(buf, dim.utc_bucket, (b, v) => write_nullable(b, v, write_str))
  if dim.computed is Some(computed) {
    write_key(buf, "computed", false)
    write_fact(buf, computed, write_bool)
  }
  buf.write_char('}')
}

///|
fn write_measure(buf : StringBuilder, meas : @model.Measure) -> Unit {
  buf.write_char('{')
  write_key(buf, "id", true)
  write_measure_ref(buf, meas.id)
  write_key(buf, "persistent_id", false)
  write_fact(buf, meas.persistent_id, (b, v) => {
    write_nullable(b, v, write_persistent_id)
  })
  write_key(buf, "at", false)
  write_evidence_paths(buf, meas.at)
  write_key(buf, "symbol", false)
  write_fact(buf, meas.symbol, write_str)
  write_key(buf, "anchor", false)
  write_fact(buf, meas.anchor, (b, v) => write_nullable(b, v, write_field_ref))
  write_key(buf, "aggregation", false)
  write_fact(buf, meas.aggregation, write_str)
  write_key(buf, "sampling", false)
  write_fact(buf, meas.sampling, (b, v) => {
    write_nullable(b, v, write_profile_payload)
  })
  write_key(buf, "statistics", false)
  write_fact(buf, meas.statistics, (b, v) => {
    write_nullable(b, v, write_profile_payload)
  })
  buf.write_char('}')
}

///|
fn write_subject_binding(
  buf : StringBuilder,
  binding : @model.SubjectBinding,
) -> Unit {
  buf.write_char('{')
  write_key(buf, "entity", true)
  write_str(buf, binding.entity)
  write_key(buf, "field", false)
  write_nullable(buf, binding.field, write_field_ref)
  buf.write_char('}')
}

///|
fn write_dataset(buf : StringBuilder, ds : @model.Dataset) -> Unit {
  buf.write_char('{')
  write_key(buf, "id", true)
  write_dataset_ref(buf, ds.id)
  write_key(buf, "persistent_id", false)
  write_fact(buf, ds.persistent_id, (b, v) => {
    write_nullable(b, v, write_persistent_id)
  })
  write_key(buf, "at", false)
  write_evidence_paths(buf, ds.at)
  write_key(buf, "symbol", false)
  write_fact(buf, ds.symbol, write_str)
  write_key(buf, "kind", false)
  write_fact(buf, ds.kind, write_str)
  write_key(buf, "source", false)
  write_fact(buf, ds.source, (b, v) => write_nullable(b, v, write_str))
  write_key(buf, "subjects", false)
  write_fact(buf, ds.subjects, (b, bindings) => {
    write_readonly_array(b, bindings, write_subject_binding)
  })
  write_key(buf, "grain", false)
  write_fact(buf, ds.grain, (b, refs) => {
    write_readonly_array(b, refs, write_field_ref)
  })
  write_key(buf, "scope", false)
  write_fact(buf, ds.scope, (b, v) => {
    write_nullable(b, v, write_profile_payload)
  })
  write_key(buf, "parent", false)
  write_fact(buf, ds.parent, (b, v) => write_nullable(b, v, write_dataset_ref))
  write_key(buf, "clock", false)
  write_fact(buf, ds.clock, (b, v) => {
    write_nullable(b, v, write_profile_payload)
  })
  if ds.group_identity is Some(group_identity) {
    write_key(buf, "group_identity", false)
    write_fact(buf, group_identity, (b, v) => {
      write_nullable(b, v, write_profile_payload)
    })
  }
  if ds.samples is Some(samples) {
    write_key(buf, "samples", false)
    write_fact(buf, samples, write_profile_payload)
  }
  write_key(buf, "fields", false)
  write_record_listing(buf, ds.fields, @model.Field::scoped_ref, write_field)
  write_key(buf, "dimensions", false)
  write_record_listing(
    buf,
    ds.dimensions,
    @model.Dimension::scoped_ref,
    write_dimension,
  )
  write_key(buf, "measures", false)
  write_record_listing(
    buf,
    ds.measures,
    @model.Measure::scoped_ref,
    write_measure,
  )
  buf.write_char('}')
}

///|
fn write_relation(buf : StringBuilder, rel : @model.Relation) -> Unit {
  buf.write_char('{')
  write_key(buf, "id", true)
  write_relation_ref(buf, rel.id)
  write_key(buf, "persistent_id", false)
  write_fact(buf, rel.persistent_id, (b, v) => {
    write_nullable(b, v, write_persistent_id)
  })
  write_key(buf, "at", false)
  write_evidence_paths(buf, rel.at)
  write_key(buf, "from", false)
  write_fact(buf, rel.from, write_dataset_ref)
  write_key(buf, "to", false)
  write_fact(buf, rel.to, write_dataset_ref)
  write_key(buf, "from_cardinality", false)
  write_fact(buf, rel.from_cardinality, write_cardinality)
  write_key(buf, "to_cardinality", false)
  write_fact(buf, rel.to_cardinality, write_cardinality)
  write_key(buf, "key", false)
  write_fact(buf, rel.key, write_match_key)
  write_key(buf, "guard", false)
  write_fact(buf, rel.guard_, (b, v) => write_nullable(b, v, write_guard))
  write_key(buf, "from_role", false)
  write_fact(buf, rel.from_role, (b, v) => write_nullable(b, v, write_str))
  write_key(buf, "to_role", false)
  write_fact(buf, rel.to_role, (b, v) => write_nullable(b, v, write_str))
  buf.write_char('}')
}

///|
fn write_link(buf : StringBuilder, link : @model.Link) -> Unit {
  buf.write_char('{')
  write_key(buf, "id", true)
  write_link_ref(buf, link.id)
  write_key(buf, "persistent_id", false)
  write_fact(buf, link.persistent_id, (b, v) => {
    write_nullable(b, v, write_persistent_id)
  })
  write_key(buf, "at", false)
  write_evidence_paths(buf, link.at)
  write_key(buf, "hub", false)
  write_fact(buf, link.hub, write_dataset_ref)
  write_key(buf, "participant", false)
  write_fact(buf, link.participant, write_dataset_ref)
  write_key(buf, "a_relation", false)
  write_fact(buf, link.a_relation, (b, v) => {
    write_nullable(b, v, write_relation_ref)
  })
  write_key(buf, "z_relation", false)
  write_fact(buf, link.z_relation, (b, v) => {
    write_nullable(b, v, write_relation_ref)
  })
  write_key(buf, "direction", false)
  write_fact(buf, link.direction, write_link_direction)
  write_key(buf, "guard", false)
  write_fact(buf, link.guard_, (b, v) => write_nullable(b, v, write_guard))
  buf.write_char('}')
}

///|
fn write_version(buf : StringBuilder, version : @model.Version) -> Unit {
  buf.write_char('{')
  write_key(buf, "major", true)
  buf.write_string(version.major.to_string())
  write_key(buf, "minor", false)
  buf.write_string(version.minor.to_string())
  buf.write_char('}')
}

///|
fn write_source(buf : StringBuilder, source : @model.Source) -> Unit {
  buf.write_char('{')
  write_key(buf, "sha256", true)
  write_str(buf, source.sha256)
  write_key(buf, "profile", false)
  write_str(buf, source.profile)
  write_key(buf, "revision", false)
  write_nullable(buf, source.revision, write_str)
  write_key(buf, "adapter", false)
  write_str(buf, source.adapter)
  buf.write_char('}')
}

///|
/// Encodes a `Snapshot` as deterministic canonical JSON text.
pub fn encode_str(snapshot : @model.Snapshot) -> String {
  let buf = StringBuilder()
  buf.write_char('{')
  write_key(buf, "format", true)
  write_str(buf, snapshot.format)
  write_key(buf, "version", false)
  write_version(buf, snapshot.version)
  write_key(buf, "requires", false)
  write_token_set(buf, snapshot.requires)
  write_key(buf, "source", false)
  write_source(buf, snapshot.source)
  write_key(buf, "datasets", false)
  write_record_listing(
    buf,
    snapshot.datasets,
    @model.Dataset::scoped_ref,
    write_dataset,
  )
  write_key(buf, "relations", false)
  write_record_listing(
    buf,
    snapshot.relations,
    @model.Relation::scoped_ref,
    write_relation,
  )
  write_key(buf, "links", false)
  write_record_listing(buf, snapshot.links, @model.Link::scoped_ref, write_link)
  buf.write_char('}')
  buf.to_string()
}

///|
/// Encodes a `Snapshot` as deterministic UTF-8 JSON bytes.
pub fn encode_utf8(snapshot : @model.Snapshot) -> Bytes {
  @utf8.encode(encode_str(snapshot))
}

///|
/// Encodes a `ValidatedSnapshot` as deterministic canonical JSON text.
pub fn encode_validated_str(snapshot : @validation.ValidatedSnapshot) -> String {
  encode_str(snapshot.as_snapshot())
}

///|
/// Encodes a `ValidatedSnapshot` as deterministic UTF-8 JSON bytes.
pub fn encode_validated_utf8(snapshot : @validation.ValidatedSnapshot) -> Bytes {
  encode_utf8(snapshot.as_snapshot())
}
