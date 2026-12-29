// citygen editor, designing: draw new roads, buildings and areas, and reshape existing ones. Loaded after app.js,
// which calls designRender / designPanel / designPanelExtras / designToolChanged (and shares `state`, `change`, `map`,
// `ll`, `nextId`, `featureEdit`, `addedFeature`). Everything is stored as overrides in lat/lon (a road you drew goes in
// ov.roads, a reshaped generated one in ov.features[id].points); the server turns it into metres, clips it to the
// city, and sends back the merged city, so the rules (minimum sizes, bounds) live there, not here.
"use strict";

const DRAW = {
  road: { layer: "roads", geom: "points", min: 2, prefix: "rd", word: "road" },
  building: { layer: "buildings", geom: "footprint", min: 3, prefix: "bl", word: "building" },
  area: { layer: "areas", geom: "polygon", min: 3, prefix: "ar", word: "area" },
};
const SHAPE = { roads: DRAW.road, buildings: DRAW.building, areas: DRAW.area };
const SNAP_PX = 10;

const design = {
  points: [],            // the corners of what is being drawn, [lat, lng]
  hover: null,           // where the next corner would go (snapped), for the preview line
  rectFrom: null,        // first corner of a rectangle building
  alt: false,            // Alt held: no snapping
  defaults: {
    road: { kind: "street", width: 8, oneway: false, bridge: false, name: "" },
    building: { kind: "residential", height: 12, name: "", rect: false },
    area: { kind: "park", name: "" },
  },
};
const draftLayer = L.layerGroup().addTo(map);
const handleLayer = L.layerGroup().addTo(map);
const drawn = L.layerGroup().addTo(map);

const drawing = () => DRAW[state.tool];

// --- snapping -----------------------------------------------------------------------------------------

/** [lat, lng] snapped to a nearby corner (or, for roads, to a nearby road line), else the point itself.
 *  `skip`: the id of the feature being edited, so it does not snap to itself. */
function snapPoint(latlng, kind, skip) {
  if (design.alt || !state.city) return [latlng.lat, latlng.lng];
  const here = map.latLngToContainerPoint(latlng);
  let best = null, bestD = SNAP_PX;
  const corner = (p) => {
    const d = here.distanceTo(map.latLngToContainerPoint(p));
    if (d < bestD) { best = [p[0], p[1]]; bestD = d; }
  };
  const layers = kind === "road" ? ["roads"] : ["buildings", "areas"];
  for (const layer of layers) {
    for (const f of state.city[layer] || []) {
      if (f.id === skip) continue;
      for (const p of f[SHAPE[layer].geom]) corner(p);
    }
  }
  if (!best && kind === "road") {  // no corner close: the nearest point on a road line makes a clean junction
    for (const f of state.city.roads || []) {
      if (f.id === skip) continue;
      for (let i = 0; i + 1 < f.points.length; i++) {
        const a = map.latLngToContainerPoint(f.points[i]), b = map.latLngToContainerPoint(f.points[i + 1]);
        const q = L.LineUtil.closestPointOnSegment(here, a, b), d = here.distanceTo(q);
        if (d < bestD) { const ll2 = map.containerPointToLatLng(q); best = [ll2.lat, ll2.lng]; bestD = d; }
      }
    }
  }
  return best || [latlng.lat, latlng.lng];
}

// --- drawing ------------------------------------------------------------------------------------------

function designToolChanged(tool) {
  design.points = [];
  design.hover = null;
  design.rectFrom = null;
  draftLayer.clearLayers();
  if (DRAW[tool]) state.selected = null;
}

function rectangle(a, b) {
  return [[a[0], a[1]], [a[0], b[1]], [b[0], b[1]], [b[0], a[1]]];
}

function currentShape() {
  const kind = state.tool;
  if (kind === "building" && design.defaults.building.rect && design.rectFrom) {
    return design.hover ? rectangle(design.rectFrom, design.hover) : [design.rectFrom];
  }
  return design.hover ? [...design.points, design.hover] : design.points;
}

