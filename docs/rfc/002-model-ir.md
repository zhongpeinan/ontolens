# RFC 002: Model IR and the Snapshot Versioning Protocol

- **Status:** Draft
- **Date:** 2026-12-11
- **Depends on:** [RFC 001: OntoLens Architecture](001-architecture.md)
- **Decision scope:** Published facts, identity, evidence, snapshot encoding, and compatibility
- **Initial consumer:** `ontolens inspect`, followed by the structural checks in [lab-ontology #193](https://github.com/hh9527/lab-ontology/issues/193)

## Summary

Introduce **Model IR**, an immutable snapshot of what an adapter can establish about one published artifact. A snapshot carries both the facts it exposes and the limits of that observation. In particular, a consumer may conclude that an edge is absent only when it can account for every edge in the relevant scope.

This RFC proposes three decisions:

1. Represent relationship keys as ordered expression trees, independently of endpoint roles and guards
2. Attach coverage to individual collections and evidence to individual facts, so a partial input cannot masquerade as a smaller model
3. Use scoped references within a snapshot and require evidence of continuity across snapshots; a public name alone cannot establish a rename

The proposal defines a candidate `1.0` exchange format. Acceptance authorizes an implementation experiment. The compatibility commitment starts only after the conformance tests in Section 7 pass.

## 1. Motivation

### 1.1 Which of these two relationships did we publish?

Consider two descriptions of `alarm_main_network_device` extracted from **the same Wasm file**. One names the endpoint roles:

```text
current_alarm.device -> network_device.id
```

The other describes the match, including a category guard and a tenant constraint in each branch:

```text
guard current_alarm.mecategory = "NetworkElement"

Prefer(
  And(Eq(res_id, id),              Eq(tenant_id, tenant_id)),
  And(Eq(res_id, serial_identity), Eq(tenant_id, tenant_id))
)
```

In each equality the left operand belongs to the alarm and the right operand to the device. The same alarm field, `res_id`, appears in both branches. The [synthetic example in RFC 001](001-architecture.md#11-a-minimal-counterexample-silent-metric-inflation) used two input fields to explain precedence. An adapter that reconstructed the key from that example would invent a source field. One that reconstructed it from the endpoint roles would erase fallback and tenant scoping.

Both descriptions are useful. Neither can substitute for the other. This is why an adapter must state which question each input answers before merging records.

### 1.2 Evidence from the initial adapter

The following observations refer to one local IC artifact, not to a particular source revision or to every Telora release. Its SHA-256 is `1ff8caadd2738062e0307e336cb16e7872f807c6e8b279d68adaf18eb29c2528`. The custom section `telora.build.information` declares version `1`; the entry `ontology.knowledge` declares `knowledge_contract = ontology-knowledge-javascript-v1` and `data.revision = icloud-typed-v1`.

| Observation | Result | Interpretation |
|---|---|---|
| Instructions tagged `dataset` | 46 | Dataset descriptions, including fields, grain, and scope |
| `capabilities.relations` | 109 | Published matches, endpoints, guards, and declared cardinalities |
| `relations.relations` | 101 | Direct declarations with endpoint roles |
| `relations.alternatives` | 12 | Alternative declarations with choices |
| Separate `icloud-generation-contract/v1` sample | 101 relations | A different projection with column-based keys |

The two counts of 101 do not establish correspondence. The separate contract sample lacks eight IDs found in the executable capability list, including six primary alarm relationships. Without a common build attestation, the comparison establishes a difference between samples, not its cause. An analyzer must not report eight deletions on this evidence.

### 1.3 Goals and non-goals

The IR must support inspection, directed graph traversal, cross-family capability checks, and a future semantic diff without reopening the artifact. A diagnostic must identify the evidence for a value or explain why the value cannot be determined.

The IR does not define domain roles, evaluate SQL, infer business keys, prove that declared cardinalities hold in data, or encode waivers. It is neither a Telora source AST nor the Logic IR proposed for future proof obligations. Adapters need not reconstruct the input byte for byte.

## 2. Guide-level explanation

Suppose a reviewer asks whether a device has both link endpoints. First bind the device using the domain contract. Then enumerate its incident relationships and inspect their keys. The result of enumeration includes a coverage claim.

| Evidence for a required device | What the reviewer may conclude |
|---|---|
| Complete enumeration; only A matches | Z is missing |
| Partial enumeration; only A matches | A exists; Z may be unobserved |
| Complete enumeration; A and Z exist but Z has an opaque key | Both names exist; key symmetry is unknown |
| Complete enumeration; no endpoints | Required coverage fails, even though both multisets are empty |
| Two matching endpoint signatures; no merged key available | Endpoint parity and merged coverage require separate decisions |

An inspector should be able to explain a negative result as precisely as a positive one. For a missing Z edge, cite the **collection** that was exhaustively inspected, the device selection, and the observed A signature. There is no source location for the missing edge itself.

A useful invariant for adapter authors follows: **removing evidence must never reverse a justified conclusion**. Removing the Z record from a *complete model* changes the model and may produce a failure. Hiding that record in a *projection* changes the evidence and must also reduce coverage. These are different test operations.

## 3. Reference-level explanation

### 3.1 Snapshot and record families

The following notation describes data, not a frozen MoonBit API. `T?` means a known optional value; `Fact[T?]` distinguishes a known absence from unavailable evidence.

```text
Snapshot = { format, version, requires, source, datasets, relations, links }
Source   = { sha256, profile, revision, adapter }
Fact[T]  = Known(value: T, at: Paths)
         | Unavailable(reason: Reason, at: Paths)
Reason   = omitted | unsupported | redacted
Listing[T] = { items: List[T], coverage: complete | partial | unavailable,
               at: Paths, reason: Reason? }
```

Each of the three root collections is a `Listing`. Each record has a required `id` and nonempty `at`. A profile that guarantees persistent identity may also provide a `persistent_id` fact containing a namespace and a token; ordinary scoped IDs carry no such guarantee. The table lists the remaining core fields. Scalar observations use `Fact`; enumerable children use `Listing`. Unknown metadata cannot default to an empty list, `false`, or a permissive filter set.

| Record | Observations | Child listings |
|---|---|---|
| Dataset | Public symbol, kind, source, subjects, ordered grain, scope, parent reference, clock, optional group identity and samples facts | Fields, dimensions, measures |
| Field | Physical column, logical type, storage type, nullability, unit, declared roles, optional key and time facts | None |
| Dimension | Public symbol, source field, output type, groupable, filterable, projectable, operator set, UTC bucket | None |
| Measure | Public symbol, anchor, aggregation, sampling and statistics | None |
| Relation | From and to datasets, both endpoint cardinalities, key, guard, endpoint roles | None |
| Link | Hub, participant, A and Z relation references, direction, guard | None |

A field and a dimension are distinct objects. In the sample, `network_device.alias` backs the public dimension `device_alias`. A field can back multiple dimensions, including UTC buckets. A computed dimension may have no single source field. Do not transfer field nullability to a computed result without evidence.

References are typed tuples as defined below. Names and nominal types are case-sensitive strings. Booleans are JSON booleans. Grain is an ordered sequence of field references. Operator sets contain distinct producer tokens. Preserve structured type descriptors, predicates, clock encodings, sampling metadata and typed literals as profile-tagged JSON when the core lacks a portable interpretation. Such payloads permit inspection, not semantic equality across profiles. A known empty scope does not imply a known parent.

### 3.2 Identity within and across snapshots

Within a snapshot, the following references are unique. IDs are nonempty, opaque strings. Components are separate array elements, never split on punctuation.

```text
["dataset", datasetId]
["field" | "dimension" | "measure", datasetId, localId]
["relation", relationId]
["link", linkId]
```

Preserve producer IDs in their respective namespaces. A symbol may coincide with an ID. This does not give it a stability guarantee. A field named `id` on two datasets denotes two fields. Two edges with the same endpoints remain distinct, as do a self-loop's source and target positions.

For cross-snapshot comparisons, match objects in this order:

1. Use a publisher-guaranteed persistent identifier within the same declared identity namespace, when available
2. Apply an explicit, reviewed one-to-one correspondence scoped to the two artifact digests and the object kind
3. For remaining objects in a common profile, compare identical scoped keys as **same-key** matches, not proof of persistent identity

Align owners before members. Require the owners of a member pair to correspond. Reject conflicting persistent IDs, many-to-one mappings, stale references, and competing matches. An unmatched object in a partial listing is not evidence of deletion. Splits and merges require explicit review outside the rename mechanism.

For example, if a dimension keeps ID `m17` but changes its symbol from `device_manufacturer` to `manufacturer`, report a symbol change at the same key. If its ID also changes, a maintainer can supply this pair in a digest-scoped correspondence file:

```json
{
  "before": ["dimension", "network_device", "device_manufacturer"],
  "after": ["dimension", "network_device", "manufacturer"]
}
```

Without that pair or persistent identity, show unmatched records and optionally suggest a candidate. A shared physical column, identical signature, or nearby source position cannot establish identity. Alignment never suppresses a breaking symbol change and never rewrites either snapshot.

### 3.3 Match expressions

A relation retains the ordered pair of dataset references, the declared multiplicity at each end, an optional guard, and a match expression. Multiplicity is a declaration, not a uniqueness proof. Keep both ends in producer order. Do not infer either one from the other.

```text
Key = Eq(from: FieldRef, to: FieldRef)
    | And(inputs: NonEmptyList[Key])
    | Or(inputs: NonEmptyList[Key])
    | Prefer(primary: Key, fallback: Key)
    | Opaque(profile: String, raw: JSON)
```

The wire encoding uses `op` with lowercase tags. `eq` uses `from` and `to` references. The three combinators use `inputs`; `prefer` requires exactly two operands in primary-first order. `opaque` carries `profile` and `raw`. Never flatten nested expressions, sort branches, deduplicate predicates, distribute a guard, or factor out repeated tenant checks during decoding. These are possible rewrites, not observations.

For example, the published `physical_link_attached_device` key becomes the following value inside a known fact:

```json
{
  "op": "or",
  "inputs": [
    {"op": "eq", "from": ["field", "physical_link", "a_ne_res_id"], "to": ["field", "network_device", "id"]},
    {"op": "eq", "from": ["field", "physical_link", "z_ne_res_id"], "to": ["field", "network_device", "id"]}
  ]
}
```

`Or` accepts candidates from either branch. `Prefer` considers the fallback only if the primary yields no match for the source record. Neither node guarantees a unique target. Preserve the guard separately, including its operand, comparison operator, and typed input. A known null guard denotes an unconditional relationship; an omitted guard does not.

An unrecognized local operator becomes an opaque subtree. Inspection can still report a known outer `prefer` and count its branches. A rule that needs the opaque child's semantics returns `unknown`. A recognized operator with invalid arity is malformed, not an extension.

### 3.4 Coverage and evidence

Coverage concerns **membership**, not the interpretability of each member. A complete listing may contain a relationship whose key is unavailable. A partial listing may contain a fully interpretable violation.

| Coverage | Permitted items | Meaning of a failed lookup |
|---|---|---|
| `complete` | Zero or more | Absent within this listing |
| `partial` | Zero or more | Unobserved |
| `unavailable` | None | Unobserved |

A listing needs both an exhaustive source guarantee and successful enumeration to claim completeness. A filtered index inherits completeness only if membership in the filter can be decided for every input item. For example, an unreadable target makes an incoming-edge index incomplete for possible targets, even when every relationship ID is known.

For an existential check, one known witness suffices. For a universal check, one known counterexample suffices. Otherwise, incomplete enumeration or an undecidable candidate prevents a definitive negative existential or positive universal result. A missing counterpart is not a counterexample until the counterpart search is exhaustive. Domain applicability and CI disposition remain outside the IR.

`Paths` is a nonempty list of [JSON Pointers](https://www.rfc-editor.org/rfc/rfc6901) relative to the decoded metadata root. The source digest and profile identify that root. For omitted data, cite the nearest observed container. For a fact assembled from several inputs, cite each contributing location. Preserve original offsets even after sorting output records.

For the artifact in Section 1.2, the following pointers identify two different observations of the same relation:

```text
/entries/ontology.knowledge/data/instructions/88/1/relations/31/key
/entries/ontology.knowledge/data/instructions/89/1/relations/31/from/role
```

Discover instructions by tag and records by ID. The numeric offsets above are evidence, never lookup constants. A key's evidence points to the expression root; an adapter that changes child layout must also populate the optional `origins` map on the known fact, keyed by relative JSON Pointer with source paths as values for diagnostics.

## 4. Snapshot encoding and evolution

### 4.1 Wire format

Use UTF-8 JSON. The following is a complete synthetic snapshot, representing a deliberately limited export. It contains no claims about business roles. The all-zero digest is a fixture placeholder.

```json
{
  "format": "ontolens/model-ir",
  "version": {"major": 1, "minor": 0},
  "requires": [],
  "source": {
    "sha256": "0000000000000000000000000000000000000000000000000000000000000000",
    "profile": "fixture/summary-v1",
    "revision": null,
    "adapter": "fixture/1.0"
  },
  "datasets": {"coverage": "partial", "items": [], "reason": "redacted", "at": ["/datasets"]},
  "relations": {"coverage": "complete", "items": [], "at": ["/relations"]},
  "links": {"coverage": "unavailable", "items": [], "reason": "omitted", "at": [""]}
}
```

Encode record field names in lower snake case. Known facts use `{"state":"known","value":false,"at":["/groupable"]}`; unavailable facts use `{"state":"unavailable","reason":"omitted","at":[""]}`. A known optional value may be JSON null. Missing required IR fields are errors, even if omission was legal in the source format. Non-complete listings require a reason; complete listings omit it.

The source digest covers original artifact bytes, not normalized JSON. The host computes it before decoding. A profile identifies a versioned interpretation of the metadata root. A nullable producer revision, adapter version, OntoLens release, and IR version are independent. None is a substitute for the digest.

For reproducible comparison, sort record listings by typed reference, sets by token, and paths by pointer, using unsigned UTF-8 byte order. Preserve meaningful ordering, including grain and key inputs. Compare parsed values, not JSON whitespace or object key order. Reject duplicate JSON keys and lossy numeric conversions. No canonical byte encoding or signature scheme is proposed.

### 4.2 Reader contract

1. Validate the format, nonnegative integer version components, and required feature names before exposing a snapshot
2. Reject unsupported major versions and unknown entries in `requires`. Never infer compatibility from the producer revision
3. Within the supported major version, accept additive minor versions if all required features are understood. Unknown optional annotations may be ignored; a reader that discards them cannot claim lossless re-export
4. Validate record shape, distinct scoped identities, expression arities, endpoint ownership, and references before building indexes. A reference missing from a complete listing is invalid; a reference into a partial listing may remain unresolved
5. Publish an immutable snapshot or return a stage-specific error. Do not silently retry with a weaker input profile

A minor version may add an optional annotation. It may not change the meaning of omission or reorder `prefer`. A new global interpretation that old readers cannot safely ignore must declare a required feature or change the major version. A producer-specific unknown subtree is carried inside the existing `opaque` variant, not as an unrecognized wire tag.

A migration must preserve uncertainty. For example, upgrading a snapshot that did not expose guards yields unavailable guards, never known null guards. Conversion cannot establish facts the old snapshot lacked.

## 5. Telora adapter profile

The Node.js host reads exactly one `telora.build.information` section without instantiating the module. The adapter validates the section version and knowledge contract independently, then decodes the instruction stream. Missing or ambiguous required sections, unsupported profile versions, conflicting facts, and duplicate identities within a listing are input errors.

| Source | Use | Do not infer |
|---|---|---|
| `dataset` instructions | Source fields, physical mappings, grain, scope, type descriptors, grouping identity, sample declarations, field key flags and time descriptors | Every field is publicly queryable |
| `capabilities.dimensions` and `measures` | Public IDs, bindings, operations, and statistics | An absent capability is false |
| `capabilities.relations` | Published relationship graph, keys, guards, cardinalities | A declared bound holds for all stored rows |
| `capabilities.links` | Traversal references, direction and guard | A pair of endpoint edges implies traversal support |
| `relations` instruction | Direct endpoint roles and alternative declarations as supplemental evidence | Additional executable edges |
| Generation contract, separate profile | Column-level observations with explicit coverage limits | Completeness of the Wasm graph |

Do not union the two relation arrays. Use supplemental roles only for unambiguous matches by ID and compatible endpoints. Retain alternative choices as declaration evidence, not additional graph nodes. The adapter must verify the publisher's enumeration guarantee before marking any listing complete; the observed counts in Section 1.2 are insufficient.

Telora group identity, samples, and field time retain their profile-tagged payloads. Each fact cites its published value. An omitted property cites its containing record with the `omitted` reason. Explicit `null` for group identity or time records known absence. An empty samples array records a known empty value. Older IR snapshots can omit these facts and the field key fact.

Input is untrusted. Bound section size, record count and expression depth before recursive processing. Exceeding a limit aborts decoding with a resource error rather than truncating a collection. Snapshots may expose schema names and literals; CI should publish selected diagnostics rather than entire snapshots by default.

## 6. Drawbacks and alternatives

**Evidence increases snapshot size.** A pointer per fact costs more than a flat table. Implementations may intern paths and IDs in memory. The wire format favors inspectability until measurements justify a compact encoding.

**Explicit identity sometimes leaves a diff unresolved.** Structural hashes are attractive because they require no publisher changes. They also break continuity on the very edit under review and can merge two independent but identical edges. Keep them as suggestions, not keys.

**A single capability bitmap is simpler.** It cannot express a complete relationship inventory containing one unreadable guard. Per-listing coverage and per-fact availability preserve the useful conclusions about every other relation.

**Using Telora metadata directly avoids an adapter.** It also forces every rule to choose between declaration and capability records. The choice belongs in one tested profile. Conversely, normalizing every producer into executable relational algebra would require committing to null handling, duplicate elimination, and fallback semantics that a source may not publish. Retaining opaque subtrees is a deliberate limit on what the core claims to understand.

## 7. Test plan and stabilization criteria

Use small, hand-authored text fixtures in OntoLens. Each fixture pairs input with independently specified observations, not just a snapshot generated by the code under test. Run the same core fixtures on MoonBit's JS and Wasm backends. The host extraction test runs separately.

| Change to the fixture | Required observation |
|---|---|
| Replace `prefer` with `or` while preserving leaves | Different root tags; both tenant predicates and the guard survive |
| Swap primary and fallback | Ordered comparison detects a change |
| Insert an unknown child operator | Parent remains inspectable; dependent comparison is unknown |
| Remove one of two `prefer` operands | Reject malformed input at the expression path |
| Delete Z from a complete listing, then hide Z in a partial listing | Missing in the first case; unobserved in the second |
| Keep both endpoints but point both keys at A | Inventory is complete; signature comparison fails |
| Add two parallel edges and a self-loop | Three distinct IDs; loop appears in both directional indexes |
| Set groupability to false, omit it, then redact it | Three distinct observations survive decoding and re-encoding |
| Rename a symbol, then change its local ID | Same-key symbol diff first; explicit correspondence required for continuity after the ID change |
| Change only instruction positions | Evidence pointers change; semantic comparison does not |
| Add an optional annotation, then an unsupported required feature | Accept the former; reject the latter |
| Use duplicate IDs, wrong field owner, or a stale alignment | Reject at the responsible stage; never overwrite silently |

Before freezing 1.0, publish a machine-readable schema and nonempty golden snapshots for each record family. Require `decode(encode(snapshot))` to preserve all supported observations, including unavailable reasons and opaque subtrees. Compare parsed output across backends. Validate pointers against the original metadata, not the normalized output.

For the opt-in IC integration test, supply an artifact explicitly. Independently enumerate the capability IDs and compare the **sets of IDs**, not just totals. Resolve the two evidence pointers in Section 3.4 for the pinned digest. For other builds, locate the records by ID. Verify both tenant predicates, guard, precedence, and the merged link key against the input. Never download or require a sibling repository in the default suite.

## 8. Unresolved questions

- Which Telora profiles guarantee exhaustive publication of executable relationships, and under what visibility settings? Until documented, use partial coverage
- Will the publisher supply persistent IDs and an identity namespace? Until then, support scoped keys and reviewed correspondence only
- Which structured predicates warrant portable types before 1.0? Promote a payload when an independent rule needs its semantics and fixtures cover the distinction

These questions limit the conclusions a reader can draw. They do not prevent the first implementation: decode the two relationships in Sections 1 and 3, expose their evidence through `inspect`, and demonstrate the difference between a missing edge and an unobserved one.
