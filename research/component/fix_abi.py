"""Work around wit-bindgen 0.64.1 omitting frees for indirect result storage."""
import re
import sys
from pathlib import Path

source = Path(sys.argv[1])
code = source.read_text()
pattern = r"(pub fn wasmExport\w+PostReturn\(p0 : Int\) -> Unit \{\n.*?)\n\}"

def free_return_area(match):
    return match[1].rstrip() + "\n      mbt_ffi_free(p0)\n}"

if code.count("let return_area = mbt_ffi_malloc(") != 3:
    raise RuntimeError("Unexpected wit-bindgen return-area allocation count")
code, fixed = re.subn(pattern, free_return_area, code, flags=re.DOTALL)
if fixed != 3:
    raise RuntimeError("Unexpected wit-bindgen post-return count")
source.write_text(code)
