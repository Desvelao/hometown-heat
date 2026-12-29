"""citygen's web map editor: a small HTTP server (standard library only) plus a static page.

The page works in latitude/longitude (for the map and the optional OSM background); this server converts
to and from the package's metres, and runs the same overrides and export code as the CLI, so the editor
can never write something the headless mode would not. Overrides keys the page does not convert (such as
`road_scale`) pass through untouched.

    GET  /                  the editor page (the shell: one tab per module)
    GET  /api/modules       the modules this server runs ([{name, title, needs_city}]), the open city and every city
    POST /api/cities/open   open another city: every module follows (editor/workspace.py)

The server is a shell: each module (a `Module`) brings its own routes, and the page brings one panel per module
(`data-module="<name>"` in index.html, its script in static/). The map module's routes:

    GET  /api/city          meta, overrides and the merged city (lat/lon)
    POST /api/preview       overrides (lat/lon) -> merged city (lat/lon), nothing saved
    PUT  /api/overrides     validate and save overrides.json
    POST /api/export        save, then write the package; returns counts
"""
from __future__ import annotations

import copy
import ipaddress
import json
import mimetypes
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit

from citygen import crosswalks, overrides, pipeline, signals
from citygen.editor import places
from citygen.editor.module import CityRef, Module, Route, Unavailable, city_path
from citygen.geo import LocalProjection
from citygen.package import ANCHOR_TYPES, AREA_KINDS, BUILDING_KINDS, PROP_TYPES, ROAD_KINDS
from citygen.steps import props
from citygen.steps.buildings import DEFAULT_HEIGHT
from citygen.steps.roads import DEFAULT_WIDTH

STATIC = Path(__file__).parent / "static"
GEOMETRY = ("points", "footprint", "polygon")                                     # a reshaped feature's new outline
DRAWN = {"roads": "points", "buildings": "footprint", "areas": "polygon"}        # what you drew, and where its outline is


