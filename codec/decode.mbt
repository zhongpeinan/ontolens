///|
/// Result of decoding (and optionally validating) a Model IR snapshot.
#derive(Eq, Debug)
pub enum DecodeOutcome[T] {
  Decoded(T)
  Failed(ReadOnlyArray[@diagnostic.Diagnostic])
}

///|
/// Returns `true` when decoding succeeded.
pub fn[T] DecodeOutcome::is_ok(self : DecodeOutcome[T]) -> Bool {
  self is Decoded(_)
}

///|
/// Returns the decoded value if successful, or `None` otherwise.
pub fn[T] DecodeOutcome::value(self : DecodeOutcome[T]) -> T? {
  match self {
    Decoded(v) => Some(v)
    Failed(_) => None
  }
}

///|
/// Returns diagnostics produced on failure (empty when `Decoded`).
pub fn[T] DecodeOutcome::diagnostics(
  self : DecodeOutcome[T],
) -> ReadOnlyArray[@diagnostic.Diagnostic] {
  match self {
    Decoded(_) => ReadOnlyArray::from_array([])
    Failed(diags) => diags
  }
}

///|
priv suberror DecodeFail {
  FailDiag(@diagnostic.Diagnostic)
  FailHeader(ReadOnlyArray[@diagnostic.Diagnostic])
}

///|
fn fail_decode(
  code~ : String,
  path~ : @model.JsonPointer,
  message~ : String,
) -> DecodeFail {
  FailDiag(
    @diagnostic.Diagnostic::error(
      stage=@diagnostic.Stage::Decode,
      code~,
      path~,
      message~,
    ),
  )
}

///|
fn[T] lift_model(
  f : () -> T raise @model.ModelError,
  path~ : @model.JsonPointer,
  code~ : String = "invalid_value",
) -> T raise DecodeFail {
  f() catch {
    err => {
      let actual_code = match err {
        InvalidJsonPointer(..) => "invalid_json_pointer"
        EmptyEvidencePaths => "empty_evidence_paths"
        InvalidSha256(..) => "invalid_sha256"
        InvalidVersion(..) => "invalid_version"
        EmptyMatchInputs(..) => "invalid_arity"
        EmptyGuardInputs(..) => "invalid_arity"
        EmptyIdentifier(..) | EmptyToken(..) => "empty_value"
        DuplicateKey(..) => "duplicate_json_key"
        LossyNumber(..) => "lossy_number"
      }
      let final_code = if code == "invalid_value" { actual_code } else { code }
      raise fail_decode(code=final_code, path~, message=repr(err))
    }
  }
}

///|
fn expect_object(
  json : Json,
  path : @model.JsonPointer,
) -> Map[String, Json] raise DecodeFail {
  match json {
    Object(map) => map
    _ =>
      raise fail_decode(code="invalid_type", path~, message="expected object")
  }
}

///|
fn expect_array(
  json : Json,
  path : @model.JsonPointer,
) -> Array[Json] raise DecodeFail {
  match json {
    Array(items) => items
    _ => raise fail_decode(code="invalid_type", path~, message="expected array")
  }
}

///|
fn expect_string(
  json : Json,
  path : @model.JsonPointer,
) -> String raise DecodeFail {
  match json {
    String(s) => s
    _ =>
      raise fail_decode(code="invalid_type", path~, message="expected string")
  }
}

///|
fn expect_bool(json : Json, path : @model.JsonPointer) -> Bool raise DecodeFail {
  match json {
    True => true
    False => false
    _ =>
      raise fail_decode(code="invalid_type", path~, message="expected boolean")
  }
}

///|
fn require_field(
  obj : Map[String, Json],
  key : String,
  obj_path : @model.JsonPointer,
) -> (Json, @model.JsonPointer) raise DecodeFail {
  let field_path = @diagnostic.pointer_child(obj_path, key)
  match obj.get(key) {
    Some(v) => (v, field_path)
    None =>
      raise fail_decode(
        code="missing_field",
        path=field_path,
        message="missing required field: " + key,
      )
  }
}

///|
fn forbid_field(
  obj : Map[String, Json],
  key : String,
  obj_path : @model.JsonPointer,
  message : String,
) -> Unit raise DecodeFail {
  if obj.contains(key) {
    raise fail_decode(
      code="invalid_field",
      path=@diagnostic.pointer_child(obj_path, key),
      message~,
    )
  }
}

///|
fn is_pure_integer_repr(repr : String) -> Bool {
  if repr.is_empty() {
    return false
  }
  let mut idx = 0
  for c in repr {
    if idx == 0 && c == '-' {
      if repr.length() == 1 {
        return false
      }
    } else if c < '0' || c > '9' {
      return false
    }
    idx = idx + 1
  }
  true
}

///|
fn decode_version_component(
  json : Json,
  path : @model.JsonPointer,
) -> Int32 raise DecodeFail {
  match json {
    Number(n, repr~) => {
      lift_model(() => @model.validate_lossless_number(n, repr?), path~)
      if n != n.floor() {
        raise fail_decode(
          code="lossy_number",
          path~,
          message="version component must be an integer",
        )
      }
      if n < 0.0 {
        raise FailDiag(
          @diagnostic.Diagnostic::error(
            stage=@diagnostic.Stage::Version,
            code="invalid_version",
            path~,
            message="version component must be non-negative",
          ),
        )
      }
      if n > 2147483647.0 {
        raise fail_decode(
          code="lossy_number",
          path~,
          message="version component exceeds Int32 range",
        )
      }
      n.to_int()
    }
    _ =>
      raise fail_decode(
        code="invalid_type",
        path~,
        message="expected integer version component",
      )
  }
}

