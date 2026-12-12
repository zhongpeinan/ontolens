///|
/// Immutable JSON value representation for profile-tagged payloads.
///
/// Unlike `@json.Json`, `Array` and `Object` back onto immutable structures
/// (`ReadOnlyArray` and `@sorted_map.SortedMap`), and object construction checks
/// for duplicate keys.
#derive(Debug)
pub enum JsonValue {
  Null
  Bool(Bool)
  Number(Double, repr~ : String?)
  String(String)
  Array(ReadOnlyArray[JsonValue])
  Object(@sorted_map.SortedMap[String, JsonValue])
}

///|
pub impl Eq for JsonValue with fn equal(self, other) {
  match (self, other) {
    (Null, Null) => true
    (Bool(a), Bool(b)) => a == b
    (Number(a, ..), Number(b, ..)) => a == b
    (String(a), String(b)) => a == b
    (Array(a), Array(b)) => a == b
    (Object(a), Object(b)) => a == b
    _ => false
  }
}

///|
/// Returns a JSON `null` value.
pub fn JsonValue::null() -> JsonValue {
  Null
}

///|
/// Returns a JSON boolean value.
pub fn JsonValue::boolean(value : Bool) -> JsonValue {
  Bool(value)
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
fn exceeds_safe_double_int(repr : String) -> Bool {
  if !is_pure_integer_repr(repr) {
    return false
  }
  let buf = StringBuilder()
  let mut started = false
  let mut first = true
  for c in repr {
    if first && c == '-' {
      first = false
      continue
    }
    first = false
    if !started && c == '0' {
      continue
    }
    started = true
    buf.write_char(c)
  }
  let digits = buf.to_string()
  if digits.length() > 16 {
    return true
  }
  if digits.length() == 16 && digits > "9007199254740991" {
    return true
  }
  false
}

///|
fn has_nonzero_mantissa(repr : String) -> Bool {
  for c in repr {
    if c == 'e' || c == 'E' {
      return false
    }
    if c >= '1' && c <= '9' {
      return true
    }
  }
  false
}

///|
/// Validates that a JSON number is finite and lossless within IEEE-754 double
/// precision (rejecting overflow to infinity, underflow to zero, and integer
/// literals whose magnitude exceeds `2^53 - 1 = 9007199254740991`).
pub fn validate_lossless_number(
  value : Double,
  repr? : String,
) -> Unit raise ModelError {
  if value.is_nan() || value.is_inf() {
    let raw = match repr {
      Some(r) => r
      None => "non_finite"
    }
    raise LossyNumber(raw~)
  }
  match repr {
    None => ()
    Some(r) => {
      if value == 0.0 && has_nonzero_mantissa(r) {
        raise LossyNumber(raw=r)
      }
      if exceeds_safe_double_int(r) {
        raise LossyNumber(raw=r)
      }
    }
  }
}

///|
/// Returns a JSON number value, optionally preserving its source representation
/// and rejecting lossy numeric conversions.
pub fn JsonValue::number(
  value : Double,
  repr? : String,
) -> JsonValue raise ModelError {
  validate_lossless_number(value, repr?)
  Number(value, repr~)
}

///|
/// Returns a JSON string value.
pub fn JsonValue::string(value : String) -> JsonValue {
  String(value)
}

///|
/// Returns an immutable JSON array value.
pub fn JsonValue::array(items : ArrayView[JsonValue]) -> JsonValue {
  Array(ReadOnlyArray::from_array(items))
}

///|
/// Returns an immutable JSON object value, rejecting duplicate keys.
pub fn JsonValue::object(
  entries : ArrayView[(String, JsonValue)],
) -> JsonValue raise ModelError {
  let mut map = @sorted_map.SortedMap::empty()
  for entry in entries {
    let (key, value) = entry
    if map.contains(key) {
      raise DuplicateKey(key~)
    }
    map = map.insert(key, value)
  }
  Object(map)
}

///|
/// Converts a standard `@json.Json` tree into an immutable `JsonValue`,
/// rejecting lossy numeric conversions.
pub fn JsonValue::from_json(json : Json) -> JsonValue raise ModelError {
  match json {
    Null => Null
    True => Bool(true)
    False => Bool(false)
    Number(n, repr~) => JsonValue::number(n, repr?)
    String(s) => String(s)
    Array(items) => {
      let out : Array[JsonValue] = []
      for item in items {
        out.push(JsonValue::from_json(item))
      }
      Array(ReadOnlyArray::from_array(out))
    }
    Object(entries) => {
      let mut map = @sorted_map.SortedMap::empty()
      for k, v in entries {
        map = map.insert(k, JsonValue::from_json(v))
      }
      Object(map)
    }
  }
}

///|
/// Converts an immutable `JsonValue` back into `@json.Json`.
pub fn JsonValue::to_json(self : JsonValue) -> Json {
  match self {
    Null => Json::null()
    Bool(b) => Json::boolean(b)
    Number(n, repr~) => Json::number(n, repr?)
    String(s) => Json::string(s)
    Array(items) => Json::array(items.iter().map(JsonValue::to_json).collect())
    Object(entries) => {
      let map : Map[String, Json] = Map([])
      entries.each(fn(k, v) { map[k] = v.to_json() })
      Json::object(map)
    }
  }
}

///|
/// Profile-tagged raw payload preserved when the core lacks a portable interpretation.
#derive(Eq, Debug)
pub struct ProfilePayload {
  profile : String
  raw : JsonValue
}

///|
/// Constructs a `ProfilePayload`, rejecting an empty profile identifier.
pub fn ProfilePayload::new(
  profile~ : String,
  raw~ : JsonValue,
) -> ProfilePayload raise ModelError {
  ignore(require_non_empty(profile, kind="profile"))
  { profile, raw, }
}

///|
/// Logical or storage type descriptor: either a case-sensitive nominal name
/// or a profile-tagged structured descriptor.
#derive(Eq, Debug)
pub enum TypeDescriptor {
  Nominal(String)
  Structured(ProfilePayload)
}

///|
/// Constructs a nominal `TypeDescriptor`, rejecting empty names.
pub fn TypeDescriptor::nominal(
  name : String,
) -> TypeDescriptor raise ModelError {
  ignore(require_non_empty(name, kind="type_name"))
  Nominal(name)
}

///|
/// Constructs a structured `TypeDescriptor` from a `ProfilePayload`.
pub fn TypeDescriptor::structured(payload : ProfilePayload) -> TypeDescriptor {
  Structured(payload)
}

///|
/// Typed literal operand used in guards and other preserved expressions.
#derive(Debug)
pub enum TypedLiteral {
  Null
  Bool(Bool)
  Int(Int64)
  Number(Double, repr~ : String?)
  String(String)
  Array(ReadOnlyArray[TypedLiteral])
  Profile(ProfilePayload)
}

///|
pub impl Eq for TypedLiteral with fn equal(self, other) {
  match (self, other) {
    (Null, Null) => true
    (Bool(a), Bool(b)) => a == b
    (Int(a), Int(b)) => a == b
    (Number(a, ..), Number(b, ..)) => a == b
    (String(a), String(b)) => a == b
    (Array(a), Array(b)) => a == b
    (Profile(a), Profile(b)) => a == b
    _ => false
  }
}

///|
/// Returns a typed `null` literal.
pub fn TypedLiteral::null() -> TypedLiteral {
  Null
}

///|
/// Returns a typed boolean literal.
pub fn TypedLiteral::boolean(value : Bool) -> TypedLiteral {
  Bool(value)
}

///|
/// Returns a typed 64-bit integer literal.
pub fn TypedLiteral::int(value : Int64) -> TypedLiteral {
  Int(value)
}

///|
/// Returns a typed floating-point literal, optionally preserving source text
/// and rejecting lossy numeric conversions.
pub fn TypedLiteral::number(
  value : Double,
  repr? : String,
) -> TypedLiteral raise ModelError {
  validate_lossless_number(value, repr?)
  Number(value, repr~)
}

///|
/// Returns a typed string literal.
pub fn TypedLiteral::string(value : String) -> TypedLiteral {
  String(value)
}

///|
/// Returns an immutable typed array literal.
pub fn TypedLiteral::array(items : ArrayView[TypedLiteral]) -> TypedLiteral {
  Array(ReadOnlyArray::from_array(items))
}

///|
/// Returns a profile-tagged typed literal.
pub fn TypedLiteral::profile(payload : ProfilePayload) -> TypedLiteral {
  Profile(payload)
}
