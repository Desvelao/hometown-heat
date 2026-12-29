"""The editor's Cities module: pick an area of OpenStreetMap on the map and generate a city from it (New area), and
list, open and delete cities (the delete itself is in workspace.py).

The page draws the rectangle; this module searches places (Nominatim), checks the area and runs the same
`pipeline.build` as the CLI (Overpass download, then the package) in a background thread, because a download takes a
while. It only ever creates a **new** city folder: the overrides of an existing city (points of interest, spawn) are
in metres from the centre of its area, so a different area would break them. A failed build removes what it made.

    POST /api/areas/search   {q}: places matching q: [{name, bbox: [s, w, n, e]}]
    POST /api/areas/build    {id, name, bbox, blank?}: start building the city (one job at a time); `blank`: no OpenStreetMap
                             data, an empty city of that area to design by hand (works offline)
    GET  /api/areas/job      {state: idle | running | done | error, stage, id, error, counts}
"""
from __future__ import annotations

import shutil
import threading
import time

from citygen import osm, pipeline
from citygen.editor.module import Module
from citygen.editor.workspace import Workspace
from citygen.package import CITY_ID_RE
from citygen.steps.area import check_bbox

LABELS = {"area": "checking the area", "download": "downloading from OpenStreetMap", "places": "imported places",
          "project": "projecting", "roads": "roads", "buildings": "buildings", "catastro": "imported buildings",
          "land": "parks and water", "rails": "railways", "props": "trees, lamps and signs",
          "gameplay": "places and spawn point", "export": "writing the package"}
# The order is the pipeline's own, so the two cannot drift apart.
STAGES = {name: LABELS.get(name, name) for name in [*(n for n, _ in pipeline.BASE_STAGES), "export"]}


class Areas(Module):
    name = "areas"
    title = "Cities"
    needs_city = False

    def __init__(self, ws: Workspace):
        self.ws = ws
        self._lock = threading.Lock()
        self._job: dict = {"state": "idle"}
        self._last_search = 0.0

    def routes(self):
        return {("POST", "/api/areas/search"): self.search, ("POST", "/api/areas/build"): self.build,
                ("GET", "/api/areas/job"): lambda _b: self.job()}

    # --- search --------------------------------------------------------------------------------------

    def search(self, body: dict) -> dict:
        q = str(body.get("q") or "").strip()
        if not q or len(q) > 200:
            return {"ok": False, "errors": ["type a place to look for"]}
        wait = 1.0 - (time.monotonic() - self._last_search)  # Nominatim's usage policy: at most one request a second
        if wait > 0:
            time.sleep(wait)
        self._last_search = time.monotonic()
        try:
            return {"ok": True, "places": osm.search(q)}
        except (OSError, ValueError, KeyError) as e:
            return {"ok": False, "errors": [f"the place search failed: {e}"]}

    # --- build ---------------------------------------------------------------------------------------

    def job(self) -> dict:
        with self._lock:
            return {"ok": True, **self._job}

    def _set(self, **fields) -> None:
        with self._lock:
            self._job.update(fields)

    def build(self, body: dict) -> dict:
        cid, name, bbox = body.get("id"), str(body.get("name") or "").strip(), body.get("bbox")
        blank = body.get("blank") is True
        errors = []
        if not isinstance(cid, str) or not CITY_ID_RE.match(cid) or cid.startswith("_"):
            errors.append("id: lowercase letters, digits, - and _")
        elif (self.ws.root / cid).exists():
            errors.append(f"a city called {cid} already exists: pick another id (an existing city's area never changes)")
        if not name or len(name) > 60:
            errors.append("name: 1 to 60 characters")
        bad = check_bbox(bbox)
        if bad:
            errors.append(bad)
        if errors:
            return {"ok": False, "errors": errors}
        with self._lock:
            if self._job.get("state") == "running":
                return {"ok": False, "errors": [f"already building {self._job.get('id')}: wait for it to finish"]}
            self._job = {"state": "running", "id": cid, "stage": "starting", "stage_index": 0, "stages": len(STAGES)}
            self.ws.building.add(cid)
        threading.Thread(target=self._run, args=(cid, name, tuple(float(v) for v in bbox), blank), daemon=True).start()
        return {"ok": True, "id": cid}

    def _run(self, cid: str, name: str, bbox: tuple, blank: bool = False) -> None:
        out = self.ws.root / cid
        order = list(STAGES)

        def progress(stage: str) -> None:
            label = "an empty city, nothing to download" if blank and stage == "download" else STAGES.get(stage, stage)
            self._set(stage=label, stage_index=order.index(stage) if stage in order else 0)

        try:
            result = pipeline.build(out, cid, name=name, bbox=bbox, progress=progress, blank=blank)
            self._set(state="done", stage="done", counts=result.get("counts", {}))
        except Exception as e:  # a worker thread: whatever went wrong is the user's to read, not a stack trace in the log
            shutil.rmtree(out, ignore_errors=True)  # only ever a folder this job created: build() refused existing ids
            self._set(state="error", error=f"{type(e).__name__}: {e}")
        finally:
            self.ws.building.discard(cid)
