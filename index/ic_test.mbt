///|
/// The opt-in fixture is read only in the JS smoke test. Compile the module
/// to extract metadata without instantiating it or running guest code.
extern "js" fn ic_fixture() -> String =
  #| () => {
  #|   const path = process.env.ONTOLENS_IC_WASM;
  #|   if (!path) return "";
  #|   const bytes = process.getBuiltinModule("node:fs").readFileSync(path);
  #|   const module = new WebAssembly.Module(bytes);
  #|   const sections = WebAssembly.Module.customSections(module, "telora.build.information");
  #|   if (sections.length !== 1) throw new Error("Expected one Telora section");
  #|   const sha256 = process.getBuiltinModule("node:crypto")
  #|     .createHash("sha256").update(bytes).digest("hex");
  #|   return sha256 + new TextDecoder("utf-8", { fatal: true }).decode(sections[0]);
  #| }

///|
test "opt-in IC adapter, validation and index agree with a snapshot scan" {
  let fixture = ic_fixture()
  if fixture.is_empty() {
    return
  }
  let sha256 = fixture[0:64].to_owned()
  let section = fixture[64:].to_owned()
  guard @telora.adapt_telora_str(section, sha256~) is Adapted(validated) else {
    fail("IC Telora fixture failed adaptation or validation")
  }
  let snapshot = validated.as_snapshot()
  assert_true(!snapshot.datasets.is_empty())
  assert_true(!snapshot.relations.is_empty())
  assert_matches_scan(@index.SemanticIndex::new(validated), snapshot)
}