class Editor(Module):
    """The map module: the open city, its base and its projection (read when first needed, again if the city changes)."""

    name = "map"
    title = "Map"

    def routes(self) -> dict[tuple[str, str], Route]:
        return {
            ("GET", "/api/city"): lambda _body: self.state(),
            ("POST", "/api/preview"): self.preview,
            ("PUT", "/api/overrides"): self.save,
            ("POST", "/api/export"): self.export,
            ("POST", "/api/signals/auto"): self.auto_signals,
            ("POST", "/api/crosswalks/auto"): self.auto_crosswalks,
        }

    def __init__(self, city: CityRef):
        self._city = city
        self._bound = None  # (folder, base.json mtime, base, projection) of the city it last loaded

    def _load(self) -> tuple:
        path = city_path(self._city)
        if path is None:
            raise Unavailable("no city is open: open one from the menu, or create one in New area")
        base_file = pipeline.base_path(path)
        if not base_file.exists():
            raise Unavailable(f"{path.name} has no OSM source (a hand-made city?): the map tab cannot edit it")
        stamp = base_file.stat().st_mtime_ns
        if self._bound is None or self._bound[:2] != (path, stamp):
            base = pipeline.load_base(path)
            lat0, lon0 = base["source"]["origin"]
            self._bound = (path, stamp, base, LocalProjection(lat0, lon0))
        return self._bound

    @property
    def out(self) -> Path:
        return self._load()[0]

    @property
    def base(self) -> dict:
        return self._load()[2]

    @property
    def proj(self) -> LocalProjection:
        return self._load()[3]

    # --- conversions ---------------------------------------------------------------------------------

    def ll(self, p) -> list[float]:
        lat, lon = self.proj.to_latlon(p[0], p[1])
        return [round(lat, 7), round(lon, 7)]

    def xz(self, p) -> list[float]:
        x, z = self.proj.to_xz(p[0], p[1])
        return [round(x, 2), round(z, 2)]

    def city_ll(self, city: dict) -> dict:
        out = {
            "name": city["name"],
            "roads": [{**r, "points": [self.ll(p) for p in r["points"]]} for r in city.get("roads", [])],
            "buildings": [{**b, "footprint": [self.ll(p) for p in b["footprint"]]} for b in city.get("buildings", [])],
            "areas": [{**a, "polygon": [self.ll(p) for p in a["polygon"]]} for a in city.get("areas", [])],
            "anchors": self.anchors_ll(city),
            "ramps": [{**r, "position": self.ll(r["position"])} for r in city.get("ramps", [])],
            "props": [{**p, "position": self.ll(p["position"])} for p in city.get("props", [])],
            "signals": [self.ll(p) for p in city.get("signals", [])],
        }
        sp = city["spawn"]
        out["spawn"] = {"position": self.ll([sp["position"][0], sp["position"][2]]), "heading_deg": sp.get("heading_deg", 0.0)}
        return out

    def anchors_ll(self, city: dict) -> list[dict]:
        """Each point with where the game really puts things for it: cars and targets `on_road`, people at
        `roadside` (editor/places.py)."""
        roads = places.Roads(city.get("roads", []))
        out = []
        for a in city.get("anchors", []):
            on, side = roads.snap(a["position"]), roads.roadside(a["position"])
            out.append({**a, "position": self.ll(a["position"]), "xz": a["position"], "on_road": self.ll(on),
                        "roadside": self.ll(side)})
        return out

    def ov_ll(self, ov: dict) -> dict:
        ov = copy.deepcopy(ov)
        if ov.get("spawn"):
            p = ov["spawn"]["position"]
            ov["spawn"]["position"] = self.ll([p[0], p[2]])
        for f in ov.get("features", {}).values():
            if "position" in f:
                f["position"] = self.ll(f["position"])
            for key in GEOMETRY:
                if key in f:
                    f[key] = [self.ll(p) for p in f[key]]
        for p in ov.get("pois", []) + ov.get("ramps", []) + ov.get("props", []):
            p["position"] = self.ll(p["position"])
        for f in ov.get("prop_edits", {}).values():
            if "position" in f:
                f["position"] = self.ll(f["position"])
        for layer, key in DRAWN.items():
            for item in ov.get(layer, []):
                item[key] = [self.ll(p) for p in item[key]]
        ov["blocks"] = [[self.ll(p) for p in b] for b in ov.get("blocks", [])]
        ov["signals"] = {k: [self.ll(p) for p in pts] for k, pts in ov.get("signals", {}).items()}
        for p in ov.get("crossings", {}).get("auto", []):
            p["position"] = self.ll(p["position"])
        return ov

    def ov_xz(self, ov: dict) -> dict:
        ov = {**overrides.empty(), **copy.deepcopy(ov)}
        if ov.get("spawn"):
            x, z = self.xz(ov["spawn"]["position"])
            ov["spawn"] = {"position": [x, 1.0, z], "heading_deg": float(ov["spawn"].get("heading_deg", 0.0))}
        for f in ov["features"].values():
            if "position" in f:
                f["position"] = self.xz(f["position"])
            for key in GEOMETRY:
                if key in f:
                    f[key] = [self.xz(p) for p in f[key]]
        for p in ov["pois"] + ov["ramps"] + ov["props"]:
            p["position"] = self.xz(p["position"])
        for f in ov["prop_edits"].values():
            if "position" in f:
                f["position"] = self.xz(f["position"])
        for layer, key in DRAWN.items():
            for item in ov[layer]:
                item[key] = [self.xz(p) for p in item[key]]
        ov["blocks"] = [[self.xz(p) for p in b] for b in ov["blocks"]]
        ov["signals"] = {k: [self.xz(p) for p in pts] for k, pts in (ov.get("signals") or {}).items()}
        for p in (ov.get("crossings") or {}).get("auto", []):
            p["position"] = self.xz(p["position"])
        return ov

    # --- actions -------------------------------------------------------------------------------------

    def _merged(self, ov: dict) -> tuple[dict, list[str]]:
        """What export would write: the base with your edits, props included, and the warnings about dropped things."""
        city, warnings = overrides.apply_with_warnings(self.base, ov)
        props.regenerate(city, self.base, ov)
        warnings += props.apply_edits(city, ov)
        return city, warnings

    def state(self) -> dict:
        ov = overrides.load(self.out / "overrides.json")
        city, warnings = self._merged(ov)
        s, w, n, e = self.base["source"]["bbox"]
        return {
            "id": self.base["id"],
            "attribution": self.base.get("attribution", ""),
            "bbox": [[s, w], [n, e]],
            "kinds": {"road": sorted(ROAD_KINDS), "building": sorted(BUILDING_KINDS), "area": sorted(AREA_KINDS),
                      "anchor": sorted(ANCHOR_TYPES), "prop": sorted(PROP_TYPES),
                      "label": sorted(set(props.LABELS.values()))},
            "colors": {"awning": props.AWNING_COLORS, "lantern": props.LANTERN_COLORS},
            # what a new road / building starts as, from the build steps (the page does not make these up)
            "defaults": {"road_width": DEFAULT_WIDTH, "building_height": DEFAULT_HEIGHT},
            "overrides": self.ov_ll(ov),
            "city": self.city_ll(city),
            "warnings": warnings,
            "blank": self.base.get("attribution") == pipeline.BLANK_ATTRIBUTION,
        }

    def preview(self, ov_ll: dict) -> dict:
        ov = self.ov_xz(ov_ll)
        errors = overrides.validate(ov)
        if errors:
            return {"ok": False, "errors": errors}
        city, warnings = self._merged(ov)
        return {"ok": True, "city": self.city_ll(city), "warnings": warnings}

    def save(self, ov_ll: dict) -> dict:
        ov = self.ov_xz(ov_ll)
        errors = overrides.validate(ov)
        if errors:
            return {"ok": False, "errors": errors}
        overrides.save(self.out / "overrides.json", ov)
        return {"ok": True}

    def auto_signals(self, body: dict) -> dict:
        """Where traffic lights would go by the road rules (signals.py), for the overrides in the page (nothing saved)."""
        ov = self.ov_xz(body.get("overrides", {}))
        errors = overrides.validate(ov)
        if errors:
            return {"ok": False, "errors": errors}
        params = body.get("params", {})
        opts = {k: params[k] for k in ("min_degree", "min_width", "spacing", "max_count") if params.get(k) not in (None, "")}
        points = signals.suggest(self.base, ov, **opts)
        return {"ok": True, "points": [self.ll(p) for p in points]}

    def auto_crosswalks(self, body: dict) -> dict:
        """Where zebra crossings would go by the road rules (crosswalks.py), for the overrides in the page (nothing saved)."""
        ov = self.ov_xz(body.get("overrides", {}))
        errors = overrides.validate(ov)
        if errors:
            return {"ok": False, "errors": errors}
        params = body.get("params", {})
        opts = {k: params[k] for k in ("min_degree", "min_width", "spacing", "max_count") if params.get(k) not in (None, "")}
        props = crosswalks.suggest(self.base, ov, **opts)
        for p in props:
            p["position"] = self.ll(p["position"])
        return {"ok": True, "props": props}

    def export(self, ov_ll: dict) -> dict:
        saved = self.save(ov_ll)
        if not saved["ok"]:
            return saved
        try:
            result = pipeline.export(self.out)
        except ValueError as e:
            return {"ok": False, "errors": str(e).splitlines()}
        return {"ok": True, "counts": result["counts"], "warnings": [x.removeprefix("warning: ") for x in result["log"] if x.startswith("warning: ")]}


