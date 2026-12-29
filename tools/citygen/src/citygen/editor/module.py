"""The editor module contract (see server.py)."""
from __future__ import annotations

from collections.abc import Callable
from pathlib import Path

Route = Callable[[dict], dict]
CityRef = Path | Callable[[], Path | None]  # a fixed city folder, or "the folder of the city that is open now"


def city_path(ref: CityRef | None) -> Path | None:
    """The city folder a module should use right now, or None when no city is open."""
    path = ref() if callable(ref) else ref
    return None if path is None else Path(path)


class Unavailable(Exception):
    """The request cannot be served now (no city open, a hand-made city without OSM source...): answered with 409."""


class Module:
    """One part of the editor (map, conversations, missions...). Modules own their data and their routes and know
    nothing about each other; the shell only dispatches. `routes` maps (method, path) to a function that takes
    the JSON body and returns a dict: GET handlers get an empty body, a result without `ok: false` is a 200 and one
    with it a 422. A module raises `Unavailable` to answer 409. Modules that work on the open city take a `CityRef`,
    so they follow it when the user opens another one."""

    name = ""
    title = ""
    tab = True            # False: no tab (the workspace)
    needs_city = True     # False: usable with no city open (New area)

    def routes(self) -> dict[tuple[str, str], Route]:
        return {}

    def info(self) -> dict:
        """Extra fields for GET /api/modules (the workspace adds the open city and the list of cities)."""
        return {}
