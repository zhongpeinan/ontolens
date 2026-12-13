# RFC 005 — Device type permutation symmetry

- **Status** — Proposed
- **Tracking** — [OL-024](https://github.com/zhongpeinan/ontolens/issues/24) · [v0.4 milestone](https://github.com/zhongpeinan/ontolens/milestone/4)
- **Depends on** — [RFC 002](002-model-ir.md) and [RFC 003](003-semantic-contracts.md)

## Summary

A user who can group network devices by manufacturer should be able to
substitute an FC switch in that question whenever both families promise
the same operation. OntoLens should check that promise independently for
each family, explain which substitutions fail and identify naming differences
that make clients maintain special cases.

## Motivation and evidence

The initial population is `network_device`, `pon_device`, `storage_device`,
`server_device` and `source_FCSwitchDevice`. Keep `port` as a separate endpoint
control. Its link key uses a port DN. Substituting a port for a device would
change the question.

The IC build from lab-ontology revision `84a277c` used in this investigation
had SHA-256 `578d7e7da6c54e3c64114967eee14bf33473b63a0bdb0ecd3ee38cfbfb6399af`.
The [IC contract](../../examples/ic.contract.json) passed six published
coverage checks and six parity checks. Three observations motivate separate
obligations.

| Observation | Interpretation | Proposed response |
| --- | --- | --- |
| FC binds its identity to `raw_id` and exposes filter `id`. The other four families use field `id`. All five map to physical column `id`. | A local name differs. The FC key still has type `FcSwitchById`. | Report naming drift separately. Track migration to `id` with consumer compatibility tests. |
| Network device manufacturer supports grouping. FC manufacturer explicitly disables it. | Substitution loses a required operation in the example contract. | Fail the FC grouping obligation even if an alias resolves the name. |
| Swapping both network endpoint keys while leaving their roles unchanged kept all twelve checks green on a mutated copy. | An involution can preserve two jointly reversed bindings. | Anchor each role to an independently declared field and identity type. |

The FC mapping is visible in [the typed declaration](https://github.com/hh9527/lab-ontology/blob/84a277c/icloud_model/src/typed/fc_switch.telora#L67-L69).
Commit `d3551a1` changed `source_id` to `raw_id` while retaining the column.
No general rule requires FC identities to use a separate identifier domain
solely because of that spelling.

## Reference model

Let D be an explicitly enumerated set of families sharing a contract C.
For every family d, a typed binding B(d) resolves each shared role to its
local member. Define P(d) by projecting that member's observable properties
onto C, translating local names into shared roles and restricting operations
to the required set. Keep raw names and evidence available alongside P(d).

For a permutation π of D, a common operation q must remain well typed under
B(π(d)) and preserve its declared preconditions, capability requirements and
normalized result schema. Equivalently, for fully resolved members the
required projections satisfy

```text
P(π(d)) ≅ P(d)       for every d and every permitted π
P(d) satisfies C    for every d
```

The second condition catches a defect shared by every family. Comparing all
families to a single approved contract avoids choosing a privileged reference
device or enumerating 120 permutations. A majority spelling can suggest a
candidate convention. Only the contract can make it mandatory.

Mappings between shared roles must preserve identity and compose consistently
through an intermediate family. Local identity types remain distinct. A valid
substitution rebinds the type and its references together. It never casts a
network device ID to an FC ID. Family extensions such as a storage pool stay
outside the common projection. An exclusion narrows the population for that
obligation and must be visible in the report.

Endpoint exchange τ acts on A/Z roles. For interchangeable families, check
that rebinding a family then swapping endpoints gives the same projected
signature as swapping then rebinding. On a common domain with independent,
commuting actions the combined action is S₂ × S₅. This describes the shared
projection only. Directed downstream traversal changes meaning under a bare
endpoint swap and falls outside this invariance claim.

## Proposed checks

| Dimension | Required evidence and decision |
| --- | --- |
| Identity | Resolve the declared subject, key arity, nullability, source mapping and compatible reference type. Report a noncanonical local name as advisory unless required by contract. |
| Properties | Compare semantic roles, type, unit and value domain. Keep physical names and query aliases distinct. Require explicit conversions for different representations. |
| Capabilities | Require inclusion of declared filters, grouping and operators. Permit extra operations. A known false flag fails the matching obligation. |
| Relations | Anchor A and Z to their respective fields. For devices these are `a_ne_res_id` and `z_ne_res_id`. Compare cardinalities, ordered keys and guards. Normalize reverse declarations only when the binding authorizes reversal and traversal is supported. |
| Composition | For an Attached promise, verify the two expected branches after orientation normalization, including guards. Report duplicate declarations separately from set equality. Opaque expressions leave equivalence unresolved. |
| Queries | Instantiate group-by-manufacturer and incident-link templates. Check validity, scope and output types. Counts can differ across populations. Use a controlled relabeled fixture to compare execution results under a known bijection. |

For physical links, preserve the distinction between bidirectional Peer and
unidirectional Downstream. A passing endpoint check supplies no runtime proof
of reachability. Device ownership through a port also requires an explicit
same-granularity premise before comparing paths.

## Evaluation and compatibility

1. Start from required participants, including any absent from the artifact.
   Reject ambiguous mappings and report missing required bindings as contract
   failures. Retain explicitly excluded subjects as `not_applicable`.
2. Evaluate each obligation with RFC 003 evidence semantics. Unknown facts
   stay `unknown`. A missing member fails only under exhaustive coverage of
   the relevant scope. Published A/Z scope applies only to its declared
   inventory. It cannot close a partial dimension listing.
3. Emit one stable finding per rule and family, with expected and observed
   values, coverage, source digest and pointers into contract and artifact.
   Preserve pre-waiver results. Keep naming advice nonblocking by default.
4. Separate discovery from enforcement. Produce the matrix first, then review
   bindings and required operations with domain owners. Keep existing v1
   contracts unchanged until the new syntax and compatibility tests are reviewed.

Example outcomes for FC with a valid identity mapping are an advisory
`raw_id` spelling difference and a required grouping failure. Renaming the
field alone must leave the grouping failure intact. A producer migration
must update subject references, A/Z and Attached keys together and verify
that the public filter remains usable.

## Implementation and replay

See the [IC report](../reports/v0.4-device-symmetry-inventory.md) and
[version 1 example](../../examples/ic-device-symmetry.contract.json).
The naming rule compares the bound filter alias independently of
`require_filter_dimension`. Enable that flag to require the dimension,
its identity source and filterability. The structural identity rule does so.

When validating direction, bind the business link and check its hub,
participant and ordered A/Z references against the direct relations.
For `endpoint_binding`, a single hub-local predicate can be required with
`"expected_link_guard": {"field":"direction","operator":"Eq","input":"unidirectional"}`.
Explicit null requires an unguarded link. Omission leaves the guard unchecked.
Unknown evidence must remain distinguishable from an explicit mismatch.
For `incident_links`, setting `require_attached` also requires branch
equivalence with the two direct edges under the default orientation and
duplicate policies.

## Delivery and acceptance

| Task | Completion evidence |
| --- | --- |
| [#25 Inventory](https://github.com/zhongpeinan/ontolens/issues/25) | Reproducible five-family matrix with provenance and unresolved cells |
| [#26 Contract](https://github.com/zhongpeinan/ontolens/issues/26) | Reviewed bindings, exclusions, composition laws and default behavior |
| [#27 Identity and capabilities](https://github.com/zhongpeinan/ontolens/issues/27) | Isolate naming drift, incompatible keys, missing operators and a defect shared by all families |
| [#28 Relations](https://github.com/zhongpeinan/ontolens/issues/28) | Catch reversed roles, omitted Attached branches and changed guards even when parity passes |
| [#29 Query substitution](https://github.com/zhongpeinan/ontolens/issues/29) | Independent synthetic JS and Wasm fixtures, family reordering and opt-in IC replay |

Freeze the common contract after the inventory review. Run identity and
relation checks against that contract before evaluating the query templates.
Review which families promise grouping, which traversals are reversible and
whether a public field rename requires an alias. Keep runtime claims limited
to operations actually executed.
