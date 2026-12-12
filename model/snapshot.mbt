///|
/// Canonical Model IR format identifier.
pub let snapshot_format : String = "ontolens/model-ir"

///|
/// Semantic version pair `(major, minor)` for a Model IR snapshot.
#derive(Eq, Hash, Compare, Debug)
pub struct Version {
  major : Int32
  minor : Int32
}

///|
/// Constructs a `Version`, rejecting negative version components.
pub fn Version::new(major~ : Int32, minor~ : Int32) -> Version raise ModelError {
  if major < 0 || minor < 0 {
    raise InvalidVersion(major~, minor~)
  }
  { major, minor, }
}

///|
/// Returns the candidate `1.0` Model IR version.
pub fn Version::v1_0() -> Version {
  { major: 1, minor: 0, }
}

///|
fn is_valid_sha256(raw : String) -> Bool {
  if raw.length() != 64 {
    return false
  }
  for c in raw {
    let is_hex = (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')
    if !is_hex {
      return false
    }
  }
  true
}

///|
/// Artifact provenance metadata for a Model IR snapshot.
#derive(Eq, Hash, Debug)
pub struct Source {
  sha256 : String
  profile : String
  revision : String?
  adapter : String
}

///|
/// Constructs a `Source` descriptor, validating the SHA-256 hex digest and
/// non-empty `profile` and `adapter` fields.
pub fn Source::new(
  sha256~ : String,
  profile~ : String,
  revision? : String,
  adapter~ : String,
) -> Source raise ModelError {
  if !is_valid_sha256(sha256) {
    raise InvalidSha256(raw=sha256)
  }
  ignore(require_non_empty(profile, kind="profile"))
  ignore(require_non_empty(adapter, kind="adapter"))
  { sha256, profile, revision, adapter, }
}

///|
/// Immutable in-memory Model IR snapshot containing published observations
/// and explicit coverage boundaries.
#derive(Eq, Debug)
pub struct Snapshot {
  format : String
  version : Version
  requires : TokenSet
  source : Source
  datasets : Listing[Dataset]
  relations : Listing[Relation]
  links : Listing[Link]
}

///|
/// Constructs a `Snapshot`, defaulting to `snapshot_format`, `Version::v1_0()`,
/// and an empty `requires` set.
pub fn Snapshot::new(
  format~ : String = snapshot_format,
  version~ : Version = Version::v1_0(),
  requires~ : TokenSet = TokenSet::empty(),
  source~ : Source,
  datasets~ : Listing[Dataset],
  relations~ : Listing[Relation],
  links~ : Listing[Link],
) -> Snapshot raise ModelError {
  ignore(require_non_empty(format, kind="format"))
  { format, version, requires, source, datasets, relations, links, }
}
