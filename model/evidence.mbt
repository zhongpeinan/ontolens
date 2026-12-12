///|
/// Validated RFC 6901 JSON Pointer relative to the decoded metadata root.
#derive(Eq, Hash, Debug)
pub struct JsonPointer {
  raw : String
}

///|
pub impl Compare for JsonPointer with fn compare(self, other) {
  compare_utf8(self.raw, other.raw)
}

///|
/// Returns the root JSON Pointer (`""`).
pub fn JsonPointer::root() -> JsonPointer {
  { raw: "", }
}

///|
/// Parses and validates an RFC 6901 JSON Pointer.
pub fn JsonPointer::parse(raw : String) -> JsonPointer raise ModelError {
  if raw.is_empty() {
    return { raw, }
  }
  let iter = raw.iter()
  match iter.next() {
    Some('/') => ()
    _ => raise InvalidJsonPointer(raw~)
  }
  while true {
    match iter.next() {
      None => break
      Some('~') =>
        match iter.next() {
          Some('0') | Some('1') => ()
          _ => raise InvalidJsonPointer(raw~)
        }
      Some(_) => ()
    }
  }
  { raw, }
}

///|
/// Non-empty, deduplicated collection of evidence pointers sorted in UTF-8 order.
#derive(Eq, Hash, Debug)
pub struct EvidencePaths {
  paths : ReadOnlyArray[JsonPointer]
}

///|
pub impl Compare for EvidencePaths with fn compare(self, other) {
  compare_readonly_array(self.paths, other.paths, Compare::compare)
}

///|
/// Constructs `EvidencePaths` from a single pointer.
pub fn EvidencePaths::single(path : JsonPointer) -> EvidencePaths {
  { paths: ReadOnlyArray::from_array([path]), }
}

///|
/// Constructs `EvidencePaths` from one or more pointers, sorting and deduplicating.
pub fn EvidencePaths::new(
  paths : ArrayView[JsonPointer],
) -> EvidencePaths raise ModelError {
  if paths.is_empty() {
    raise EmptyEvidencePaths
  }
  let sorted : Array[JsonPointer] = []
  for p in paths {
    sorted.push(p)
  }
  sorted.sort_by(Compare::compare)
  let deduped : Array[JsonPointer] = []
  for p in sorted {
    match deduped.last() {
      Some(prev) if prev == p => ()
      _ => deduped.push(p)
    }
  }
  { paths: ReadOnlyArray::from_array(deduped), }
}

///|
/// Parses raw RFC 6901 strings into `EvidencePaths`.
pub fn EvidencePaths::parse(
  raw_paths : ArrayView[String],
) -> EvidencePaths raise ModelError {
  let parsed : Array[JsonPointer] = []
  for raw in raw_paths {
    parsed.push(JsonPointer::parse(raw))
  }
  EvidencePaths::new(parsed)
}

///|
/// Returns the number of distinct evidence pointers.
pub fn EvidencePaths::length(self : EvidencePaths) -> Int32 {
  self.paths.length()
}

///|
/// Reason why a fact or listing is unavailable or incomplete.
#derive(Eq, Hash, Compare, Debug)
pub(all) enum UnavailableReason {
  Omitted
  Unsupported
  Redacted
}

///|
/// Epistemic state of a scalar or structured observation.
///
/// `Known` preserves evidence paths and optional child `origins` mappings;
/// `Unavailable` preserves why the observation could not be established.
#derive(Eq, Debug)
pub enum Fact[T] {
  Known(
    value~ : T,
    at~ : EvidencePaths,
    origins~ : @sorted_map.SortedMap[JsonPointer, EvidencePaths],
  )
  Unavailable(reason~ : UnavailableReason, at~ : EvidencePaths)
}

///|
/// Constructs a known `Fact` with evidence paths and optional child origins.
pub fn[T] Fact::known(
  value : T,
  at~ : EvidencePaths,
  origins~ : @sorted_map.SortedMap[JsonPointer, EvidencePaths] = @sorted_map.SortedMap::empty(),
) -> Fact[T] {
  Known(value~, at~, origins~)
}

///|
/// Constructs an unavailable `Fact` with a reason and nearest container paths.
pub fn[T] Fact::unavailable(
  reason : UnavailableReason,
  at~ : EvidencePaths,
) -> Fact[T] {
  Unavailable(reason~, at~)
}

///|
/// Returns `true` if the fact holds a known value.
pub fn[T] Fact::is_known(self : Fact[T]) -> Bool {
  self is Known(..)
}

///|
/// Returns `true` if the fact is unavailable.
pub fn[T] Fact::is_unavailable(self : Fact[T]) -> Bool {
  self is Unavailable(..)
}

///|
/// Returns the known value, or `None` if the fact is unavailable.
pub fn[T] Fact::value(self : Fact[T]) -> T? {
  match self {
    Known(value~, ..) => Some(value)
    Unavailable(..) => None
  }
}

///|
/// Returns the unavailability reason, or `None` if the fact is known.
pub fn[T] Fact::reason(self : Fact[T]) -> UnavailableReason? {
  match self {
    Known(..) => None
    Unavailable(reason~, ..) => Some(reason)
  }
}

