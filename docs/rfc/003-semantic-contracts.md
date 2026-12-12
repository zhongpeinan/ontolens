# RFC 003 — Semantic contracts and invariant evaluation

- **Status** — Reviewed for initial implementation
- **Depends on** — [RFC 001](001-architecture.md), [RFC 002](002-model-ir.md)
- **Tracking issue** — [OL-011](https://github.com/zhongpeinan/ontolens/issues/8)

## Summary

A domain contract declares which datasets must satisfy obligations and how the verifier should resolve their model members. The verifier evaluates those obligations against a validated semantic index and reports what published evidence establishes for each subject.

## Motivation

A contract must contain at least one rule. An empty rule set is a configuration error at `/rules`. The version must equal 1 without decimal rounding. Reject lossy versions at `/version` before evaluating findings.

If removing both physical link endpoints also removes a dataset from the input to a parity check, a broken model can appear to pass. A vendor dimension or clock can disappear in the same way. Explicit subject inventories keep obligations in scope when their members disappear. Evidence-aware evaluation also lets an observed endpoint establish existence when an adapter publishes only part of the edge inventory.

## Guide-level explanation

The domain owns role identifiers, required dataset IDs, exclusions, member bindings and rule parameters. A role may cover several device families. Each binding belongs to one dataset in its role and its dimension identifiers are local to that dataset. Adding a family requires adding its dataset ID to the required inventory and declaring any relevant scoped bindings.

Exclusions explicitly identify required subjects outside the scope of a role's rules. Each excluded subject produces a `not_applicable` finding. An empty effective inventory also produces a role-level `fail` finding with a null subject. This applies both to an initially empty role and to a role whose exclusions cover its entire required inventory. A missing member binding on an applicable subject produces a `fail` finding supported by contract evidence.

### Complete JSON example

The A/Z rules share a participant role and hub. The vendor and KPI clock rules share a device role but use separate dimension bindings.

```json
{
  "format": "ontolens.contract",
  "version": 1,
  "roles": [
    {"id": "link_participants", "required_subjects": ["device"]},
    {
      "id": "device_family",
      "required_subjects": ["device"],
      "bindings": [
        {"dataset": "device", "vendor_dimension": "manufacturer", "clock_dimension": "timestamp"}
      ]
    }
  ],
  "rules": [
    {"id": "endpoint_exists", "role": "link_participants", "kind": "az_coverage",
     "hub": "physical_link", "a_role": "a_end", "z_role": "z_end"},
    {"id": "endpoint_parity", "role": "link_participants", "kind": "az_parity",
     "hub": "physical_link", "a_role": "a_end", "z_role": "z_end",
     "field_pairs": [{"a": "a_device_id", "z": "z_device_id"}]},
    {"id": "vendor", "role": "device_family", "kind": "vendor_groupable"},
    {"id": "clock", "role": "device_family", "kind": "kpi_clock",
     "required_operators": ["eq", "gte"]}
  ]
}
```

## Reference-level explanation

### Contract validation

The versioned JSON object contains role and rule arrays. Identifiers are nonempty strings and compared exactly. Roles require an explicit `required_subjects` array. Omitted `exclusions` and `bindings` default to empty. Rules reference a declared role. The `required` flag defaults to true. Validate shape, known keys, supported rule kinds, unique IDs, unique per-role subject and binding keys, and role membership for excluded or bound datasets. A/Z role tags differ and hub-local field pairs define a disjoint involution. The required operator list is a nonempty set. Malformed contracts produce diagnostics with a code, JSON Pointer and message.

### Verdicts and evidence

| Verdict | Meaning | Example |
| --- | --- | --- |
| `pass` | Available evidence establishes the obligation | An observed endpoint witnesses existence |
| `fail` | Available evidence establishes a violation | A known false groupability flag, a missing member binding, or no endpoints in a complete inventory |
| `unknown` | Available evidence leaves the obligation unresolved | An endpoint lookup misses in a partial inventory or an operator fact is unavailable |
| `not_applicable` | The contract excludes this subject | An explicit exclusion supplies the evidence |

An existential check passes as soon as a known witness exists. Without a witness it fails only if the inventory is complete and every item is known to fail. A universal check fails as soon as a known counterexample exists. Without a counterexample it passes only if the inventory is complete and every item is known to pass. A complete empty inventory satisfies the generic universal predicate and fails the generic existential predicate. The role-level check applies before either quantifier and catches a missing effective required inventory.

Coverage reflects the relevant observations, including unavailable facts, and can be partial even for a decisive verdict. Distinguish inventory absence from an unresolved lookup. A matching ID found in a partial listing establishes presence. A miss in a partial listing leaves presence unknown. A complete listing and a failed lookup establish absence. Report contract and model JSON pointers together with any reasons for unresolved evidence. Model pointers refer to the source observation identified by the adapter.

### A/Z evaluation scope

Both A/Z rules accept an optional `scope`. The default `"model"` asks about
the entire model and inherits the source inventory's coverage. Use
`"published"` on both rules to check the direct endpoints in one artifact.
The Telora v1 adapter reads every record of the required
`capabilities.relations` array. Within this scope the verifier can enumerate
that array exhaustively even when the producer gives no completeness
guarantee for the underlying model (`partial` with reason `unsupported`).
Other profiles and reasons retain their original coverage. The original
inventory evidence stays in the finding and `expected.scope` records the
published scope. A pass applies only to the artifact identified by the digest.

An alternative with compatible choices has roles on its branches and no
single direct role. Its choices do not increase direct endpoint counts.
Unresolved membership still prevents an exhaustive comparison. Missing key
or cardinality facts can leave parity unknown even when the counts match.
Checking the union of the branches or runtime traversal requires separate tests.

### Built-in obligations

- A/Z coverage asks whether each required participant has at least one qualifying published endpoint for the configured hub. One observed endpoint suffices even with partial coverage.
- A/Z parity compares the multisets of published A and Z relationship signatures under a swap. Direction, ownership, endpoint cardinalities, ordered match-key expressions and auxiliary predicates participate. Field correspondence is scoped to the hub. Duplicate signatures retain multiplicity. Missing Z or an extra copy of A is conclusive with complete relevant observations. With partial coverage an unmatched signature may have an unobserved counterpart, so parity can remain unknown. Both inventories empty can satisfy parity while endpoint coverage fails.
- Vendor groupability resolves the bound dimension and checks its observed groupability. A complete listing proves absence when the dimension is missing. A partial listing leaves a miss unknown. A known false flag fails and a known true flag passes.
- KPI clock operators require a direct, filterable, non-computed and unbucketed dimension sourced from the declared clock field of the same dataset. The Telora v1 clock payload names the local field. DateTimeUtc accepts a temporal or Text output and EpochMillis accepts its nominal or Integer representation. Known mismatches and known null clocks or sources fail. Unsupported profiles and unavailable prerequisites yield unknown. Older snapshots may omit the optional dimension fact `computed`, leaving raw status unknown. Once identity and type are established, the known operator set must contain every required operator. Additional operators are allowed.
- Primary attribution shape (`primary_attribution_shape`) binds a target dataset's `primary_relation` and checks that it connects the configured `source` dataset to the subject, declares a functional target cardinality (`one` or `zero_or_one`), does not use `Or` in its match key, and (when `require_guard` is true) carries a non-null guard predicate. Missing relations fail under a complete relation listing and remain unknown under partial coverage.
- Relation target grain (`relation_target_grain`) checks `relations` (or `primary_relation`) on either the `subject` side or the `counterpart` side, expanding every branch of `And`, `Or`, and `Prefer` match expressions to verify that each branch's target-side fields cover the target dataset's non-empty, non-null `grain`. Any branch with an `Opaque` match node remains unresolved (`unknown`) while deterministic non-covering branches fail.
- KPI identity (`kpi_identity`) binds `resource_field` (and optionally `tenant_field`) to verify a non-empty, non-null `grain` containing both the resource field and declared `clock` field, optional rejection of redundant tenant fields in `grain` (`forbid_tenant_in_grain`), and separation of `group_identity` (required non-null for single-subject datasets, allowed null for multi-subject polymorphic datasets, and free of `clock` and `tenant_field` in both `fields` and `attributes`).
- Tenant lineage (`tenant_lineage`) checks host-authoritative tenant reachability (`KPI -> Host -> tenant_dataset`, using existential quantification across incoming and outgoing host edges so a witness passes even under partial relation inventories) via `require_host_path` and bound `relations`, and optionally checks that `tenant_dimension` is `filterable` via `require_tenant_filterable`.
- Sample statistics (`sample_statistics`) binds `sample_field` and inspects `Dataset.samples` directly (independent of `capabilities.measures`) for `required_primary` and `required_summaries`. When `"Latest"` is required, it also checks deterministic `Latest` prerequisites: a declared UTC `clock` field (`time.semantics == "Utc"`) and a non-empty, non-null `grain`.

The current Telora adapter reports partial dataset and relationship inventories, and some tags or facts may be unavailable. The initial IC artifact can demonstrate positive witnesses. Complete Model IR mutation fixtures establish negative cases that require a closed inventory. Static checks cover published structure. Runtime neighbor traversal and KPI execution require their own tests.

### Example finding

If the required device's model inventory is partial and the configured vendor dimension was unobserved, the vendor rule in the example contract emits the following finding. Here the model evidence points to the observed dataset inventory.

```json
{
  "rule": "vendor",
  "subject": ["dataset", "device"],
  "verdict": "unknown",
  "required": true,
  "expected": {"dimension": "manufacturer", "groupable": true},
  "observed": {"status": "unobserved"},
  "coverage": "partial",
  "evidence": [
    {"source": "contract", "path": "/roles/1/required_subjects/0"},
    {"source": "contract", "path": "/rules/2"},
    {"source": "model", "path": "/datasets", "reason": "omitted"}
  ]
}
```

### Library and CLI handoff

`parse_contract(String)` returns `Parsed(Contract)` or `Invalid(ReadOnlyArray[ContractDiagnostic])`. `evaluate(SemanticIndex, Contract)` is pure and returns findings. Each finding contains the rule ID, dataset scoped reference or null, verdict, required flag, expected and observed JSON, coverage and evidence. Evidence items identify a model or contract source, a JSON Pointer and an optional reason. Sort findings by rule ID then subject ID, with null first, and sort evidence by source, pointer and reason. String ordering is UTF-8 byte order.

The CLI uses the same findings for text and JSON reports. A report includes `source`, `findings` and `blocking`. Exit 0 indicates no blocking findings. Exit 1 indicates at least one required `fail` or `unknown`, including unknown-only results. Exit 2 indicates an input or execution error.

Handoff fixtures exercise a published Telora witness, complete matching and mutated A/Z multisets, absent and partially observed vendor bindings, an unavailable clock, a removed operator, a deleted member binding, the empty role, and an invalid contract. Reordering input rules and subjects must preserve finding order for equivalent inputs. Evidence pointers continue to refer to the original input locations.

## Review decisions

The implementation review approved independent role inventories, dataset-scoped bindings, four verdicts, and blocking required unknowns. Required roles with an empty effective inventory fail at role scope. The library consumes the validated index and keeps contract parsing diagnostics outside the result stream. The CLI computes blocking from the same findings it renders.

The initial release uses built-in rules. A rule DSL, waiver model, solver integration and runtime invariants are deferred.
