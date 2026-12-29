"""python3 kit/new.py <name>: a new model folder copied from the example."""

import shutil
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from kit import common  # noqa: E402

name = common.check_name(sys.argv[1])
target = common.KIT / "models" / name
if target.exists():
    raise SystemExit(f"models/{name} already exists")
shutil.copytree(common.KIT / "models" / "example", target)
print(f"models/{name}: edit build.py, params.json and model.json, then make review MODEL={name}")
