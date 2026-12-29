"""citygen's command line (headless mode). Run: make tool ARGS="--help".

    build     OSM -> base -> package             (downloads once, cached in cities/<id>/source/)
    export    base + overrides.json -> package   (offline)
    import    add Spanish Catastro buildings or Overture places to a city, then rebuild it
    poi       list / add / move / remove points of interest in overrides.json
    spawn     move the start point
    edit      the web editor: map, missions, conversations, story, translations, new areas (make citygen-edit [CITY=<id>])
    validate  check a package;  testtown  write the hand-made test map;  bruma  write the shipped city
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

from citygen import __version__, bruma, crosswalks, overrides, pipeline, signals, testtown
from citygen.steps import catastro, places
from citygen.package import CITY_ID_RE, validate_package

ID_RE = CITY_ID_RE


def _bbox(text: str) -> tuple[float, float, float, float]:
    try:
        s, w, n, e = (float(v) for v in text.split(","))
    except ValueError:
        raise argparse.ArgumentTypeError("bbox must be south,west,north,east in degrees")
    if not (-90 <= s < n <= 90 and -180 <= w < e <= 180):
        raise argparse.ArgumentTypeError("bbox must have south < north and west < east, in degrees")
    return s, w, n, e


def _xz(text: str) -> list[float]:
    try:
        x, z = (float(v) for v in text.split(","))
    except ValueError:
        raise argparse.ArgumentTypeError("position must be x,z in metres")
    return [x, z]


def _city_id(text: str) -> str:
    if not ID_RE.match(text):
        raise argparse.ArgumentTypeError("city id: lowercase letters, digits, - and _")
    return text


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="citygen", description="Turns OpenStreetMap data into city packages for the game.")
    parser.add_argument("--version", action="version", version=f"%(prog)s {__version__}")
    parser.add_argument("--root", type=Path, default=Path("cities"), help="folder holding the city packages (default: cities)")
    sub = parser.add_subparsers(dest="command", required=True)

    b = sub.add_parser("build", help="generate a city from OpenStreetMap")
    area = b.add_mutually_exclusive_group(required=True)
    area.add_argument("--city", help="place name, e.g. 'Gràcia, Barcelona' (looked up on Nominatim)")
    area.add_argument("--bbox", type=_bbox, help="south,west,north,east in degrees")
    b.add_argument("--id", type=_city_id, required=True, help="package folder name, e.g. gracia")
    b.add_argument("--name", help="display name (default: --city or the id)")
    b.add_argument("--osm-file", type=Path, help="read this file instead of downloading: Overpass JSON, or an OSM extract (.osm.pbf, .osm)")
    b.add_argument("--geofabrik", metavar="REGION", help="use the Geofabrik extract of REGION (e.g. europe/spain/cataluna) for whole cities; downloaded once into cities/_downloads/")
    b.add_argument("--refresh", action="store_true", help="download again even if cached")
    b.add_argument("--force", action="store_true", help="build another area over a city that has edits (they will be out of place)")
    b.add_argument("--blank", action="store_true", help="no OpenStreetMap data: an empty city of the --bbox to design by hand in the editor")

    e = sub.add_parser("export", help="apply overrides.json and write the package (offline)")
    e.add_argument("id", type=_city_id)

    imp = sub.add_parser("import", help="add open data that OpenStreetMap lacks to a built city")
    imp.add_argument("id", type=_city_id)
    imp.add_argument("source", choices=["catastro", "places"], help="Spanish Catastro buildings, or Overture Maps places")
    imp.add_argument("--municipality", action="append", default=[], metavar="CODE",
                     help="catastro: 5-digit municipality code, e.g. 14007 (repeat for several)")
    imp.add_argument("--remove", action="store_true", help="drop this data again and rebuild")

    poi = sub.add_parser("poi", help="points of interest in overrides.json")
    poi_sub = poi.add_subparsers(dest="action", required=True)
    p_list = poi_sub.add_parser("list")
    p_list.add_argument("id", type=_city_id)
    p_add = poi_sub.add_parser("add")
    p_add.add_argument("id", type=_city_id)
    p_add.add_argument("--type", required=True, help="police, hospital, safehouse, ... or your own (lowercase)")
    p_add.add_argument("--name", required=True)
    p_add.add_argument("--at", type=_xz, required=True, help="x,z in metres")
    p_add.add_argument("--price", type=int, help="safehouse: price in dollars (none: free from the start)")
    p_add.add_argument("--slots", type=int, help="safehouse: cars its garage holds (default 3)")
    p_move = poi_sub.add_parser("move")
    p_move.add_argument("id", type=_city_id)
    p_move.add_argument("poi")
    p_move.add_argument("--at", type=_xz, required=True)
    p_rm = poi_sub.add_parser("remove")
    p_rm.add_argument("id", type=_city_id)
    p_rm.add_argument("poi")

    sp = sub.add_parser("spawn", help="set the start point in overrides.json")
    sp.add_argument("id", type=_city_id)
    sp.add_argument("--at", type=_xz, required=True)
    sp.add_argument("--heading", type=float, default=0.0, help="degrees, 0 = north, positive turns left")

    sg = sub.add_parser("signals", help="place traffic lights automatically at busy junctions (overrides.json)")
    sg.add_argument("id", type=_city_id)
    sg.add_argument("--min-degree", type=int, help="fewest roads at a junction (default 3)")
    sg.add_argument("--min-width", type=float, help="a junction needs a road this wide (m) unless 4-way or on an avenue (default 8)")
    sg.add_argument("--spacing", type=float, help="fewest metres between two lights (default 80)")
    sg.add_argument("--max", type=int, dest="max_count", help="at most this many lights")
    sg.add_argument("--clear", action="store_true", help="remove the automatic lights again")
    sg.add_argument("--dry-run", action="store_true", help="only say how many, change nothing")

    cw = sub.add_parser("crosswalks", help="place zebra crossings automatically at junctions (overrides.json)")
    cw.add_argument("id", type=_city_id)
    cw.add_argument("--min-degree", type=int, help="fewest roads at a junction (default 3)")
    cw.add_argument("--min-width", type=float, help="a junction needs a road this wide (m) unless it has traffic lights (default 8)")
    cw.add_argument("--spacing", type=float, help="fewest metres between two crossings (default 6)")
    cw.add_argument("--max", type=int, dest="max_count", help="at most this many crossings")
    cw.add_argument("--clear", action="store_true", help="remove the automatic crossings again")
    cw.add_argument("--dry-run", action="store_true", help="only say how many, change nothing")

    ed = sub.add_parser("edit", help="web editor (map, missions, conversations, story, translations, new areas)")
    ed.add_argument("id", type=_city_id, nargs="?", help="city to open (default: none: pick one or create a New area in the page)")
    ed.add_argument("--host", default="127.0.0.1")
    ed.add_argument("--port", type=int, default=8765)
    ed.add_argument("--missions", type=Path, default=Path("missions"), help="folder of generic mission packs (default: missions)")

    town = sub.add_parser("testtown", help="write the hand-designed test map package")
    town.add_argument("--out", type=Path, default=Path("cities/testtown"))

    invented = sub.add_parser("bruma", help="write Port Bruma, the invented city the game ships")
    invented.add_argument("--out", type=Path, default=Path("cities/bruma"))

    check = sub.add_parser("validate", help="check a city package")
    check.add_argument("package", type=Path)
    return parser


def _summary(result: dict) -> None:
    for line in result.get("log", []):
        print(line)
    c = result["counts"]
    print(f"{c['chunks']} chunks, {c['roads']} roads, {c['buildings']} buildings, {c['areas']} areas, "
          f"{c['anchors']} anchors, {c['ramps']} ramps, {c.get('props', 0)} props")


def _import_command(args, out: Path) -> int:
    base = pipeline.load_base(out)
    if args.remove:
        for path in catastro.cache_dir(out).glob("*.zip") if args.source == "catastro" else [places.cache_path(out)]:
            path.unlink(missing_ok=True)
    elif args.source == "catastro":
        if not args.municipality:
            raise ValueError("catastro needs --municipality CODE (5 digits, listed in the Catastro's INSPIRE download)")
        for path in catastro.download(out, args.municipality):
            print(f"downloaded {path}")
    else:
        found = places.download(out, tuple(base["source"]["bbox"]))
        licences = sorted({name for p in found for name in p["licenses"]})
        print(f"downloaded {len(found)} places (licences: {', '.join(licences)})")
    _summary(pipeline.rebuild(out))
    return 0


def _poi_command(args, out: Path) -> int:
    path = out / "overrides.json"
    ov = overrides.load(path)
    if args.action == "list":
        city = overrides.apply(pipeline.load_base(out), ov)
        for a in city["anchors"]:
            print(f"{a['id']:>14}  {a['type']:<10} {a['position'][0]:>9.1f},{a['position'][1]:<9.1f} {a['name']}")
        return 0
    if args.action == "add":
        pid = overrides.next_id(ov, "p")
        poi = {"id": pid, "type": args.type, "name": args.name, "position": args.at}
        for key in ("price", "slots"):
            if getattr(args, key) is not None:
                poi[key] = getattr(args, key)
        ov["pois"].append(poi)
        print(f"added {pid}")
    else:
        added = next((p for p in ov["pois"] if p["id"] == args.poi), None)
        # Feature edits reach every layer: anything but a point of interest here would move or delete the wrong thing.
        if not added and args.poi not in {a["id"] for a in overrides.apply(pipeline.load_base(out), ov)["anchors"]}:
            raise ValueError(f"no point of interest {args.poi!r}: see `citygen poi list`")
        if args.action == "move":
            if added:
                added["position"] = args.at
            else:
                ov["features"].setdefault(args.poi, {})["position"] = args.at
        elif added:
            ov["pois"].remove(added)
        else:
            ov["features"].setdefault(args.poi, {})["delete"] = True
    overrides.save(path, ov)
    print("saved overrides.json; run `citygen export` to update the package")
    return 0


def _signals_command(args, out: Path) -> int:
    path = out / "overrides.json"
    ov = overrides.load(path)
    if args.clear:
        ov["signals"] = {**ov.get("signals", {}), "auto": []}
        overrides.save(path, ov)
        print("removed the automatic traffic lights; run `citygen export` to update the package")
        return 0
    points = signals.suggest(pipeline.load_base(out), ov, min_degree=args.min_degree, min_width=args.min_width,
                             spacing=args.spacing, max_count=args.max_count)
    print(f"{len(points)} traffic lights")
    if args.dry_run:
        return 0
    ov["signals"] = {**ov.get("signals", {}), "auto": points}
    overrides.save(path, ov)
    print("saved overrides.json; run `citygen export` to update the package")
    return 0


def _crosswalks_command(args, out: Path) -> int:
    path = out / "overrides.json"
    ov = overrides.load(path)
    if args.clear:
        ov["crossings"] = {"auto": []}
        overrides.save(path, ov)
        print("removed the automatic crossings; run `citygen export` to update the package")
        return 0
    props = crosswalks.suggest(pipeline.load_base(out), ov, min_degree=args.min_degree, min_width=args.min_width,
                               spacing=args.spacing, max_count=args.max_count)
    print(f"{len(props)} crossings")
    if args.dry_run:
        return 0
    ov["crossings"] = {"auto": props}
    overrides.save(path, ov)
    print("saved overrides.json; run `citygen export` to update the package")
    return 0


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    try:
        return _run(args)
    except (ValueError, LookupError, FileNotFoundError, OSError) as e:
        print(f"citygen: {e}", file=sys.stderr)
        return 1


def _run(args) -> int:
    if args.command == "testtown":
        for path in testtown.generate(args.out):
            print(f"wrote {path}")
        return 0
    if args.command == "bruma":
        for path in bruma.generate(args.out):
            print(f"wrote {path}")
        return 0
    if args.command == "validate":
        errors = validate_package(args.package)
        for e in errors:
            print(e, file=sys.stderr)
        print("valid" if not errors else f"{len(errors)} problem(s)")
        return 0 if not errors else 1
    if args.command == "edit":
        from citygen.editor.server import serve
        if args.id and not (args.root / args.id / "city.json").is_file():
            print(f"no city {args.id!r} in {args.root}: build it first, or start without an id and use New area", file=sys.stderr)
            return 2
        serve(args.root / args.id if args.id else None, args.host, args.port, args.missions, root=args.root)
        return 0
    out = args.root / args.id
    if args.command == "build":
        _summary(pipeline.build(out, args.id, name=args.name, bbox=args.bbox, city_name=args.city,
                                osm_file=args.osm_file, refresh=args.refresh, geofabrik=args.geofabrik, blank=args.blank, force=args.force))
        return 0
    if args.command == "import":
        return _import_command(args, out)
    if args.command == "export":
        _summary(pipeline.export(out))
        return 0
    if args.command == "poi":
        return _poi_command(args, out)
    if args.command == "signals":
        return _signals_command(args, out)
    if args.command == "crosswalks":
        return _crosswalks_command(args, out)
    if args.command == "spawn":
        ov = overrides.load(out / "overrides.json")
        ov["spawn"] = {"position": [args.at[0], 1.0, args.at[1]], "heading_deg": args.heading}
        overrides.save(out / "overrides.json", ov)
        print("saved overrides.json; run `citygen export` to update the package")
        return 0
    return 2