///|
fn decode_json_value(
  json : Json,
  path : @model.JsonPointer,
) -> @model.JsonValue raise DecodeFail {
  match json {
    Null => @model.JsonValue::null()
    True => @model.JsonValue::boolean(true)
    False => @model.JsonValue::boolean(false)
    Number(n, repr~) =>
      lift_model(() => @model.JsonValue::number(n, repr?), path~)
    String(s) => @model.JsonValue::string(s)
    Array(items) => {
      let out : Array[@model.JsonValue] = []
      for i, item in items {
        out.push(decode_json_value(item, @diagnostic.pointer_index(path, i)))
      }
      @model.JsonValue::array(out)
    }
    Object(entries) => {
      let pairs : Array[(String, @model.JsonValue)] = []
      for k, v in entries {
        pairs.push(
          (k, decode_json_value(v, @diagnostic.pointer_child(path, k))),
        )
      }
      lift_model(() => @model.JsonValue::object(pairs), path~)
    }
  }
}

///|
fn decode_profile_payload(
  json : Json,
  path : @model.JsonPointer,
) -> @model.ProfilePayload raise DecodeFail {
  let obj = expect_object(json, path)
  let (prof_json, prof_path) = require_field(obj, "profile", path)
  let profile = expect_string(prof_json, prof_path)
  let (raw_json, raw_path) = require_field(obj, "raw", path)
  let raw = decode_json_value(raw_json, raw_path)
  lift_model(() => @model.ProfilePayload::new(profile~, raw~), path=prof_path)
}

///|
fn decode_token_set(
  json : Json,
  path : @model.JsonPointer,
) -> @model.TokenSet raise DecodeFail {
  let items = expect_array(json, path)
  let tokens : Array[String] = []
  for i, item in items {
    tokens.push(expect_string(item, @diagnostic.pointer_index(path, i)))
  }
  lift_model(() => @model.TokenSet::new(tokens), path~)
}

///|
fn decode_evidence_paths(
  json : Json,
  path : @model.JsonPointer,
) -> @model.EvidencePaths raise DecodeFail {
  let items = expect_array(json, path)
  if items.is_empty() {
    raise fail_decode(
      code="empty_evidence_paths",
      path~,
      message="evidence path array must be non-empty",
    )
  }
  let ptrs : Array[@model.JsonPointer] = []
  for i, item in items {
    let item_path = @diagnostic.pointer_index(path, i)
    let raw = expect_string(item, item_path)
    ptrs.push(lift_model(() => @model.JsonPointer::parse(raw), path=item_path))
  }
  lift_model(() => @model.EvidencePaths::new(ptrs), path~)
}

///|
fn decode_reason(
  json : Json,
  path : @model.JsonPointer,
) -> @model.UnavailableReason raise DecodeFail {
  let raw = expect_string(json, path)
  match raw {
    "omitted" => @model.UnavailableReason::Omitted
    "unsupported" => @model.UnavailableReason::Unsupported
    "redacted" => @model.UnavailableReason::Redacted
    _ =>
      raise fail_decode(
        code="invalid_enum",
        path~,
        message="unknown unavailable reason: " + raw,
      )
  }
}

///|
fn decode_ref_tuple(
  json : Json,
  expected_kind : String,
  expected_len : Int32,
  path : @model.JsonPointer,
) -> Array[String] raise DecodeFail {
  let items = expect_array(json, path)
  if items.length() != expected_len {
    raise fail_decode(
      code="invalid_arity",
      path~,
      message="expected " +
        expected_len.to_string() +
        " tuple elements for " +
        expected_kind +
        " reference",
    )
  }
  let out : Array[String] = []
  for i, item in items {
    out.push(expect_string(item, @diagnostic.pointer_index(path, i)))
  }
  if out[0] != expected_kind {
    raise fail_decode(
      code="invalid_ref_kind",
      path=@diagnostic.pointer_index(path, 0),
      message="expected reference kind '" +
        expected_kind +
        "', got '" +
        out[0] +
        "'",
    )
  }
  out
}

///|
fn decode_dataset_ref(
  json : Json,
  path : @model.JsonPointer,
) -> @model.DatasetRef raise DecodeFail {
  let parts = decode_ref_tuple(json, "dataset", 2, path)
  lift_model(
    () => @model.DatasetRef::new(parts[1]),
    path=@diagnostic.pointer_index(path, 1),
  )
}

///|
fn decode_field_ref(
  json : Json,
  path : @model.JsonPointer,
) -> @model.FieldRef raise DecodeFail {
  let parts = decode_ref_tuple(json, "field", 3, path)
  lift_model(
    () => @model.FieldRef::new(dataset_id=parts[1], local_id=parts[2]),
    path~,
  )
}

///|
fn decode_dimension_ref(
  json : Json,
  path : @model.JsonPointer,
) -> @model.DimensionRef raise DecodeFail {
  let parts = decode_ref_tuple(json, "dimension", 3, path)
  lift_model(
    () => @model.DimensionRef::new(dataset_id=parts[1], local_id=parts[2]),
    path~,
  )
}

///|
fn decode_measure_ref(
  json : Json,
  path : @model.JsonPointer,
) -> @model.MeasureRef raise DecodeFail {
  let parts = decode_ref_tuple(json, "measure", 3, path)
  lift_model(
    () => @model.MeasureRef::new(dataset_id=parts[1], local_id=parts[2]),
    path~,
  )
}

///|
fn decode_relation_ref(
  json : Json,
  path : @model.JsonPointer,
) -> @model.RelationRef raise DecodeFail {
  let parts = decode_ref_tuple(json, "relation", 2, path)
  lift_model(
    () => @model.RelationRef::new(parts[1]),
    path=@diagnostic.pointer_index(path, 1),
  )
}

///|
fn decode_link_ref(
  json : Json,
  path : @model.JsonPointer,
) -> @model.LinkRef raise DecodeFail {
  let parts = decode_ref_tuple(json, "link", 2, path)
  lift_model(
    () => @model.LinkRef::new(parts[1]),
    path=@diagnostic.pointer_index(path, 1),
  )
}

