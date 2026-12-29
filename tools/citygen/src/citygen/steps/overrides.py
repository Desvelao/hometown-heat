"""Stage 9 (run before writing): applies cities/<id>/overrides.json to the generated base, then brings the props that
follow roads and parks (lamps, park trees) in line with the edits."""
from citygen import overrides
from citygen.steps import props


def run(ctx: dict) -> None:
    ov = overrides.load(ctx["out"] / "overrides.json")
    errors = overrides.validate(ov)
    if errors:
        raise ValueError("overrides.json:\n  " + "\n  ".join(errors))
    city, warnings = overrides.apply_with_warnings(ctx["base"], ov)
    props.regenerate(city, ctx["base"], ov)
    warnings += props.apply_edits(city, ov)
    for p in city["props"]:
        del p["id"]  # the editor's, not the package's
    ctx["city_data"] = city
    ctx.setdefault("log", []).extend(f"warning: {w}" for w in warnings)