///|
/// Returns the evidence pointers associated with this fact.
pub fn[T] Fact::at(self : Fact[T]) -> EvidencePaths {
  match self {
    Known(at~, ..) => at
    Unavailable(at~, ..) => at
  }
}

///|
/// Returns the relative-pointer origins map (empty when unavailable or not specified).
pub fn[T] Fact::origins(
  self : Fact[T],
) -> @sorted_map.SortedMap[JsonPointer, EvidencePaths] {
  match self {
    Known(origins~, ..) => origins
    Unavailable(..) => @sorted_map.SortedMap::empty()
  }
}

///|
/// Transforms a known fact's value while preserving `at` (or unavailability).
///
/// Clears `origins` because an arbitrary value transformation may invalidate
/// child-relative pointers; use `Fact::map_with_origins` when remapping them.
pub fn[T, U] Fact::map(self : Fact[T], f : (T) -> U) -> Fact[U] {
  match self {
    Known(value~, at~, ..) =>
      Known(value=f(value), at~, origins=@sorted_map.SortedMap::empty())
    Unavailable(reason~, at~) => Unavailable(reason~, at~)
  }
}

///|
/// Transforms a known fact's value and explicitly remaps its child `origins`.
pub fn[T, U] Fact::map_with_origins(
  self : Fact[T],
  f : (T) -> U,
  remap_origins : (@sorted_map.SortedMap[JsonPointer, EvidencePaths]) -> @sorted_map.SortedMap[
    JsonPointer,
    EvidencePaths,
  ],
) -> Fact[U] {
  match self {
    Known(value~, at~, origins~) =>
      Known(value=f(value), at~, origins=remap_origins(origins))
    Unavailable(reason~, at~) => Unavailable(reason~, at~)
  }
}

///|
/// Membership completeness claim for a `Listing`.
#derive(Eq, Hash, Compare, Debug)
pub(all) enum Coverage {
  Complete
  Partial
  Unavailable
}

///|
/// Enumerable collection with explicit membership coverage and evidence paths.
///
/// Illegal combinations (`Complete` with a reason, `Unavailable` with items) are
/// unrepresentable by construction.
#derive(Eq, Debug)
pub enum Listing[T] {
  Complete(items~ : ReadOnlyArray[T], at~ : EvidencePaths)
  Partial(
    items~ : ReadOnlyArray[T],
    reason~ : UnavailableReason,
    at~ : EvidencePaths,
  )
  Unavailable(reason~ : UnavailableReason, at~ : EvidencePaths)
}

///|
/// Constructs a `Complete` listing of observed items.
pub fn[T] Listing::complete(
  items : ArrayView[T],
  at~ : EvidencePaths,
) -> Listing[T] {
  Complete(items=ReadOnlyArray::from_array(items), at~)
}

///|
/// Constructs a `Partial` listing with observed items and an incompleteness reason.
pub fn[T] Listing::partial(
  items : ArrayView[T],
  reason~ : UnavailableReason,
  at~ : EvidencePaths,
) -> Listing[T] {
  Partial(items=ReadOnlyArray::from_array(items), reason~, at~)
}

///|
/// Constructs an `Unavailable` listing carrying zero items and a reason.
pub fn[T] Listing::unavailable(
  reason~ : UnavailableReason,
  at~ : EvidencePaths,
) -> Listing[T] {
  Unavailable(reason~, at~)
}

///|
/// Returns the `Coverage` level of this listing.
pub fn[T] Listing::coverage(self : Listing[T]) -> Coverage {
  match self {
    Complete(..) => Complete
    Partial(..) => Partial
    Unavailable(..) => Unavailable
  }
}

///|
/// Returns `true` only when the listing claims exhaustive coverage.
pub fn[T] Listing::is_complete(self : Listing[T]) -> Bool {
  self is Complete(..)
}

///|
/// Returns the observed items (always empty for `Unavailable`).
pub fn[T] Listing::items(self : Listing[T]) -> ReadOnlyArray[T] {
  match self {
    Complete(items~, ..) => items
    Partial(items~, ..) => items
    Unavailable(..) => ReadOnlyArray::from_array([])
  }
}

///|
/// Returns the evidence paths for this listing.
pub fn[T] Listing::at(self : Listing[T]) -> EvidencePaths {
  match self {
    Complete(at~, ..) => at
    Partial(at~, ..) => at
    Unavailable(at~, ..) => at
  }
}

///|
/// Returns the incompleteness reason when coverage is `Partial` or `Unavailable`.
pub fn[T] Listing::reason(self : Listing[T]) -> UnavailableReason? {
  match self {
    Complete(..) => None
    Partial(reason~, ..) => Some(reason)
    Unavailable(reason~, ..) => Some(reason)
  }
}

///|
/// Returns the number of observed items in this listing.
pub fn[T] Listing::length(self : Listing[T]) -> Int32 {
  match self {
    Complete(items~, ..) => items.length()
    Partial(items~, ..) => items.length()
    Unavailable(..) => 0
  }
}

///|
/// Returns `true` when the listing contains zero observed items.
pub fn[T] Listing::is_empty(self : Listing[T]) -> Bool {
  self.length() == 0
}