///|
fn decode_persistent_id(
  json : Json,
  path : @model.JsonPointer,
) -> @model.PersistentId raise DecodeFail {
  let obj = expect_object(json, path)
  let (ns_json, ns_path) = require_field(obj, "namespace", path)
  let namespace_ = expect_string(ns_json, ns_path)
  let (tok_json, tok_path) = require_field(obj, "token", path)
  let token = expect_string(tok_json, tok_path)
  lift_model(() => @model.PersistentId::new(namespace_~, token~), path~)
}

///|
fn[T] decode_nullable(
  json : Json,
  path : @model.JsonPointer,
  decode_inner : (Json, @model.JsonPointer) -> T raise DecodeFail,
) -> T? raise DecodeFail {
  match json {
    Null => None
    other => Some(decode_inner(other, path))
  }
}

///|
fn[T] decode_optional_fact(
  obj : Map[String, Json],
  key : String,
  path : @model.JsonPointer,
  decode_value : (Json, @model.JsonPointer) -> T raise DecodeFail,
) -> @model.Fact[T]? raise DecodeFail {
  match obj.get(key) {
    Some(json) =>
      Some(
        decode_fact(json, @diagnostic.pointer_child(path, key), decode_value),
      )
    None => None
  }
}

///|
fn decode_origins(
  json : Json,
  path : @model.JsonPointer,
) -> @sorted_map.SortedMap[@model.JsonPointer, @model.EvidencePaths] raise DecodeFail {
  let obj = expect_object(json, path)
  let mut map = @sorted_map.SortedMap::empty()
  for k, v in obj {
    let val_path = @diagnostic.pointer_child(path, k)
    let rel_ptr = lift_model(() => @model.JsonPointer::parse(k), path=val_path)
    let ev_paths = decode_evidence_paths(v, val_path)
    map = map.insert(rel_ptr, ev_paths)
  }
  map
}

///|
fn[T] decode_fact(
  json : Json,
  path : @model.JsonPointer,
  decode_value : (Json, @model.JsonPointer) -> T raise DecodeFail,
) -> @model.Fact[T] raise DecodeFail {
  let obj = expect_object(json, path)
  let (state_json, state_path) = require_field(obj, "state", path)
  let state = expect_string(state_json, state_path)
  let (at_json, at_path) = require_field(obj, "at", path)
  let at = decode_evidence_paths(at_json, at_path)
  match state {
    "known" => {
      forbid_field(obj, "reason", path, "known fact must not include 'reason'")
      let (val_json, val_path) = require_field(obj, "value", path)
      let value = decode_value(val_json, val_path)
      let origins = match obj.get("origins") {
        None => @sorted_map.SortedMap::empty()
        Some(o_json) =>
          decode_origins(o_json, @diagnostic.pointer_child(path, "origins"))
      }
      @model.Fact::known(value, at~, origins~)
    }
    "unavailable" => {
      forbid_field(
        obj, "value", path, "unavailable fact must not include 'value'",
      )
      forbid_field(
        obj, "origins", path, "unavailable fact must not include 'origins'",
      )
      let (reason_json, reason_path) = require_field(obj, "reason", path)
      let reason = decode_reason(reason_json, reason_path)
      @model.Fact::unavailable(reason, at~)
    }
    _ =>
      raise fail_decode(
        code="invalid_enum",
        path=state_path,
        message="unknown fact state: " + state,
      )
  }
}

///|
fn[T] decode_listing(
  json : Json,
  path : @model.JsonPointer,
  decode_item : (Json, @model.JsonPointer) -> T raise DecodeFail,
) -> @model.Listing[T] raise DecodeFail {
  let obj = expect_object(json, path)
  let (cov_json, cov_path) = require_field(obj, "coverage", path)
  let coverage = expect_string(cov_json, cov_path)
  let (at_json, at_path) = require_field(obj, "at", path)
  let at = decode_evidence_paths(at_json, at_path)
  let (items_json, items_path) = require_field(obj, "items", path)
  let raw_items = expect_array(items_json, items_path)
  match coverage {
    "complete" => {
      forbid_field(
        obj, "reason", path, "complete listing must not include 'reason'",
      )
      let items : Array[T] = []
      for i, item in raw_items {
        items.push(decode_item(item, @diagnostic.pointer_index(items_path, i)))
      }
      @model.Listing::complete(items, at~)
    }
    "partial" => {
      let (reason_json, reason_path) = require_field(obj, "reason", path)
      let reason = decode_reason(reason_json, reason_path)
      let items : Array[T] = []
      for i, item in raw_items {
        items.push(decode_item(item, @diagnostic.pointer_index(items_path, i)))
      }
      @model.Listing::partial(items, reason~, at~)
    }
    "unavailable" => {
      let (reason_json, reason_path) = require_field(obj, "reason", path)
      let reason = decode_reason(reason_json, reason_path)
      if !raw_items.is_empty() {
        raise fail_decode(
          code="invalid_field",
          path=items_path,
          message="unavailable listing must have empty 'items'",
        )
      }
      @model.Listing::unavailable(reason~, at~)
    }
    _ =>
      raise fail_decode(
        code="invalid_enum",
        path=cov_path,
        message="unknown listing coverage: " + coverage,
      )
  }
}

///|
fn decode_type_descriptor(
  json : Json,
  path : @model.JsonPointer,
) -> @model.TypeDescriptor raise DecodeFail {
  match json {
    String(name) =>
      lift_model(() => @model.TypeDescriptor::nominal(name), path~)
    Object(_) =>
      @model.TypeDescriptor::structured(decode_profile_payload(json, path))
    _ =>
      raise fail_decode(
        code="invalid_type",
        path~,
        message="expected nominal type string or structured profile descriptor",
      )
  }
}