function drawDraft() {
  draftLayer.clearLayers();
  const def = drawing();
  if (!def) return;
  const pts = currentShape();
  const style = { color: "#1d4fd6", weight: 3, dashArray: "6 4", fillOpacity: 0.12, interactive: false };
  if (pts.length >= 2) (def.min === 2 ? L.polyline(pts, style) : L.polygon(pts, style)).addTo(draftLayer);
  design.points.forEach((p) => L.circleMarker(p, { radius: 4, color: "#1d4fd6", fillOpacity: 1, interactive: false }).addTo(draftLayer));
  if (design.rectFrom) L.circleMarker(design.rectFrom, { radius: 4, color: "#1d4fd6", fillOpacity: 1, interactive: false }).addTo(draftLayer);
}

function pointer(e) {
  design.alt = !!e.originalEvent?.altKey;  // a mouse event always knows whether Alt is down
  return snapPoint(e.latlng, state.tool, null);
}

map.on("click", (e) => {
  const def = drawing();
  if (!def) return;
  const p = pointer(e);
  if (state.tool === "building" && design.defaults.building.rect) {
    if (!design.rectFrom) { design.rectFrom = p; drawDraft(); renderPanel(); return; }
    finishShape(rectangle(design.rectFrom, p));
    return;
  }
  design.points.push(p);
  drawDraft();
  renderPanel();
});

map.on("dblclick", () => {
  if (!drawing() || design.defaults.building.rect && state.tool === "building") return;
  const n = design.points.length;  // the two clicks of the double-click each added a corner: keep one
  if (n >= 2 && Math.abs(design.points[n - 1][0] - design.points[n - 2][0]) < 1e-9 && Math.abs(design.points[n - 1][1] - design.points[n - 2][1]) < 1e-9) design.points.pop();
  finishShape(design.points);
});

let hoverFrame = 0;
map.on("mousemove", (e) => {
  if (!drawing() || !(design.points.length || design.rectFrom) || hoverFrame) return;
  hoverFrame = requestAnimationFrame(() => {
    hoverFrame = 0;
    design.hover = pointer(e);
    drawDraft();
  });
});

async function finishShape(points) {
  const def = drawing();
  if (!def) return;
  const pts = points.filter((p, i) => i === 0 || Math.abs(p[0] - points[i - 1][0]) > 1e-9 || Math.abs(p[1] - points[i - 1][1]) > 1e-9);
  if (pts.length < def.min) { status(`A ${def.word} needs at least ${def.min} points`, true); return; }
  const id = nextId(def.prefix), d = { ...design.defaults[state.tool] };
  const item = { id, kind: d.kind, [def.geom]: pts.map((p) => [Number(p[0].toFixed(7)), Number(p[1].toFixed(7))]) };
  if (state.tool === "road") { item.width = d.width; if (d.oneway) item.oneway = true; if (d.bridge) item.bridge = true; }
  if (state.tool === "building") item.height = d.height;
  if (d.name) item.name = d.name;
  design.points = [];
  design.hover = null;
  design.rectFrom = null;
  draftLayer.clearLayers();
  await change((ov) => { (ov[def.layer] ??= []).push(item); });
  if (!state.warnings?.length) status(`${def.word[0].toUpperCase()}${def.word.slice(1)} ${id} added`);  // a server warning stays visible
}

document.addEventListener("keydown", (e) => {
  if (e.key === "Alt") design.alt = true;
  if (e.target.matches("input, select") || !drawing()) return;
  if (e.key === "Enter") finishShape(design.points);
  else if (e.key === "Backspace") { e.preventDefault(); design.points.pop(); if (!design.points.length) design.rectFrom = null; design.hover = null; drawDraft(); renderPanel(); }
});
document.addEventListener("keyup", (e) => { if (e.key === "Alt") design.alt = false; });
window.addEventListener("blur", () => { design.alt = false; });

// --- the form of a drawing tool -----------------------------------------------------------------------

