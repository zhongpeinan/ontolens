///|
/// Major Model IR protocol version supported by this validator.
pub let supported_major_version : Int32 = 1

///|
/// Typestate wrapper proving a `Snapshot` has passed structural validation.
///
/// Constructible only via `@validation.validate`. Does not imply membership
/// completeness: valid snapshots may contain `Partial`/`Unavailable` listings,
/// `Unavailable` facts, and unresolved references into incomplete listings.
#derive(Eq, Debug)
pub struct ValidatedSnapshot {
  snapshot : @model.Snapshot
}

///|
/// Exposes the underlying immutable `@model.Snapshot`.
pub fn ValidatedSnapshot::as_snapshot(
  self : ValidatedSnapshot,
) -> @model.Snapshot {
  self.snapshot
}

///|
/// Result of structural validation.
#derive(Eq, Debug)
pub enum ValidationOutcome {
  Valid(ValidatedSnapshot)
  Invalid(ReadOnlyArray[@diagnostic.Diagnostic])
}

///|
/// Returns `true` when validation succeeded.
pub fn ValidationOutcome::is_valid(self : ValidationOutcome) -> Bool {
  self is Valid(_)
}

///|
/// Returns the validated snapshot if valid, or `None` otherwise.
pub fn ValidationOutcome::snapshot(
  self : ValidationOutcome,
) -> ValidatedSnapshot? {
  match self {
    Valid(s) => Some(s)
    Invalid(_) => None
  }
}

///|
/// Returns validation diagnostics (empty when valid).
pub fn ValidationOutcome::diagnostics(
  self : ValidationOutcome,
) -> ReadOnlyArray[@diagnostic.Diagnostic] {
  match self {
    Valid(_) => ReadOnlyArray::from_array([])
    Invalid(diags) => diags
  }
}

///|
/// Validates the snapshot format, major version, and required feature tokens.
pub fn validate_header(
  format~ : String,
  version~ : @model.Version,
  requires~ : @model.TokenSet,
  supported_features~ : @model.TokenSet = @model.TokenSet::empty(),
) -> ReadOnlyArray[@diagnostic.Diagnostic] {
  let diags : Array[@diagnostic.Diagnostic] = []
  let root = @model.JsonPointer::root()
  if format != @model.snapshot_format {
    diags.push(
      @diagnostic.Diagnostic::error(
        stage=@diagnostic.Stage::Version,
        code="unsupported_format",
        path=@diagnostic.pointer_child(root, "format"),
        message="unsupported snapshot format: " + format,
      ),
    )
  }
  if version.major != supported_major_version {
    diags.push(
      @diagnostic.Diagnostic::error(
        stage=@diagnostic.Stage::Version,
        code="unsupported_major_version",
        path=@diagnostic.pointer_child(
          @diagnostic.pointer_child(root, "version"),
          "major",
        ),
        message="unsupported major version: " + version.major.to_string(),
      ),
    )
  }
  let req_ptr = @diagnostic.pointer_child(root, "requires")
  for i, req in requires.items {
    if !supported_features.contains(req) {
      diags.push(
        @diagnostic.Diagnostic::error(
          stage=@diagnostic.Stage::Version,
          code="unsupported_required_feature",
          path=@diagnostic.pointer_index(req_ptr, i),
          message="unsupported required feature: " + req,
        ),
      )
    }
  }
  ReadOnlyArray::from_array(diags)
}

///|
priv struct ValidateContext {
  snapshot : @model.Snapshot
  datasets_by_id : Map[@model.DatasetRef, @model.Dataset]
  dataset_fields : Map[@model.DatasetRef, Set[@model.FieldRef]]
  rel_ids : Set[@model.RelationRef]
  diags : Array[@diagnostic.Diagnostic]
}

