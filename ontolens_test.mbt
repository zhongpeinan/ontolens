///|
/// Blackbox coverage for the public greeting API.
test "greeting" {
  assert_eq(@ontolens.greeting(), "Hello, ontolens!")
}