///|
fn decode_typed_literal(
  json : Json,
  path : @model.JsonPointer,
) -> @model.TypedLiteral raise DecodeFail {
  let obj = expect_object(json, path)
  let (kind_json, kind_path) = require_field(obj, "kind", path)
  let kind = expect_string(kind_json, kind_path)
  match kind {
    "null" => @model.TypedLiteral::null()
    "bool" => {
      let (v_json, v_path) = require_field(obj, "value", path)
      @model.TypedLiteral::boolean(expect_bool(v_json, v_path))
    }
    "int" => {
      let (v_json, v_path) = require_field(obj, "value", path)
      let s = expect_string(v_json, v_path)
      if !is_pure_integer_repr(s) {
        raise fail_decode(
          code="lossy_number",
          path=v_path,
          message="invalid int64 decimal string: " + s,
        )
      }
      let parsed = @string.parse_int64(s, radix=10) catch {
        _ =>
          raise fail_decode(
            code="lossy_number",
            path=v_path,
            message="int64 literal out of range: " + s,
          )
      }
      @model.TypedLiteral::int(parsed)
    }
    "number" => {
      let (v_json, v_path) = require_field(obj, "value", path)
      match v_json {
        Number(n, repr~) =>
          lift_model(() => @model.TypedLiteral::number(n, repr?), path=v_path)
        _ =>
          raise fail_decode(
            code="invalid_type",
            path=v_path,
            message="expected JSON number",
          )
      }
    }
    "string" => {
      let (v_json, v_path) = require_field(obj, "value", path)
      @model.TypedLiteral::string(expect_string(v_json, v_path))
    }
    "array" => {
      let (items_json, items_path) = require_field(obj, "items", path)
      let raw_items = expect_array(items_json, items_path)
      let out : Array[@model.TypedLiteral] = []
      for i, item in raw_items {
        out.push(
          decode_typed_literal(item, @diagnostic.pointer_index(items_path, i)),
        )
      }
      @model.TypedLiteral::array(out)
    }
    "profile" =>
      @model.TypedLiteral::profile(decode_profile_payload(json, path))
    _ =>
      raise fail_decode(
        code="invalid_enum",
        path=kind_path,
        message="unknown typed literal kind: " + kind,
      )
  }
}

///|
fn decode_cardinality(
  json : Json,
  path : @model.JsonPointer,
) -> @model.Cardinality raise DecodeFail {
  match json {
    String(tag) =>
      match tag {
        "zero_or_one" => @model.Cardinality::ZeroOrOne
        "one" => @model.Cardinality::One
        "zero_or_more" => @model.Cardinality::ZeroOrMore
        "one_or_more" => @model.Cardinality::OneOrMore
        _ =>
          raise fail_decode(
            code="invalid_enum",
            path~,
            message="unknown cardinality: " + tag,
          )
      }
    Object(_) => @model.Cardinality::Opaque(decode_profile_payload(json, path))
    _ =>
      raise fail_decode(
        code="invalid_type",
        path~,
        message="expected cardinality tag or opaque profile payload",
      )
  }
}

///|
fn decode_link_direction(
  json : Json,
  path : @model.JsonPointer,
) -> @model.LinkDirection raise DecodeFail {
  match json {
    String(tag) =>
      match tag {
        "undirected" => @model.LinkDirection::Undirected
        "a_to_z" => @model.LinkDirection::AToZ
        "z_to_a" => @model.LinkDirection::ZToA
        "bidirectional" => @model.LinkDirection::Bidirectional
        _ =>
          raise fail_decode(
            code="invalid_enum",
            path~,
            message="unknown link direction: " + tag,
          )
      }
    Object(_) =>
      @model.LinkDirection::Opaque(decode_profile_payload(json, path))
    _ =>
      raise fail_decode(
        code="invalid_type",
        path~,
        message="expected link direction tag or opaque profile payload",
      )
  }
}

///|
fn decode_guard(
  json : Json,
  path : @model.JsonPointer,
) -> @model.Guard raise DecodeFail {
  let obj = expect_object(json, path)
  let (op_json, op_path) = require_field(obj, "op", path)
  let op = expect_string(op_json, op_path)
  match op {
    "comparison" => {
      let (operand_json, operand_path) = require_field(obj, "operand", path)
      let operand = decode_field_ref(operand_json, operand_path)
      let (operator_json, operator_path) = require_field(obj, "operator", path)
      let operator = expect_string(operator_json, operator_path)
      let (input_json, input_path) = require_field(obj, "input", path)
      let input = decode_typed_literal(input_json, input_path)
      lift_model(
        () => @model.Guard::comparison(operand~, operator~, input~),
        path=operator_path,
      )
    }
    "all" | "any" => {
      let (inputs_json, inputs_path) = require_field(obj, "inputs", path)
      let raw_inputs = expect_array(inputs_json, inputs_path)
      if raw_inputs.is_empty() {
        raise fail_decode(
          code="invalid_arity",
          path=inputs_path,
          message="guard '" + op + "' requires at least one operand",
        )
      }
      let out : Array[@model.Guard] = []
      for i, item in raw_inputs {
        out.push(decode_guard(item, @diagnostic.pointer_index(inputs_path, i)))
      }
      lift_model(
        () => {
          if op == "all" {
            @model.Guard::all(out)
          } else {
            @model.Guard::any(out)
          }
        },
        path=inputs_path,
      )
    }
    "opaque" => @model.Guard::opaque_(decode_profile_payload(json, path))
    _ =>
      raise fail_decode(
        code="unknown_operator",
        path=op_path,
        message="unknown guard operator: " + op,
      )
  }
}