///|
fn ValidateContext::emit(
  self : ValidateContext,
  code~ : String,
  path~ : @model.JsonPointer,
  subject~ : @model.ScopedRef,
  message~ : String,
) -> Unit {
  self.diags.push(
    @diagnostic.Diagnostic::error(
      stage=@diagnostic.Stage::Validate,
      code~,
      path~,
      subject~,
      message~,
    ),
  )
}

///|
fn ValidateContext::check_dataset_ref(
  self : ValidateContext,
  ds_ref : @model.DatasetRef,
  path : @model.JsonPointer,
  subject : @model.ScopedRef,
) -> Unit {
  if !self.datasets_by_id.contains(ds_ref) &&
    self.snapshot.datasets.is_complete() {
    self.emit(
      code="dangling_reference",
      path~,
      subject~,
      message="dataset reference does not exist in complete datasets listing: " +
        ds_ref.dataset_id,
    )
  }
}

///|
fn ValidateContext::check_field_ref(
  self : ValidateContext,
  field_ref : @model.FieldRef,
  path : @model.JsonPointer,
  subject : @model.ScopedRef,
) -> Unit {
  let owner_id = field_ref.owner()
  match self.datasets_by_id.get(owner_id) {
    Some(owner_ds) =>
      if owner_ds.fields.is_complete() {
        let found = match self.dataset_fields.get(owner_id) {
          Some(fields) => fields.contains(field_ref)
          None => false
        }
        if !found {
          self.emit(
            code="dangling_reference",
            path~,
            subject~,
            message="field reference does not exist in complete fields listing: " +
              owner_id.dataset_id +
              "." +
              field_ref.local_id,
          )
        }
      }
    None =>
      if self.snapshot.datasets.is_complete() {
        self.emit(
          code="dangling_reference",
          path~,
          subject~,
          message="field owner dataset does not exist in complete datasets listing: " +
            owner_id.dataset_id,
        )
      }
  }
}

///|
fn ValidateContext::check_relation_ref(
  self : ValidateContext,
  rel_ref : @model.RelationRef,
  path : @model.JsonPointer,
  subject : @model.ScopedRef,
) -> Unit {
  if !self.rel_ids.contains(rel_ref) && self.snapshot.relations.is_complete() {
    self.emit(
      code="dangling_reference",
      path~,
      subject~,
      message="relation reference does not exist in complete relations listing: " +
        rel_ref.relation_id,
    )
  }
}

///|
fn ValidateContext::validate_match_key(
  self : ValidateContext,
  key : @model.MatchKey,
  node_ptr : @model.JsonPointer,
  from_ds : @model.DatasetRef?,
  to_ds : @model.DatasetRef?,
  subject : @model.ScopedRef,
) -> Unit {
  match key {
    Eq(from~, to~) => {
      let from_ptr = @diagnostic.pointer_child(node_ptr, "from")
      match from_ds {
        Some(expected) if from.owner() != expected =>
          self.emit(
            code="invalid_owner",
            path=from_ptr,
            subject~,
            message="match key 'from' field must belong to relation source dataset " +
              expected.dataset_id,
          )
        _ => ()
      }
      self.check_field_ref(from, from_ptr, subject)

      let to_ptr = @diagnostic.pointer_child(node_ptr, "to")
      match to_ds {
        Some(expected) if to.owner() != expected =>
          self.emit(
            code="invalid_owner",
            path=to_ptr,
            subject~,
            message="match key 'to' field must belong to relation target dataset " +
              expected.dataset_id,
          )
        _ => ()
      }
      self.check_field_ref(to, to_ptr, subject)
    }
    And(inputs) | Or(inputs) => {
      let inputs_ptr = @diagnostic.pointer_child(node_ptr, "inputs")
      for i, child in inputs {
        self.validate_match_key(
          child,
          @diagnostic.pointer_index(inputs_ptr, i),
          from_ds,
          to_ds,
          subject,
        )
      }
    }
    Prefer(primary~, fallback~) => {
      let inputs_ptr = @diagnostic.pointer_child(node_ptr, "inputs")
      self.validate_match_key(
        primary,
        @diagnostic.pointer_index(inputs_ptr, 0),
        from_ds,
        to_ds,
        subject,
      )
      self.validate_match_key(
        fallback,
        @diagnostic.pointer_index(inputs_ptr, 1),
        from_ds,
        to_ds,
        subject,
      )
    }
    Opaque(_) => ()
  }
}

