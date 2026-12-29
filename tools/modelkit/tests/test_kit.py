"""Runs inside the container (make test): the example builds, is reproducible, and a broken budget fails."""

import json
import shutil
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from kit import common  # noqa: E402


def build(name):
    return subprocess.run(
        ["blender", "--background", "--factory-startup", "-noaudio", "--python-exit-code", "1",
         "--python", str(common.KIT / "kit" / "build.py"), "--", name],
        capture_output=True, text=True,
    )


def expect(condition, message, output=""):
    if not condition:
        print(output)
        raise SystemExit("FAIL: " + message)
    print("ok:", message)


out = common.output_path("example", common.load_model("example"))
first = build("example")
expect(first.returncode == 0 and out.is_file(), "the example builds", first.stdout + first.stderr)
data = out.read_bytes()
expect(data[:4] == b"glTF", "the export is a binary glTF")
expect(build("example").returncode == 0 and out.read_bytes() == data, "building again gives the same bytes")

broken = common.KIT / "models" / "zz_broken"
try:
    shutil.copytree(common.KIT / "models" / "example", broken)
    model = json.loads((broken / "model.json").read_text())
    model["budgets"]["max_triangles"] = 1
    (broken / "model.json").write_text(json.dumps(model))
    result = build("zz_broken")
    expect(result.returncode != 0, "a broken budget fails the build", result.stdout + result.stderr)
    expect(not common.output_path("zz_broken", model).exists(), "and exports nothing")
finally:
    shutil.rmtree(broken, ignore_errors=True)
    shutil.rmtree(common.REVIEW / "zz_broken", ignore_errors=True)