///|
fn decode_match_key(
  json : Json,
  path : @model.JsonPointer,
) -> @model.MatchKey raise DecodeFail {
  let obj = expect_object(json, path)
  let (op_json, op_path) = require_field(obj, "op", path)
  let op = expect_string(op_json, op_path)
  match op {
    "eq" => {
      let (from_json, from_path) = require_field(obj, "from", path)
      let from = decode_field_ref(from_json, from_path)
      let (to_json, to_path) = require_field(obj, "to", path)
      let to = decode_field_ref(to_json, to_path)
      @model.MatchKey::eq(from~, to~)
    }
    "and" | "or" => {
      let (inputs_json, inputs_path) = require_field(obj, "inputs", path)
      let raw_inputs = expect_array(inputs_json, inputs_path)
      if raw_inputs.is_empty() {
        raise fail_decode(
          code="invalid_arity",
          path=inputs_path,
          message="match key '" + op + "' requires at least one operand",
        )
      }
      let out : Array[@model.MatchKey] = []
      for i, item in raw_inputs {
        out.push(
          decode_match_key(item, @diagnostic.pointer_index(inputs_path, i)),
        )
      }
      lift_model(
        () => {
          if op == "and" {
            @model.MatchKey::and_(out)
          } else {
            @model.MatchKey::or_(out)
          }
        },
        path=inputs_path,
      )
    }
    "prefer" => {
      let (inputs_json, inputs_path) = require_field(obj, "inputs", path)
      let raw_inputs = expect_array(inputs_json, inputs_path)
      if raw_inputs.length() != 2 {
        raise fail_decode(
          code="invalid_arity",
          path=inputs_path,
          message="match key 'prefer' requires exactly 2 operands, got " +
            raw_inputs.length().to_string(),
        )
      }
      let primary = decode_match_key(
        raw_inputs[0],
        @diagnostic.pointer_index(inputs_path, 0),
      )
      let fallback = decode_match_key(
        raw_inputs[1],
        @diagnostic.pointer_index(inputs_path, 1),
      )
      @model.MatchKey::prefer(primary~, fallback~)
    }
    "opaque" => @model.MatchKey::opaque_(decode_profile_payload(json, path))
    _ =>
      raise fail_decode(
        code="unknown_operator",
        path=op_path,
        message="unknown match key operator: " + op,
      )
  }
}

///|
fn decode_field(
  json : Json,
  path : @model.JsonPointer,
) -> @model.Field raise DecodeFail {
  let obj = expect_object(json, path)
  let (id_j, id_p) = require_field(obj, "id", path)
  let id = decode_field_ref(id_j, id_p)
  let (pid_j, pid_p) = require_field(obj, "persistent_id", path)
  let persistent_id = decode_fact(pid_j, pid_p, (j, p) => {
    decode_nullable(j, p, decode_persistent_id)
  })
  let (at_j, at_p) = require_field(obj, "at", path)
  let at = decode_evidence_paths(at_j, at_p)
  let (col_j, col_p) = require_field(obj, "physical_column", path)
  let physical_column = decode_fact(col_j, col_p, (j, p) => {
    decode_nullable(j, p, expect_string)
  })
  let (lt_j, lt_p) = require_field(obj, "logical_type", path)
  let logical_type = decode_fact(lt_j, lt_p, decode_type_descriptor)
  let (st_j, st_p) = require_field(obj, "storage_type", path)
  let storage_type = decode_fact(st_j, st_p, (j, p) => {
    decode_nullable(j, p, decode_type_descriptor)
  })
  let (null_j, null_p) = require_field(obj, "nullable", path)
  let nullable = decode_fact(null_j, null_p, expect_bool)
  let (unit_j, unit_p) = require_field(obj, "unit", path)
  let unit = decode_fact(unit_j, unit_p, (j, p) => {
    decode_nullable(j, p, expect_string)
  })
  let (roles_j, roles_p) = require_field(obj, "declared_roles", path)
  let declared_roles = decode_fact(roles_j, roles_p, decode_token_set)
  let key = decode_optional_fact(obj, "key", path, expect_bool)
  let time = decode_optional_fact(obj, "time", path, (j, p) => {
    decode_nullable(j, p, decode_profile_payload)
  })
  @model.Field::new(
    id~,
    persistent_id~,
    at~,
    physical_column~,
    logical_type~,
    storage_type~,
    nullable~,
    unit~,
    declared_roles~,
    key?,
    time?,
  )
}

///|
fn decode_dimension(
  json : Json,
  path : @model.JsonPointer,
) -> @model.Dimension raise DecodeFail {
  let obj = expect_object(json, path)
  let (id_j, id_p) = require_field(obj, "id", path)
  let id = decode_dimension_ref(id_j, id_p)
  let (pid_j, pid_p) = require_field(obj, "persistent_id", path)
  let persistent_id = decode_fact(pid_j, pid_p, (j, p) => {
    decode_nullable(j, p, decode_persistent_id)
  })
  let (at_j, at_p) = require_field(obj, "at", path)
  let at = decode_evidence_paths(at_j, at_p)
  let (sym_j, sym_p) = require_field(obj, "symbol", path)
  let symbol = decode_fact(sym_j, sym_p, expect_string)
  let (sf_j, sf_p) = require_field(obj, "source_field", path)
  let source_field = decode_fact(sf_j, sf_p, (j, p) => {
    decode_nullable(j, p, decode_field_ref)
  })
  let (ot_j, ot_p) = require_field(obj, "output_type", path)
  let output_type = decode_fact(ot_j, ot_p, decode_type_descriptor)
  let (grp_j, grp_p) = require_field(obj, "groupable", path)
  let groupable = decode_fact(grp_j, grp_p, expect_bool)
  let (flt_j, flt_p) = require_field(obj, "filterable", path)
  let filterable = decode_fact(flt_j, flt_p, expect_bool)
  let computed = decode_optional_fact(obj, "computed", path, expect_bool)
  let (prj_j, prj_p) = require_field(obj, "projectable", path)
  let projectable = decode_fact(prj_j, prj_p, expect_bool)
  let (ops_j, ops_p) = require_field(obj, "operators", path)
  let operators = decode_fact(ops_j, ops_p, decode_token_set)
  let (utc_j, utc_p) = require_field(obj, "utc_bucket", path)
  let utc_bucket = decode_fact(utc_j, utc_p, (j, p) => {
    decode_nullable(j, p, expect_string)
  })
  @model.Dimension::new(
    id~,
    persistent_id~,
    at~,
    symbol~,
    source_field~,
    output_type~,
    groupable~,
    filterable~,
    projectable~,
    operators~,
    utc_bucket~,
    computed?,
  )
}