///|
fn ValidateContext::validate_guard(
  self : ValidateContext,
  guard_expr : @model.Guard,
  node_ptr : @model.JsonPointer,
  endpoint_a : @model.DatasetRef?,
  endpoint_b : @model.DatasetRef?,
  subject : @model.ScopedRef,
) -> Unit {
  match guard_expr {
    Comparison(operand~, ..) => {
      let op_ptr = @diagnostic.pointer_child(node_ptr, "operand")
      match (endpoint_a, endpoint_b) {
        (Some(ds_a), Some(ds_b)) =>
          if operand.owner() != ds_a && operand.owner() != ds_b {
            self.emit(
              code="invalid_owner",
              path=op_ptr,
              subject~,
              message="guard operand field must belong to one of the connected datasets",
            )
          }
        _ => ()
      }
      self.check_field_ref(operand, op_ptr, subject)
    }
    All(inputs) | Any(inputs) => {
      let inputs_ptr = @diagnostic.pointer_child(node_ptr, "inputs")
      for i, child in inputs {
        self.validate_guard(
          child,
          @diagnostic.pointer_index(inputs_ptr, i),
          endpoint_a,
          endpoint_b,
          subject,
        )
      }
    }
    Opaque(_) => ()
  }
}

///|
/// Validates structural well-formedness of `snapshot`, returning either a
/// `ValidatedSnapshot` typestate or deterministic diagnostics.
///
/// Only structural rules are checked: header compatibility, duplicate IDs,
/// member/expression ownership, and dangling references into `Complete` listings.
pub fn validate(
  snapshot : @model.Snapshot,
  supported_features~ : @model.TokenSet = @model.TokenSet::empty(),
) -> ValidationOutcome {
  let diags : Array[@diagnostic.Diagnostic] = []
  let header_diags = validate_header(
    format=snapshot.format,
    version=snapshot.version,
    requires=snapshot.requires,
    supported_features~,
  )
  for d in header_diags {
    diags.push(d)
  }

  let ctx : ValidateContext = {
    snapshot,
    datasets_by_id: Map([]),
    dataset_fields: Map([]),
    rel_ids: Set([]),
    diags,
  }

  let root = @model.JsonPointer::root()
  let datasets_ptr = @diagnostic.pointer_child(root, "datasets")
  let dim_ids : Set[@model.DimensionRef] = Set([])
  let meas_ids : Set[@model.MeasureRef] = Set([])

  // Pass 1: collect dataset & member IDs, check duplicates and local ownership.
  for i, ds in snapshot.datasets.items() {
    let ds_ptr = @diagnostic.pointer_index(
      @diagnostic.pointer_child(datasets_ptr, "items"),
      i,
    )
    let ds_ref = ds.scoped_ref()
    if ctx.datasets_by_id.contains(ds.id) {
      ctx.emit(
        code="duplicate_id",
        path=@diagnostic.pointer_child(ds_ptr, "id"),
        subject=ds_ref,
        message="duplicate dataset id: " + ds.id.dataset_id,
      )
    } else {
      ctx.datasets_by_id[ds.id] = ds
    }

    let field_set : Set[@model.FieldRef] = Set([])
    let fields_ptr = @diagnostic.pointer_child(
      @diagnostic.pointer_child(ds_ptr, "fields"),
      "items",
    )
    for j, field in ds.fields.items() {
      let f_ptr = @diagnostic.pointer_index(fields_ptr, j)
      let f_id_ptr = @diagnostic.pointer_child(f_ptr, "id")
      let f_ref = field.scoped_ref()
      if field.id.owner() != ds.id {
        ctx.emit(
          code="invalid_owner",
          path=f_id_ptr,
          subject=f_ref,
          message="field owner does not match enclosing dataset " +
            ds.id.dataset_id,
        )
      }
      if !field_set.insert_and_check(field.id) {
        ctx.emit(
          code="duplicate_id",
          path=f_id_ptr,
          subject=f_ref,
          message="duplicate field id: " + field.id.local_id,
        )
      }
    }
    if !ctx.dataset_fields.contains(ds.id) {
      ctx.dataset_fields[ds.id] = field_set
    }

    let dims_ptr = @diagnostic.pointer_child(
      @diagnostic.pointer_child(ds_ptr, "dimensions"),
      "items",
    )
    for j, dim in ds.dimensions.items() {
      let d_ptr = @diagnostic.pointer_index(dims_ptr, j)
      let d_id_ptr = @diagnostic.pointer_child(d_ptr, "id")
      let d_ref = dim.scoped_ref()
      if dim.id.owner() != ds.id {
        ctx.emit(
          code="invalid_owner",
          path=d_id_ptr,
          subject=d_ref,
          message="dimension owner does not match enclosing dataset " +
            ds.id.dataset_id,
        )
      }
      if !dim_ids.insert_and_check(dim.id) {
        ctx.emit(
          code="duplicate_id",
          path=d_id_ptr,
          subject=d_ref,
          message="duplicate dimension id: " + dim.id.local_id,
        )
      }
      match dim.source_field {
        Known(value=Some(src_field), ..) if src_field.owner() != ds.id =>
          ctx.emit(
            code="invalid_owner",
            path=@diagnostic.pointer_child(
              @diagnostic.pointer_child(d_ptr, "source_field"),
              "value",
            ),
            subject=d_ref,
            message="dimension source_field must belong to dataset " +
              ds.id.dataset_id,
          )
        _ => ()
      }
    }

    let meas_ptr = @diagnostic.pointer_child(
      @diagnostic.pointer_child(ds_ptr, "measures"),
      "items",
    )
    for j, meas in ds.measures.items() {
      let m_ptr = @diagnostic.pointer_index(meas_ptr, j)
      let m_id_ptr = @diagnostic.pointer_child(m_ptr, "id")
      let m_ref = meas.scoped_ref()
      if meas.id.owner() != ds.id {
        ctx.emit(
          code="invalid_owner",
          path=m_id_ptr,
          subject=m_ref,
          message="measure owner does not match enclosing dataset " +
            ds.id.dataset_id,
        )
      }
      if !meas_ids.insert_and_check(meas.id) {
        ctx.emit(
          code="duplicate_id",
          path=m_id_ptr,
          subject=m_ref,
          message="duplicate measure id: " + meas.id.local_id,
        )
      }
      match meas.anchor {
        Known(value=Some(anchor_field), ..) if anchor_field.owner() != ds.id =>
          ctx.emit(
            code="invalid_owner",
            path=@diagnostic.pointer_child(
              @diagnostic.pointer_child(m_ptr, "anchor"),
              "value",
            ),
            subject=m_ref,
            message="measure anchor field must belong to dataset " +
              ds.id.dataset_id,
          )
        _ => ()
      }
    }

    match ds.grain {
      Known(value=grain_fields, ..) => {
        let grain_val_ptr = @diagnostic.pointer_child(
          @diagnostic.pointer_child(ds_ptr, "grain"),
          "value",
        )
        for k, f_ref in grain_fields {
          if f_ref.owner() != ds.id {
            ctx.emit(
              code="invalid_owner",
              path=@diagnostic.pointer_index(grain_val_ptr, k),
              subject=ds_ref,
              message="grain field must belong to dataset " + ds.id.dataset_id,
            )
          }
        }
      }
      _ => ()
    }

    match ds.subjects {
      Known(value=bindings, ..) => {
        let subj_val_ptr = @diagnostic.pointer_child(
          @diagnostic.pointer_child(ds_ptr, "subjects"),
          "value",
        )
        for k, binding in bindings {
          match binding.field {
            Some(f_ref) if f_ref.owner() != ds.id =>
              ctx.emit(
                code="invalid_owner",
                path=@diagnostic.pointer_child(
                  @diagnostic.pointer_index(subj_val_ptr, k),
                  "field",
                ),
                subject=ds_ref,
                message="subject binding field must belong to dataset " +
                  ds.id.dataset_id,
              )
            _ => ()
          }
        }
      }
      _ => ()
    }
  }

  // Pass 2: check dataset-level dangling references.
  for i, ds in snapshot.datasets.items() {
    let ds_ptr = @diagnostic.pointer_index(
      @diagnostic.pointer_child(datasets_ptr, "items"),
      i,
    )
    let ds_ref = ds.scoped_ref()
    match ds.parent {
      Known(value=Some(parent_ds), ..) =>
        ctx.check_dataset_ref(
          parent_ds,
          @diagnostic.pointer_child(
            @diagnostic.pointer_child(ds_ptr, "parent"),
            "value",
          ),
          ds_ref,
        )
      _ => ()
    }
    match ds.grain {
      Known(value=grain_fields, ..) => {
        let grain_val_ptr = @diagnostic.pointer_child(
          @diagnostic.pointer_child(ds_ptr, "grain"),
          "value",
        )
        for k, f_ref in grain_fields {
          ctx.check_field_ref(
            f_ref,
            @diagnostic.pointer_index(grain_val_ptr, k),
            ds_ref,
          )
        }
      }
      _ => ()
    }
    match ds.subjects {
      Known(value=bindings, ..) => {
        let subj_val_ptr = @diagnostic.pointer_child(
          @diagnostic.pointer_child(ds_ptr, "subjects"),
          "value",
        )
        for k, binding in bindings {
          match binding.field {
            Some(f_ref) =>
              ctx.check_field_ref(
                f_ref,
                @diagnostic.pointer_child(
                  @diagnostic.pointer_index(subj_val_ptr, k),
                  "field",
                ),
                ds_ref,
              )
            None => ()
          }
        }
      }
      _ => ()
    }
    let dims_ptr = @diagnostic.pointer_child(
      @diagnostic.pointer_child(ds_ptr, "dimensions"),
      "items",
    )
    for j, dim in ds.dimensions.items() {
      match dim.source_field {
        Known(value=Some(src_field), ..) =>
          ctx.check_field_ref(
            src_field,
            @diagnostic.pointer_child(
              @diagnostic.pointer_child(
                @diagnostic.pointer_index(dims_ptr, j),
                "source_field",
              ),
              "value",
            ),
            dim.scoped_ref(),
          )
        _ => ()
      }
    }
    let meas_ptr = @diagnostic.pointer_child(
      @diagnostic.pointer_child(ds_ptr, "measures"),
      "items",
    )
    for j, meas in ds.measures.items() {
      match meas.anchor {
        Known(value=Some(anchor_field), ..) =>
          ctx.check_field_ref(
            anchor_field,
            @diagnostic.pointer_child(
              @diagnostic.pointer_child(
                @diagnostic.pointer_index(meas_ptr, j),
                "anchor",
              ),
              "value",
            ),
            meas.scoped_ref(),
          )
        _ => ()
      }
    }
  }

  // Pass 3: relations (duplicates, endpoints, key ownership/dangling, guard ownership/dangling).
  let rels_ptr = @diagnostic.pointer_child(
    @diagnostic.pointer_child(root, "relations"),
    "items",
  )
  for i, rel in snapshot.relations.items() {
    let rel_ptr = @diagnostic.pointer_index(rels_ptr, i)
    let rel_ref = rel.scoped_ref()
    if !ctx.rel_ids.insert_and_check(rel.id) {
      ctx.emit(
        code="duplicate_id",
        path=@diagnostic.pointer_child(rel_ptr, "id"),
        subject=rel_ref,
        message="duplicate relation id: " + rel.id.relation_id,
      )
    }
    let from_ds = rel.from.value()
    let to_ds = rel.to.value()
    match from_ds {
      Some(ds_id) =>
        ctx.check_dataset_ref(
          ds_id,
          @diagnostic.pointer_child(
            @diagnostic.pointer_child(rel_ptr, "from"),
            "value",
          ),
          rel_ref,
        )
      None => ()
    }
    match to_ds {
      Some(ds_id) =>
        ctx.check_dataset_ref(
          ds_id,
          @diagnostic.pointer_child(
            @diagnostic.pointer_child(rel_ptr, "to"),
            "value",
          ),
          rel_ref,
        )
      None => ()
    }
    match rel.key {
      Known(value=match_key, ..) =>
        ctx.validate_match_key(
          match_key,
          @diagnostic.pointer_child(
            @diagnostic.pointer_child(rel_ptr, "key"),
            "value",
          ),
          from_ds,
          to_ds,
          rel_ref,
        )
      _ => ()
    }
    match rel.guard_ {
      Known(value=Some(guard_expr), ..) =>
        ctx.validate_guard(
          guard_expr,
          @diagnostic.pointer_child(
            @diagnostic.pointer_child(rel_ptr, "guard"),
            "value",
          ),
          from_ds,
          to_ds,
          rel_ref,
        )
      _ => ()
    }
  }

  // Pass 4: links (duplicates, hub/participant, a_relation/z_relation, guard ownership/dangling).
  let links_ptr = @diagnostic.pointer_child(
    @diagnostic.pointer_child(root, "links"),
    "items",
  )
  let link_ids : Set[@model.LinkRef] = Set([])
  for i, link in snapshot.links.items() {
    let link_ptr = @diagnostic.pointer_index(links_ptr, i)
    let link_ref = link.scoped_ref()
    if !link_ids.insert_and_check(link.id) {
      ctx.emit(
        code="duplicate_id",
        path=@diagnostic.pointer_child(link_ptr, "id"),
        subject=link_ref,
        message="duplicate link id: " + link.id.link_id,
      )
    }
    let hub_ds = link.hub.value()
    let part_ds = link.participant.value()
    match hub_ds {
      Some(ds_id) =>
        ctx.check_dataset_ref(
          ds_id,
          @diagnostic.pointer_child(
            @diagnostic.pointer_child(link_ptr, "hub"),
            "value",
          ),
          link_ref,
        )
      None => ()
    }
    match part_ds {
      Some(ds_id) =>
        ctx.check_dataset_ref(
          ds_id,
          @diagnostic.pointer_child(
            @diagnostic.pointer_child(link_ptr, "participant"),
            "value",
          ),
          link_ref,
        )
      None => ()
    }
    match link.a_relation {
      Known(value=Some(rel_id), ..) =>
        ctx.check_relation_ref(
          rel_id,
          @diagnostic.pointer_child(
            @diagnostic.pointer_child(link_ptr, "a_relation"),
            "value",
          ),
          link_ref,
        )
      _ => ()
    }
    match link.z_relation {
      Known(value=Some(rel_id), ..) =>
        ctx.check_relation_ref(
          rel_id,
          @diagnostic.pointer_child(
            @diagnostic.pointer_child(link_ptr, "z_relation"),
            "value",
          ),
          link_ref,
        )
      _ => ()
    }
    match link.guard_ {
      Known(value=Some(guard_expr), ..) =>
        ctx.validate_guard(
          guard_expr,
          @diagnostic.pointer_child(
            @diagnostic.pointer_child(link_ptr, "guard"),
            "value",
          ),
          hub_ds,
          part_ds,
          link_ref,
        )
      _ => ()
    }
  }

  if ctx.diags.is_empty() {
    Valid({ snapshot, })
  } else {
    Invalid(ReadOnlyArray::from_array(ctx.diags))
  }
}
