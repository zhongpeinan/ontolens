///|
pub fn evaluate(
  index : @index.SemanticIndex,
  contract : Contract,
) -> ReadOnlyArray[Finding] {
  let findings = []
  for rule in contract.rules {
    let role = contract.roles[rule.role]
    if role.required_subjects.length() == role.exclusions.length() {
      findings.push(
        make_finding(
          rule,
          None,
          Fail,
          { "role": rule.role, "minimum_subjects": 1 },
          { "effective_subjects": 0 },
          Complete,
          [
            evidence_contract(
              @diagnostic.pointer_child(role.at, "required_subjects"),
              reason="empty_effective_role",
            ),
          ],
        ),
      )
    }
    let subjects = role.required_subjects.keys().collect()
    subjects.sort()
    for subject in subjects {
      let finding = match role.exclusions.get(subject) {
        Some(at) =>
          make_finding(
            rule,
            Some(subject),
            NotApplicable,
            { "role": rule.role },
            { "excluded": true },
            Complete,
            [evidence_contract(at)],
          )
        None => {
          let binding = role.bindings.get(subject)
          let finding = match rule.kind {
            AzCoverage(_) => eval_az_coverage(index, rule, subject, binding)
            AzParity(_) => eval_az_parity(index, rule, subject, binding)
            VendorGroupable =>
              eval_vendor_groupable(index, rule, subject, binding)
            KpiClock(_) => eval_kpi_clock(index, rule, subject, binding)
            PrimaryAttributionShape(_) =>
              eval_primary_attribution_shape(index, rule, subject, binding)
            RelationTargetGrain(_) =>
              eval_relation_target_grain(index, rule, subject, binding)
            KpiIdentity(_) => eval_kpi_identity(index, rule, subject, binding)
            TenantLineage(_) =>
              eval_tenant_lineage(index, rule, subject, binding)
            SampleStatistics(_) =>
              eval_sample_statistics(index, rule, subject, binding)
            DeviceIdentity(_) =>
              eval_device_identity(index, rule, subject, binding)
            DeviceProperty(_) =>
              eval_device_property(index, rule, subject, binding)
            EndpointBinding(_) =>
              eval_endpoint_binding(index, rule, subject, binding)
            AttachedEquivalence(_) =>
              eval_attached_equivalence(index, rule, subject, binding)
            QuerySubstitution(_) =>
              eval_query_substitution(index, rule, subject, binding)
          }
          let evidence = finding.evidence.iter().collect()
          evidence.push(evidence_contract(rule.at))
          evidence.push(evidence_contract(role.required_subjects[subject]))
          { ..finding, evidence: ordered_evidence(evidence), }
        }
      }
      findings.push(finding)
    }
  }
  ReadOnlyArray::from_array(findings)
}