def refusal(method: str, headers) -> str | None:
    """Why a request cannot be trusted to come from the editor's own page, or None. The server listens on this
    machine, but any page open in the browser can send it requests."""
    host = headers.get("Host", "")
    name = urlsplit(f"//{host}").hostname or ""
    if name != "localhost":
        try:
            ipaddress.ip_address(name)  # an address cannot be re-pointed here by someone's DNS (rebinding)
        except ValueError:
            return f"unknown host {host!r}: open the editor as http://localhost"
    origin = headers.get("Origin")
    if origin is not None and origin != f"http://{host}":
        return f"request from another page ({origin})"
    # A page elsewhere cannot send this type without the browser asking first (which this server never grants).
    if method != "GET" and headers.get_content_type() != "application/json":
        return "send Content-Type: application/json"
    return None


def make_handler(modules: list[Module]):
    def listing(_body: dict) -> dict:
        out = {"modules": [{"name": m.name, "title": m.title, "needs_city": m.needs_city} for m in modules if m.tab]}
        for m in modules:
            out.update(m.info())
        return out

    table: dict[tuple[str, str], Route] = {("GET", "/api/modules"): listing}
    for m in modules:
        for key, fn in m.routes().items():
            if key in table:
                raise ValueError(f"route {key[0]} {key[1]} is taken (module {m.name})")
            table[key] = fn

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, fmt, *args):  # quiet: one line per error only
            if args and str(args[1]).startswith(("4", "5")):
                super().log_message(fmt, *args)

        def _json(self, data: dict, status: int = 200) -> None:
            body = json.dumps(data, ensure_ascii=False).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def _body(self) -> dict:
            length = int(self.headers.get("Content-Length", 0))
            data = json.loads(self.rfile.read(length) or b"{}")
            if not isinstance(data, dict):
                raise ValueError("expected a JSON object")
            return data

        def _refused(self, method: str) -> bool:
            why = refusal(method, self.headers)
            if why is not None:
                self._json({"ok": False, "errors": [why]}, 403)
            return why is not None

        def _dispatch(self, method: str) -> bool:
            if self._refused(method):
                return True
            fn = table.get((method, self.path.split("?")[0]))
            if fn is None:
                return False
            try:
                result = fn(self._body() if method != "GET" else {})
            except Unavailable as e:
                self._json({"ok": False, "errors": [str(e)]}, 409)
                return True
            except (ValueError, KeyError, TypeError, IndexError) as e:
                self._json({"ok": False, "errors": [f"bad request: {e}"]}, 400)
                return True
            self._json(result, 200 if result.get("ok", True) else 422)
            return True

        def do_GET(self):
            if self._dispatch("GET"):
                return
            rel = "index.html" if self.path in ("/", "/index.html") else self.path.split("?")[0].removeprefix("/static/")
            path = (STATIC / rel).resolve()
            if not path.is_file() or STATIC.resolve() not in path.parents:
                return self._json({"error": "not found"}, 404)
            body = path.read_bytes()
            self.send_response(200)
            self.send_header("Content-Type", mimetypes.guess_type(path.name)[0] or "application/octet-stream")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_POST(self):
            if not self._dispatch("POST"):
                self._json({"error": "not found"}, 404)

        def do_PUT(self):
            if not self._dispatch("PUT"):
                self._json({"error": "not found"}, 404)

        def do_DELETE(self):
            if not self._dispatch("DELETE"):
                self._json({"error": "not found"}, 404)

    return Handler