///|
fn decode_measure(
  json : Json,
  path : @model.JsonPointer,
) -> @model.Measure raise DecodeFail {
  let obj = expect_object(json, path)
  let (id_j, id_p) = require_field(obj, "id", path)
  let id = decode_measure_ref(id_j, id_p)
  let (pid_j, pid_p) = require_field(obj, "persistent_id", path)
  let persistent_id = decode_fact(pid_j, pid_p, (j, p) => {
    decode_nullable(j, p, decode_persistent_id)
  })
  let (at_j, at_p) = require_field(obj, "at", path)
  let at = decode_evidence_paths(at_j, at_p)
  let (sym_j, sym_p) = require_field(obj, "symbol", path)
  let symbol = decode_fact(sym_j, sym_p, expect_string)
  let (anc_j, anc_p) = require_field(obj, "anchor", path)
  let anchor = decode_fact(anc_j, anc_p, (j, p) => {
    decode_nullable(j, p, decode_field_ref)
  })
  let (agg_j, agg_p) = require_field(obj, "aggregation", path)
  let aggregation = decode_fact(agg_j, agg_p, expect_string)
  let (smp_j, smp_p) = require_field(obj, "sampling", path)
  let sampling = decode_fact(smp_j, smp_p, (j, p) => {
    decode_nullable(j, p, decode_profile_payload)
  })
  let (stat_j, stat_p) = require_field(obj, "statistics", path)
  let statistics = decode_fact(stat_j, stat_p, (j, p) => {
    decode_nullable(j, p, decode_profile_payload)
  })
  @model.Measure::new(
    id~,
    persistent_id~,
    at~,
    symbol~,
    anchor~,
    aggregation~,
    sampling~,
    statistics~,
  )
}

///|
fn decode_subject_binding(
  json : Json,
  path : @model.JsonPointer,
) -> @model.SubjectBinding raise DecodeFail {
  let obj = expect_object(json, path)
  let (ent_j, ent_p) = require_field(obj, "entity", path)
  let entity = expect_string(ent_j, ent_p)
  let (fld_j, fld_p) = require_field(obj, "field", path)
  let field = decode_nullable(fld_j, fld_p, decode_field_ref)
  lift_model(
    () => {
      match field {
        Some(f) => @model.SubjectBinding::new(entity~, field=f)
        None => @model.SubjectBinding::new(entity~)
      }
    },
    path=ent_p,
  )
}

///|
fn decode_dataset(
  json : Json,
  path : @model.JsonPointer,
) -> @model.Dataset raise DecodeFail {
  let obj = expect_object(json, path)
  let (id_j, id_p) = require_field(obj, "id", path)
  let id = decode_dataset_ref(id_j, id_p)
  let (pid_j, pid_p) = require_field(obj, "persistent_id", path)
  let persistent_id = decode_fact(pid_j, pid_p, (j, p) => {
    decode_nullable(j, p, decode_persistent_id)
  })
  let (at_j, at_p) = require_field(obj, "at", path)
  let at = decode_evidence_paths(at_j, at_p)
  let (sym_j, sym_p) = require_field(obj, "symbol", path)
  let symbol = decode_fact(sym_j, sym_p, expect_string)
  let (kind_j, kind_p) = require_field(obj, "kind", path)
  let kind = decode_fact(kind_j, kind_p, expect_string)
  let (src_j, src_p) = require_field(obj, "source", path)
  let source = decode_fact(src_j, src_p, (j, p) => {
    decode_nullable(j, p, expect_string)
  })
  let (subj_j, subj_p) = require_field(obj, "subjects", path)
  let subjects = decode_fact(subj_j, subj_p, (j, p) => {
    let items = expect_array(j, p)
    let out : Array[@model.SubjectBinding] = []
    for i, item in items {
      out.push(decode_subject_binding(item, @diagnostic.pointer_index(p, i)))
    }
    ReadOnlyArray::from_array(out)
  })
  let (grain_j, grain_p) = require_field(obj, "grain", path)
  let grain = decode_fact(grain_j, grain_p, (j, p) => {
    let items = expect_array(j, p)
    let out : Array[@model.FieldRef] = []
    for i, item in items {
      out.push(decode_field_ref(item, @diagnostic.pointer_index(p, i)))
    }
    ReadOnlyArray::from_array(out)
  })
  let (scope_j, scope_p) = require_field(obj, "scope", path)
  let scope = decode_fact(scope_j, scope_p, (j, p) => {
    decode_nullable(j, p, decode_profile_payload)
  })
  let (par_j, par_p) = require_field(obj, "parent", path)
  let parent = decode_fact(par_j, par_p, (j, p) => {
    decode_nullable(j, p, decode_dataset_ref)
  })
  let (clk_j, clk_p) = require_field(obj, "clock", path)
  let clock = decode_fact(clk_j, clk_p, (j, p) => {
    decode_nullable(j, p, decode_profile_payload)
  })
  let group_identity = decode_optional_fact(obj, "group_identity", path, (j, p) => {
    decode_nullable(j, p, decode_profile_payload)
  })
  let samples = decode_optional_fact(
    obj, "samples", path, decode_profile_payload,
  )
  let (fields_j, fields_p) = require_field(obj, "fields", path)
  let fields = decode_listing(fields_j, fields_p, decode_field)
  let (dims_j, dims_p) = require_field(obj, "dimensions", path)
  let dimensions = decode_listing(dims_j, dims_p, decode_dimension)
  let (meas_j, meas_p) = require_field(obj, "measures", path)
  let measures = decode_listing(meas_j, meas_p, decode_measure)
  @model.Dataset::new(
    id~,
    persistent_id~,
    at~,
    symbol~,
    kind~,
    source~,
    subjects~,
    grain~,
    scope~,
    parent~,
    clock~,
    fields~,
    dimensions~,
    measures~,
    group_identity?,
    samples?,
  )
}

