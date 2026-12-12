import json
import sys
from pathlib import Path

from wasmtime import Config, Engine, Store, WasmtimeError
from wasmtime.component import Component, Linker, ResourceAny

out = Path(sys.argv[1])
fixture = json.loads((out / "cases.json").read_text())
config = Config()
config.macos_use_mach_ports = False
engine = Engine(config)
store = Store(engine)
component = Component.from_file(engine, out / "inspection.wasm")
instance = Linker(engine).instantiate(store, component)
interface = instance.get_export_index(store, "ontolens:research/inspection")
assert interface is not None


def bind(name):
    index = instance.get_export_index(store, name, interface)
    assert index is not None
    function = instance.get_func(store, index)
    assert function is not None

    def call(*args):
        result = function(store, *args)
        function.post_return(store)
        return result

    return call


load = bind("load")
overview = bind("[method]session.overview")
lookup = bind("[method]session.lookup")
session = load(*fixture["args"])
assert isinstance(session, ResourceAny) and session.owned
for case in fixture["expectedCases"]:
    if case["kind"] == "overview":
        result = overview(session)
    else:
        result = lookup(session, case["kind"], case["id"]).payload
    assert json.loads(result) == case["inspection"]
for case in fixture["expectedErrors"]:
    result = load(*case["args"])
    assert isinstance(result, str)
    assert json.loads(result) == case["diagnostics"]
other = load(*fixture["args"])
session.drop(store)
assert json.loads(overview(other)) == fixture["expectedCases"][0]["inspection"]
other.drop(store)
for _ in range(1_000):
    handle = load(*fixture["args"])
    overview(handle)
    handle.drop(store)
try:
    overview(session)
except WasmtimeError:
    pass
else:
    raise AssertionError("Expected a dropped resource to reject queries")
print("Wasmtime matches #5 inspection evidence and load diagnostics, rejects use after disposal")
