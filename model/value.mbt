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
fn decimal_digits_end(text : String, start : Int32) -> Int32 {
  let mut end = start
  while end < text.length() && text[end] >= '0' && text[end] <= '9' {
    end += 1
  }
  end
}

///|
// The normalized decimal is (sign, significant digits, base-10 exponent).
// Ignoring zero padding lets equivalent decimal and exponent spellings match.
fn normalize_decimal(text : String) -> (Bool, String, Int64)? {
  let negative = text.has_prefix("-")
  let whole_start = if negative { 1 } else { 0 }
  let whole_end = decimal_digits_end(text, whole_start)
  if whole_start == whole_end ||
    (whole_end - whole_start > 1 && text[whole_start] == '0') {
    return None
  }

  let mut cursor = whole_end
  let fraction_start = if cursor < text.length() && text[cursor] == '.' {
    cursor += 1
    cursor
  } else {
    whole_end
  }
  let fraction_end = decimal_digits_end(text, fraction_start)
  if fraction_start > whole_end && fraction_start == fraction_end {
    return None
  }
  cursor = fraction_end

  let mut exponent = 0L
  if cursor < text.length() && (text[cursor] == 'e' || text[cursor] == 'E') {
    cursor += 1
    let exponent_negative = cursor < text.length() && text[cursor] == '-'
    if cursor < text.length() && (text[cursor] == '+' || exponent_negative) {
      cursor += 1
    }
    let end = decimal_digits_end(text, cursor)
    if end == cursor {
      return None
    }
    // Beyond this bound the exponent cannot be offset by mantissa digits
    // enough to equal the decimal representation of any finite Double.
    let bound = text.length().to_int64() + 400L
    for i in cursor..<end {
      exponent = (exponent * 10L + (text[i].to_int() - '0'.to_int()).to_int64()).min(
        bound,
      )
    }
    if exponent_negative {
      exponent = -exponent
    }
    cursor = end
  }
  if cursor != text.length() {
    return None
  }

  let mantissa = text[whole_start:whole_end].to_owned() +
    text[fraction_start:fraction_end].to_owned()
  let mut first = 0
  while first < mantissa.length() && mantissa[first] == '0' {
    first += 1
  }
  if first == mantissa.length() {
    return Some((false, "0", 0L))
  }
  let mut end = mantissa.length()
  while mantissa[end - 1] == '0' {
    end -= 1
  }
  Some(
    (
      negative,
      mantissa[first:end].to_owned(),
      exponent -
      (fraction_end - fraction_start).to_int64() +
      (mantissa.length() - end).to_int64(),
    ),
  )
}

///|
/// Validates that a JSON number is finite, within the safe integer magnitude,
/// and, when source text is given, equivalent to the Double's shortest
/// round-trip decimal. Equivalent decimal spellings may share a Double.
pub fn validate_lossless_number(
  value : Double,
  repr? : String,
) -> Unit raise ModelError {
  if value.is_nan() || value.is_inf() {
    raise LossyNumber(raw=repr.unwrap_or("non_finite"))
  }
  if value.abs() > 9007199254740991.0 {
    raise LossyNumber(raw=repr.unwrap_or(value.to_string()))
  }
  if repr is Some(raw) {
    guard normalize_decimal(raw) is Some(decimal) &&
      normalize_decimal(value.to_string()) == Some(decimal) else {
      raise LossyNumber(raw~)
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