///|
fn decode_relation(
  json : Json,
  path : @model.JsonPointer,
) -> @model.Relation raise DecodeFail {
  let obj = expect_object(json, path)
  let (id_j, id_p) = require_field(obj, "id", path)
  let id = decode_relation_ref(id_j, id_p)
  let (pid_j, pid_p) = require_field(obj, "persistent_id", path)
  let persistent_id = decode_fact(pid_j, pid_p, (j, p) => {
    decode_nullable(j, p, decode_persistent_id)
  })
  let (at_j, at_p) = require_field(obj, "at", path)
  let at = decode_evidence_paths(at_j, at_p)
  let (from_j, from_p) = require_field(obj, "from", path)
  let from = decode_fact(from_j, from_p, decode_dataset_ref)
  let (to_j, to_p) = require_field(obj, "to", path)
  let to = decode_fact(to_j, to_p, decode_dataset_ref)
  let (fc_j, fc_p) = require_field(obj, "from_cardinality", path)
  let from_cardinality = decode_fact(fc_j, fc_p, decode_cardinality)
  let (tc_j, tc_p) = require_field(obj, "to_cardinality", path)
  let to_cardinality = decode_fact(tc_j, tc_p, decode_cardinality)
  let (key_j, key_p) = require_field(obj, "key", path)
  let key = decode_fact(key_j, key_p, decode_match_key)
  let (guard_j, guard_p) = require_field(obj, "guard", path)
  let guard_ = decode_fact(guard_j, guard_p, (j, p) => {
    decode_nullable(j, p, decode_guard)
  })
  let (fr_j, fr_p) = require_field(obj, "from_role", path)
  let from_role = decode_fact(fr_j, fr_p, (j, p) => {
    decode_nullable(j, p, expect_string)
  })
  let (tr_j, tr_p) = require_field(obj, "to_role", path)
  let to_role = decode_fact(tr_j, tr_p, (j, p) => {
    decode_nullable(j, p, expect_string)
  })
  @model.Relation::new(
    id~,
    persistent_id~,
    at~,
    from~,
    to~,
    from_cardinality~,
    to_cardinality~,
    key~,
    guard_~,
    from_role~,
    to_role~,
  )
}

///|
fn decode_link(
  json : Json,
  path : @model.JsonPointer,
) -> @model.Link raise DecodeFail {
  let obj = expect_object(json, path)
  let (id_j, id_p) = require_field(obj, "id", path)
  let id = decode_link_ref(id_j, id_p)
  let (pid_j, pid_p) = require_field(obj, "persistent_id", path)
  let persistent_id = decode_fact(pid_j, pid_p, (j, p) => {
    decode_nullable(j, p, decode_persistent_id)
  })
  let (at_j, at_p) = require_field(obj, "at", path)
  let at = decode_evidence_paths(at_j, at_p)
  let (hub_j, hub_p) = require_field(obj, "hub", path)
  let hub = decode_fact(hub_j, hub_p, decode_dataset_ref)
  let (part_j, part_p) = require_field(obj, "participant", path)
  let participant = decode_fact(part_j, part_p, decode_dataset_ref)
  let (ar_j, ar_p) = require_field(obj, "a_relation", path)
  let a_relation = decode_fact(ar_j, ar_p, (j, p) => {
    decode_nullable(j, p, decode_relation_ref)
  })
  let (zr_j, zr_p) = require_field(obj, "z_relation", path)
  let z_relation = decode_fact(zr_j, zr_p, (j, p) => {
    decode_nullable(j, p, decode_relation_ref)
  })
  let (dir_j, dir_p) = require_field(obj, "direction", path)
  let direction = decode_fact(dir_j, dir_p, decode_link_direction)
  let (guard_j, guard_p) = require_field(obj, "guard", path)
  let guard_ = decode_fact(guard_j, guard_p, (j, p) => {
    decode_nullable(j, p, decode_guard)
  })
  @model.Link::new(
    id~,
    persistent_id~,
    at~,
    hub~,
    participant~,
    a_relation~,
    z_relation~,
    direction~,
    guard_~,
  )
}

///|
fn decode_version(
  json : Json,
  path : @model.JsonPointer,
) -> @model.Version raise DecodeFail {
  let obj = expect_object(json, path)
  let (maj_j, maj_p) = require_field(obj, "major", path)
  let major = decode_version_component(maj_j, maj_p)
  let (min_j, min_p) = require_field(obj, "minor", path)
  let minor = decode_version_component(min_j, min_p)
  lift_model(() => @model.Version::new(major~, minor~), path~)
}

///|
fn decode_source(
  json : Json,
  path : @model.JsonPointer,
) -> @model.Source raise DecodeFail {
  let obj = expect_object(json, path)
  let (sha_j, sha_p) = require_field(obj, "sha256", path)
  let sha256 = expect_string(sha_j, sha_p)
  let (prof_j, prof_p) = require_field(obj, "profile", path)
  let profile = expect_string(prof_j, prof_p)
  let (rev_j, rev_p) = require_field(obj, "revision", path)
  let revision = decode_nullable(rev_j, rev_p, expect_string)
  let (adp_j, adp_p) = require_field(obj, "adapter", path)
  let adapter = expect_string(adp_j, adp_p)
  lift_model(
    () => {
      match revision {
        Some(r) => @model.Source::new(sha256~, profile~, revision=r, adapter~)
        None => @model.Source::new(sha256~, profile~, adapter~)
      }
    },
    path~,
  )
}