function designPanel(panel) {
  const def = drawing();
  if (!def) return false;
  const d = design.defaults[state.tool], k = state.meta.kinds, tool = state.tool;
  const kinds = { road: k.road, building: k.building, area: k.area }[tool];
  const dots = design.rectFrom ? "1 corner" : `${design.points.length} point${design.points.length === 1 ? "" : "s"}`;
  let html = `<h2>Draw ${def.word}</h2>`
    + field("Kind", selectInput("kind", kinds, d.kind));
  if (tool === "road") html += field("Width m", `<input name="width" type="number" min="1" step="0.5" value="${d.width}">`)
    + `<label><input type="checkbox" name="oneway" ${d.oneway ? "checked" : ""}> one-way (drawn in the driving direction)</label>`
    + `<label><input type="checkbox" name="bridge" ${d.bridge ? "checked" : ""}> bridge</label>`;
  if (tool === "building") html += field("Height m", `<input name="height" type="number" min="2" step="1" value="${d.height}">`)
    + `<label><input type="checkbox" name="rect" ${d.rect ? "checked" : ""}> rectangle: two clicks</label>`;
  html += field("Name", `<input name="name" value="${esc(d.name)}">`)
    + `<p class="hint">${design.rectFrom ? "Click the opposite corner." : `Click to add points (${dots}). Double-click or Enter finishes, Backspace removes the last, Esc cancels.`}
       Corners snap to what is nearby; hold Alt to place freely. ${tool === "road" ? "A road that meets another becomes a junction." : ""}</p>
     <button id="design-finish" ${(design.points.length < def.min) || design.rectFrom ? "disabled" : ""}>Finish</button> <button id="design-cancel">Cancel</button>`;
  if (state.meta?.blank && !(state.ov.roads || []).length) html += `<p class="hint">A blank city has no map under it: tick “OSM background” on the left to trace real streets.</p>`;
  panel.innerHTML = html;
  panel.querySelectorAll("input, select").forEach((el) => el.addEventListener("change", () => {
    const v = el.type === "checkbox" ? el.checked : el.type === "number" ? Number(el.value) : el.value.trim();
    d[el.name] = v;
    if (el.name === "kind" && tool === "road") d.width = state.meta.defaults.road_width[v] ?? d.width;
    if (el.name === "kind" && tool === "building") d.height = state.meta.defaults.building_height[v] ?? d.height;
    design.rectFrom = null;
    renderPanel();
  }));
  $("#design-finish").onclick = () => finishShape(design.points);
  $("#design-cancel").onclick = () => setTool("select");
  return true;
}

// --- reshaping the selected feature -------------------------------------------------------------------

function selectedShape() {
  const sel = state.selected;
  if (!sel || state.tool !== "select" || !SHAPE[sel.layer]) return null;
  const f = findFeature(sel);
  if (!f || String(sel.id).includes("~")) return null;  // a piece left by a blocked area or the city edge: reshape the whole one
  return { def: SHAPE[sel.layer], layer: sel.layer, id: sel.id, f, points: f[SHAPE[sel.layer].geom] };
}

async function commitShape(shape, points) {
  await change((ov) => {
    const added = addedFeature(shape.layer, shape.id);
    const rounded = points.map((p) => [Number(p[0].toFixed(7)), Number(p[1].toFixed(7))]);
    if (added) added[shape.def.geom] = rounded; else featureEdit(shape.id)[shape.def.geom] = rounded;
  });
}

function handleIcon(size, light) {
  return L.divIcon({ className: `design-handle${light ? " mid" : ""}`, iconSize: [size, size] });
}