def make_server(out: Path | None, host: str = "127.0.0.1", port: int = 8765, missions: Path | None = None,
                root: Path | None = None) -> ThreadingHTTPServer:
    """`out`: the city folder to open (None: start with no city open); `root`: the cities folder (default: the folder
    holding `out`); `missions`: the folder of generic mission packs (a city's own are found in its folder)."""
    from citygen.editor.areas import Areas
    from citygen.editor.conversations import Conversations
    from citygen.editor.missions import Missions
    from citygen.editor.route import Routes
    from citygen.editor.story import Story
    from citygen.editor.translations import Translations
    from citygen.editor.workspace import Workspace
    if out is None and root is None:
        raise ValueError("give a city folder or the cities folder")
    ws = Workspace(root if root is not None else Path(out).parent, missions, None if out is None else Path(out).name)
    here = ws.current_dir
    editor = Editor(here)
    modules = [ws, editor, Routes(editor, here, missions), Missions(here, missions), Conversations(here, missions), Story(here, missions),
               Translations(here, missions), Areas(ws)]
    return ThreadingHTTPServer((host, port), make_handler(modules))


def serve(out: Path | None, host: str, port: int, missions: Path | None = None, root: Path | None = None) -> None:
    server = make_server(out, host, port, missions, root)
    shown = "localhost" if host in ("0.0.0.0", "127.0.0.1") else host
    print(f"citygen editor for {out if out is not None else 'no city yet'}: http://{shown}:{port}  (Ctrl+C to stop)", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