///|
fn decode_snapshot_json(
  json : Json,
  check_header : Bool,
  supported_features : @model.TokenSet,
) -> @model.Snapshot raise DecodeFail {
  let root = @model.JsonPointer::root()
  let obj = expect_object(json, root)
  let (fmt_j, fmt_p) = require_field(obj, "format", root)
  let format = expect_string(fmt_j, fmt_p)
  let (ver_j, ver_p) = require_field(obj, "version", root)
  let version = decode_version(ver_j, ver_p)
  let (req_j, req_p) = require_field(obj, "requires", root)
  let requires = decode_token_set(req_j, req_p)
  if check_header {
    let header_diags = @validation.validate_header(
      format~,
      version~,
      requires~,
      supported_features~,
    )
    if !header_diags.is_empty() {
      raise FailHeader(header_diags)
    }
  }
  let (src_j, src_p) = require_field(obj, "source", root)
  let source = decode_source(src_j, src_p)
  let (ds_j, ds_p) = require_field(obj, "datasets", root)
  let datasets = decode_listing(ds_j, ds_p, decode_dataset)
  let (rel_j, rel_p) = require_field(obj, "relations", root)
  let relations = decode_listing(rel_j, rel_p, decode_relation)
  let (lnk_j, lnk_p) = require_field(obj, "links", root)
  let links = decode_listing(lnk_j, lnk_p, decode_link)
  lift_model(
    () => {
      @model.Snapshot::new(
        format~,
        version~,
        requires~,
        source~,
        datasets~,
        relations~,
        links~,
      )
    },
    path=fmt_p,
  )
}

///|
fn check_json_depth(
  json : Json,
  remaining : Int32,
  path : @model.JsonPointer,
) -> Unit raise DecodeFail {
  if remaining < 0 {
    raise FailDiag(
      @diagnostic.Diagnostic::error(
        stage=@diagnostic.Stage::JsonParse,
        code="depth_limit_exceeded",
        path~,
        message="JSON nesting depth exceeds limit",
      ),
    )
  }
  match json {
    Array(items) =>
      for i, item in items {
        check_json_depth(
          item,
          remaining - 1,
          @diagnostic.pointer_index(path, i),
        )
      }
    Object(entries) =>
      for k, v in entries {
        check_json_depth(v, remaining - 1, @diagnostic.pointer_child(path, k))
      }
    _ => ()
  }
}

///|
fn parse_json_strict(
  input : String,
  max_nesting_depth : Int32,
) -> Json raise DecodeFail {
  let root = @model.JsonPointer::root()
  let parsed = @json.parse(
    input,
    reject_duplicate_keys=true,
    preserve_number_repr=true,
  ) catch {
    err => {
      let msg = err.to_string()
      let code = if msg.has_prefix("Duplicate key ") {
        "duplicate_json_key"
      } else if msg.has_prefix("Depth limit exceeded") {
        "depth_limit_exceeded"
      } else {
        "json_syntax"
      }
      raise FailDiag(
        @diagnostic.Diagnostic::error(
          stage=@diagnostic.Stage::JsonParse,
          code~,
          path=root,
          message=msg,
        ),
      )
    }
  }
  check_json_depth(parsed, max_nesting_depth, root)
  parsed
}

///|
fn decode_utf8_text(input : BytesView) -> String raise DecodeFail {
  @utf8.decode(input) catch {
    err =>
      raise FailDiag(
        @diagnostic.Diagnostic::error(
          stage=@diagnostic.Stage::Utf8,
          code="invalid_utf8",
          path=@model.JsonPointer::root(),
          message=repr(err),
        ),
      )
  }
}

///|
fn[T] fail_to_outcome(err : DecodeFail) -> DecodeOutcome[T] {
  match err {
    FailDiag(diag) => Failed(ReadOnlyArray::from_array([diag]))
    FailHeader(diags) => Failed(diags)
  }
}

///|
/// Decodes JSON text into an unvalidated `@model.Snapshot`, checking JSON
/// syntax, duplicate keys, lossy numbers, arities, and required IR fields.
pub fn decode_raw_str(
  input : String,
  max_nesting_depth~ : Int32 = 128,
) -> DecodeOutcome[@model.Snapshot] {
  try {
    let json = parse_json_strict(input, max_nesting_depth)
    Decoded(decode_snapshot_json(json, false, @model.TokenSet::empty()))
  } catch {
    err => fail_to_outcome(err)
  }
}

///|
/// Decodes UTF-8 JSON bytes into an unvalidated `@model.Snapshot`.
pub fn decode_raw_utf8(
  input : BytesView,
  max_nesting_depth~ : Int32 = 128,
) -> DecodeOutcome[@model.Snapshot] {
  try {
    let text = decode_utf8_text(input)
    let json = parse_json_strict(text, max_nesting_depth)
    Decoded(decode_snapshot_json(json, false, @model.TokenSet::empty()))
  } catch {
    err => fail_to_outcome(err)
  }
}

///|
/// Decodes JSON text and runs `@validation.validate` to return a
/// `@validation.ValidatedSnapshot` or stage-specific diagnostics.
pub fn decode_str(
  input : String,
  supported_features~ : @model.TokenSet = @model.TokenSet::empty(),
  max_nesting_depth~ : Int32 = 128,
) -> DecodeOutcome[@validation.ValidatedSnapshot] {
  let snap = try {
    let json = parse_json_strict(input, max_nesting_depth)
    decode_snapshot_json(json, true, supported_features)
  } catch {
    err => return fail_to_outcome(err)
  }
  match @validation.validate(snap, supported_features~) {
    Valid(validated) => Decoded(validated)
    Invalid(diags) => Failed(diags)
  }
}

///|
/// Decodes UTF-8 JSON bytes and runs `@validation.validate` to return a
/// `@validation.ValidatedSnapshot` or stage-specific diagnostics.
pub fn decode_utf8(
  input : BytesView,
  supported_features~ : @model.TokenSet = @model.TokenSet::empty(),
  max_nesting_depth~ : Int32 = 128,
) -> DecodeOutcome[@validation.ValidatedSnapshot] {
  let snap = try {
    let text = decode_utf8_text(input)
    let json = parse_json_strict(text, max_nesting_depth)
    decode_snapshot_json(json, true, supported_features)
  } catch {
    err => return fail_to_outcome(err)
  }
  match @validation.validate(snap, supported_features~) {
    Valid(validated) => Decoded(validated)
    Invalid(diags) => Failed(diags)
  }
}