function designRender() {
  handleLayer.clearLayers();
  drawn.clearLayers();
  // what you drew gets a dashed blue outline, so it stands out from the generated city
  for (const [layer, def] of Object.entries(SHAPE)) {
    const mine = new Set((state.ov[layer] || []).map((f) => f.id));
    for (const f of state.city?.[layer] || []) {
      if (!mine.has(String(f.id).split("~")[0])) continue;
      const style = { color: "#1d4fd6", weight: 2, dashArray: "5 4", fill: false, interactive: false };
      (def.min === 2 ? L.polyline(f[def.geom], style) : L.polygon(f[def.geom], style)).addTo(drawn);
    }
  }
  drawDraft();
  const shape = selectedShape();
  if (!shape) return;
  const { def, points } = shape, closed = def.min === 3, n = points.length;
  points.forEach((p, i) => {
    const m = L.marker(p, { draggable: true, icon: handleIcon(12, false), title: "Drag to move; right-click to remove" }).addTo(handleLayer);
    m.on("dragend", () => {
      const moved = snapPoint(m.getLatLng(), def.word === "road" ? "road" : "building", shape.id);
      commitShape(shape, points.map((q, j) => (j === i ? moved : q)));
    });
    m.on("contextmenu", (e) => {
      L.DomEvent.preventDefault(e.originalEvent);
      if (n <= def.min) return status(`A ${def.word} needs at least ${def.min} points`, true);
      commitShape(shape, points.filter((_, j) => j !== i));
    });
  });
  const segments = closed ? n : n - 1;
  for (let i = 0; i < segments; i++) {
    const a = points[i], b = points[(i + 1) % n];
    const mid = [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2];
    const m = L.marker(mid, { draggable: true, icon: handleIcon(8, true), title: "Drag to add a point here" }).addTo(handleLayer);
    const insert = (at) => commitShape(shape, [...points.slice(0, i + 1), at, ...points.slice(i + 1)]);
    m.on("click", () => insert(mid));
    m.on("dragend", () => insert(snapPoint(m.getLatLng(), def.word === "road" ? "road" : "building", shape.id)));
  }
}

// --- what the selection panel gets for a road, building or area ---------------------------------------

function designPanelExtras(panel, sel, f) {
  const shape = selectedShape();
  if (!sel || !SHAPE[sel.layer] || !f) return;
  const mine = !!addedFeature(sel.layer, sel.id), geom = SHAPE[sel.layer].geom, ed = state.ov.features?.[sel.id] || {};
  let html = "";
  if (mine) html += `<p class="hint">Drawn by you.</p>`;
  if (sel.layer === "roads") html += `<label><input type="checkbox" name="design-oneway" ${f.oneway ? "checked" : ""}> one-way</label>`
    + `<label><input type="checkbox" name="design-bridge" ${f.bridge ? "checked" : ""}> bridge</label>`
    + (f.oneway && shape ? `<p><button id="design-reverse" title="Drivers go the other way">Reverse direction</button></p>` : "");
  html += shape ? `<p class="hint">Drag the square handles to reshape; drag a small one (or click it) to add a point; right-click a handle to remove it.</p>`
    : `<p class="hint">This is a piece cut by a blocked area or the city edge: reshape the whole ${SHAPE[sel.layer].word} instead.</p>`;
  if (!mine && geom in ed) html += `<p><button id="design-reset">Reset shape</button></p>`;
  const holder = document.createElement("div");
  holder.innerHTML = html;
  const del = panel.querySelector("#delete");
  if (del) del.closest("p").before(holder); else panel.append(holder);
  const setFlag = (flag, on) => change((ov) => {
    const added = addedFeature(sel.layer, sel.id);
    if (added) { if (on) added[flag] = true; else delete added[flag]; } else featureEdit(sel.id)[flag] = on;
  });
  holder.querySelector('[name="design-oneway"]')?.addEventListener("change", (e) => setFlag("oneway", e.target.checked));
  holder.querySelector('[name="design-bridge"]')?.addEventListener("change", (e) => setFlag("bridge", e.target.checked));
  holder.querySelector("#design-reverse")?.addEventListener("click", () => commitShape(shape, [...shape.points].reverse()));
  holder.querySelector("#design-reset")?.addEventListener("click", () => change((ov) => {
    delete featureEdit(sel.id)[geom];
    if (!Object.keys(featureEdit(sel.id)).length) delete ov.features[sel.id];
  }));
}
