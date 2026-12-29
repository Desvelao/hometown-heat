// citygen editor. The page keeps one object, `ov` (overrides.json in lat/lon); every change pushes an undo
// snapshot, edits `ov`, and asks the server for a preview of base + overrides, which is what gets drawn.
// The server owns all geometry rules, so what you see is exactly what `citygen export` writes.
"use strict";

const COLORS = {
  road: { highway: "#3b3d45", avenue: "#44464f", street: "#5b5e68", alley: "#7a746a", path: "#b3a98f" },
  building: { residential: "#d9a27a", commercial: "#7fb5c9", office: "#9aa3b5", industrial: "#a89f8c", civic: "#c9c1a3" },
  area: { park: "#5f9e55", water: "#3f7fbf", plaza: "#c2b8a3" },
  anchor: { police: "#1d4fd6", hospital: "#d6332b", fuel: "#e08a12", shop: "#8f4bd6", market: "#b0527a",
            harbour: "#127a99", garage: "#555", respray: "#2f8f4e", payphone: "#c9a400", safehouse: "#e0453a", dealer: "#1e90ff" },
};
const DEFAULT_POI_TYPE = "safehouse";

const state = {
  meta: null,          // id, kinds, bbox, attribution
  ov: null,            // overrides in lat/lon
  city: null,          // merged preview in lat/lon
  undo: [],
  dirty: false,
  tool: "select",
  selected: null,      // {layer, id}
  blockDraft: [],
  propType: "tree",    // what the Add prop tool places
};

const map = L.map("map", { preferCanvas: true, zoomSnap: 0.25, doubleClickZoom: true });
const renderer = L.canvas({ tolerance: 4 });
const layers = {
  areas: L.layerGroup().addTo(map), roads: L.layerGroup().addTo(map), buildings: L.layerGroup().addTo(map),
  blocks: L.layerGroup().addTo(map), anchors: L.layerGroup().addTo(map), ramps: L.layerGroup().addTo(map),
  draft: L.layerGroup().addTo(map), route: L.layerGroup().addTo(map), cast: L.layerGroup().addTo(map),
  props: L.layerGroup(), signals: L.layerGroup(),
};
const PROP_COLORS = { tree: "#2f9e44", lamp: "#2b2f3a", awning: "#ff2d55", lantern: "#ff7a3d", crossing: "#ffffff" };
// what you can change on each kind of prop, and what a new one starts with
const PROP_INPUTS = { tree: ["size"], lamp: ["heading_deg"], awning: ["heading_deg", "width", "color", "label"],
  lantern: ["heading_deg", "width", "color"], crossing: ["heading_deg", "width"] };
const propDefaults = (type) => ({ tree: { size: 1 }, lamp: { heading_deg: 0 },
  awning: { heading_deg: 0, width: 4, label: "SHOP", color: state.meta.colors.awning[0] },
  lantern: { heading_deg: 0, width: 3, color: state.meta.colors.lantern[0] }, crossing: { heading_deg: 0, width: 8 } }[type]);
const osmTiles = L.tileLayer("https://tile.openstreetmap.org/{z}/{x}/{y}.png",
  { maxZoom: 19, opacity: 0.55, attribution: "© OpenStreetMap contributors" });

// Spain's PNOA orthophoto, to trace what OpenStreetMap lacks. What you draw over it is credited on export.
const aerialTiles = L.tileLayer("https://www.ign.es/wmts/pnoa-ma?service=WMTS&request=GetTile&version=1.0.0" +
  "&layer=OI.OrthoimageCoverage&style=default&format=image/jpeg&tilematrixset=GoogleMapsCompatible" +
  "&tilematrix={z}&tilerow={y}&tilecol={x}", { maxZoom: 22, maxNativeZoom: 19, zIndex: 0, attribution: "PNOA CC BY 4.0 scne.es" });

/** The shapes in `ov` (drawn or reshaped): what counts as traced. */
const shapes = (ov) => JSON.stringify([ov.roads ?? [], ov.buildings ?? [], ov.areas ?? [],
  Object.values(ov.features ?? {}).map((f) => [f.points, f.footprint, f.polygon]).filter((s) => s.some(Boolean))]);

const $ = (sel) => document.querySelector(sel);

function status(text, isError = false) {
  const el = $("#status");
  el.textContent = text;
  el.className = isError ? "error" : "";
}

async function api(method, path, body) {
  const res = await fetch(path, {
    method, headers: { "Content-Type": "application/json" }, body: body ? JSON.stringify(body) : undefined,
  });
  const data = await res.json();
  if (!res.ok || data.ok === false) throw new Error((data.errors || [data.error || res.statusText]).join("\n"));
  return data;
}

// --- editing ------------------------------------------------------------------------------------------

function snapshot() {
  state.undo.push(JSON.stringify(state.ov));
  if (state.undo.length > 200) state.undo.shift();
}

async function change(fn) {
  snapshot();
  const before = shapes(state.ov);
  fn(state.ov);
  if (map.hasLayer(aerialTiles) && shapes(state.ov) !== before) state.ov.aerial = true;
  state.dirty = true;
  await refresh();
}

async function undo() {
  if (!state.undo.length) return;
  state.ov = JSON.parse(state.undo.pop());
  state.dirty = true;
  await refresh();
}

async function refresh() {
  try {
    const data = await api("POST", "/api/preview", state.ov);
    state.city = data.city;
    state.warnings = data.warnings || [];
    render();
    if (state.warnings.length) status(`⚠ ${state.warnings.join(" · ")}`, true);
    else status(state.dirty ? "Unsaved changes" : "Saved");
  } catch (e) {
    status(e.message, true);
  }
  $("#undo").disabled = !state.undo.length;
}

function featureEdit(id) {
  state.ov.features ??= {};
  return (state.ov.features[id] ??= {});
}

function addedPoi(id) {
  return (state.ov.pois || []).find((p) => p.id === id);
}

/** A road, building or area you drew (it lives in its own list of overrides, not in `features`). */
function addedFeature(layer, id) {
  return ["roads", "buildings", "areas"].includes(layer) ? (state.ov[layer] || []).find((f) => f.id === id) : undefined;
}

function addedProp(id) {
  return (state.ov.props || []).find((p) => p.id === id);
}

/** Changes a prop: one you added in place, a generated one through prop_edits (keyed by its id). */
async function editProp(id, fn) {
  await change((ov) => fn((ov.props || []).find((p) => p.id === id) ?? ((ov.prop_edits ??= {})[id] ??= {})));
}

function nextId(prefix) {
  const used = new Set(["pois", "props", "ramps", "roads", "buildings", "areas"].flatMap((k) => state.ov[k] || []).map((p) => p.id));
  let n = 1;
  while (used.has(prefix + n)) n++;
  return prefix + n;
}

// --- drawing ------------------------------------------------------------------------------------------

function metresPerPixel() {
  const lat = map.getCenter().lat * Math.PI / 180;
  return 40075016.686 * Math.cos(lat) / Math.pow(2, map.getZoom() + 8);
}

function isSelected(layer, id) {
  return state.selected && state.selected.layer === layer && state.selected.id === id;
}

function select(layer, id) {
  state.selected = { layer, id };
  render();
}

function poiIcon(a, selected) {
  const color = COLORS.anchor[a.type] || "#444";
  return L.divIcon({
    className: "", iconSize: [22, 22], iconAnchor: [11, 11],
    html: `<div class="poi-icon${selected ? " selected" : ""}" style="background:${color}" title="${esc(a.type)}: ${esc(a.name)}">${esc(a.type[0].toUpperCase())}</div>`,
  });
}

function render() {
  Object.values(layers).forEach((g) => g.clearLayers());
  const c = state.city;
  if (!c) return;
  $("#city-name").value = c.name;
  const mpp = metresPerPixel();

  for (const a of c.areas) {
    L.polygon(a.polygon, { renderer, color: isSelected("areas", a.id) ? "#f2b134" : COLORS.area[a.kind], weight: isSelected("areas", a.id) ? 3 : 1,
      fillColor: COLORS.area[a.kind], fillOpacity: 0.55 })
      .on("click", (e) => onFeatureClick(e, "areas", a.id)).addTo(layers.areas);
  }
  for (const r of c.roads) {
    L.polyline(r.points, { renderer, color: isSelected("roads", r.id) ? "#f2b134" : COLORS.road[r.kind],
      weight: Math.max(2, r.width / mpp), opacity: 0.9, lineCap: "butt" })
      .on("click", (e) => onFeatureClick(e, "roads", r.id)).addTo(layers.roads);
  }
  for (const b of c.buildings) {
    const shade = Math.min(1, 0.45 + b.height / 80);
    L.polygon(b.footprint, { renderer, color: isSelected("buildings", b.id) ? "#f2b134" : "#4b4740", weight: isSelected("buildings", b.id) ? 3 : 0.6,
      fillColor: COLORS.building[b.kind], fillOpacity: shade })
      .on("click", (e) => onFeatureClick(e, "buildings", b.id)).addTo(layers.buildings);
  }
  if (map.hasLayer(layers.props)) {  // after roads and buildings: the canvas draws, and picks, in this order
    for (const p of c.props || []) {
      const selected = isSelected("props", p.id);
      L.circleMarker(p.position, { renderer, radius: p.type === "tree" ? 4 : 3, weight: selected ? 3 : 1, color: selected ? "#f2b134" : "#111",
        fillColor: p.color || PROP_COLORS[p.type], fillOpacity: 0.9 })
        .on("click", (e) => onFeatureClick(e, "props", p.id)).addTo(layers.props);
      if (selected && state.tool === "select") {  // only the selected one gets a handle: thousands of markers are slow
        L.marker(p.position, { draggable: true, icon: L.divIcon({ className: "prop-handle", iconSize: [18, 18] }), title: "Drag to move" })
          .on("dragend", (e) => editProp(p.id, (x) => { x.position = ll(e.target.getLatLng()); }))
          .addTo(layers.props);
      }
    }
  }
  (state.ov.blocks || []).forEach((poly, i) => {
    L.polygon(poly, { renderer, color: "#d6332b", weight: 2, dashArray: "6 4", fillOpacity: 0.08 })
      .bindTooltip(`Blocked area ${i + 1}`).addTo(layers.blocks);
  });
  for (const a of c.anchors) {
    L.marker(a.position, { icon: poiIcon(a, isSelected("anchors", a.id)), draggable: state.tool === "select", title: a.name })
      .on("click", (e) => onFeatureClick(e, "anchors", a.id))
      .on("dragend", (e) => movePoi(a.id, e.target.getLatLng()))
      .addTo(layers.anchors);
  }
  for (const r of c.ramps) {
    L.marker(r.position, { icon: poiIcon({ type: "ramp", name: "Ramp" }, isSelected("ramps", r.id)), draggable: state.tool === "select" })
      .on("click", (e) => onFeatureClick(e, "ramps", r.id))
      .on("dragend", (e) => change((ov) => { const ramp = ov.ramps.find((x) => x.id === r.id); ramp.position = ll(e.target.getLatLng()); }))
      .addTo(layers.ramps);
  }
  if (map.hasLayer(layers.signals)) {
    for (const p of c.signals || []) {
      L.circleMarker(p, { renderer, radius: 6, weight: 2, color: "#111", fillColor: "#ffb400", fillOpacity: 1 })
        .bindTooltip("Traffic light (click to remove)")
        .on("click", () => removeSignal(p)).addTo(layers.signals);
    }
  }
  const sp = c.spawn;
  L.marker(sp.position, {
    draggable: state.tool === "select", title: "Spawn",
    icon: L.divIcon({ className: "", iconSize: [20, 26], iconAnchor: [10, 17],
      html: `<div class="spawn-icon" style="transform: rotate(${-sp.heading_deg}deg)"></div>` }),
  }).on("click", (e) => onFeatureClick(e, "spawn", "spawn"))
    .on("dragend", (e) => setSpawn(e.target.getLatLng()))
    .addTo(layers.ramps);

  if (state.blockDraft.length) {
    L.polyline(state.blockDraft, { color: "#d6332b", dashArray: "4 4" }).addTo(layers.draft);
    state.blockDraft.forEach((p) => L.circleMarker(p, { radius: 4, color: "#d6332b" }).addTo(layers.draft));
  }
  renderRoadWidth();
  renderPanel();
  renderEdits();
  if (typeof designRender === "function") designRender();
  if (typeof findRender === "function") findRender();
}

// --- traffic lights -----------------------------------------------------------------------------------

const sameLL = (a, b) => Math.abs(a[0] - b[0]) < 1e-6 && Math.abs(a[1] - b[1]) < 1e-6;

/** Takes a light away: one placed by hand or automatically is dropped, one from OpenStreetMap is listed as removed. */
function removeSignal(p) {
  change((ov) => {
    const sig = (ov.signals ??= { add: [], remove: [], auto: [] });
    const own = ["add", "auto"].find((k) => (sig[k] || []).some((q) => sameLL(q, p)));
    if (own) sig[own] = sig[own].filter((q) => !sameLL(q, p));
    else (sig.remove ??= []).push(p);
  });
}

async function autoSignals() {
  const params = { min_width: Number($("#sig-width").value), spacing: Number($("#sig-spacing").value) };
  status("Placing traffic lights…");
  try {
    const data = await api("POST", "/api/signals/auto", { overrides: state.ov, params });
    if (!data.ok) return status(data.errors.join(" · "), true);
    await change((ov) => { (ov.signals ??= { add: [], remove: [] }).auto = data.points; });
    showLayer("signals");
    status(`${data.points.length} traffic lights placed`);
  } catch (e) {
    status(e.message, true);
  }
}

async function autoCrosswalks() {
  status("Placing crosswalks…");
  try {
    const data = await api("POST", "/api/crosswalks/auto", { overrides: state.ov, params: { spacing: Number($("#cw-spacing").value) } });
    if (!data.ok) return status(data.errors.join(" · "), true);
    await change((ov) => { ov.crossings = { auto: data.props }; });
    showLayer("props");
    status(`${data.props.length} crosswalks placed`);
  } catch (e) {
    status(e.message, true);
  }
}

$("#cw-auto").addEventListener("click", autoCrosswalks);
$("#cw-clear").addEventListener("click", () => change((ov) => { ov.crossings = { auto: [] }; }));
$("#sig-auto").addEventListener("click", autoSignals);
$("#sig-clear").addEventListener("click", () => change((ov) => { if (ov.signals) ov.signals.auto = []; }));

// --- road width ---------------------------------------------------------------------------------------

function ownRoadWidths() {
  return Object.values(state.ov.features || {}).filter((f) => "width" in f).length;
}

function renderRoadWidth() {
  const pct = Math.round((state.ov.road_scale ?? 1) * 100);
  $("#road-scale").value = pct;
  $("#road-scale-label").textContent = `${pct}%`;
  $("#road-reset").disabled = pct === 100 && !ownRoadWidths();
}

async function resetRoadWidths() {
  await change((ov) => {
    delete ov.road_scale;
    for (const f of Object.values(ov.features || {})) delete f.width;
    for (const [id, f] of Object.entries(ov.features || {})) if (!Object.keys(f).length) delete ov.features[id];
  });
}

$("#road-scale").addEventListener("input", (e) => { $("#road-scale-label").textContent = `${e.target.value}%`; });
$("#road-scale").addEventListener("change", (e) => change((ov) => {
  const v = Number(e.target.value) / 100;
  if (v === 1) delete ov.road_scale; else ov.road_scale = v;
}));
$("#road-reset").addEventListener("click", resetRoadWidths);

const ll = (latlng) => [Number(latlng.lat.toFixed(7)), Number(latlng.lng.toFixed(7))];

// --- side panel ---------------------------------------------------------------------------------------

function field(label, input) {
  return `<div class="field"><label>${label}</label>${input}</div>`;
}

function selectInput(name, options, value) {
  return `<select name="${name}">${options.map((o) => `<option${o === value ? " selected" : ""}>${o}</option>`).join("")}</select>`;
}

function findFeature(sel) {
  if (!sel || !state.city) return null;
  if (sel.layer === "spawn") return state.city.spawn;
  return state.city[sel.layer]?.find((f) => f.id === sel.id) || null;
}

function renderPanel() {
  const panel = $("#panel");
  const sel = state.selected;
  const f = findFeature(sel);
  if (typeof designPanel === "function" && designPanel(panel)) return;  // a drawing tool has its own form
  if (state.tool === "block") {
    panel.innerHTML = `<h2>Block area</h2><p class="hint">Click the corners of the area to remove (${state.blockDraft.length} so far).</p>
      <button id="block-finish" ${state.blockDraft.length < 3 ? "disabled" : ""}>Finish</button> <button id="block-cancel">Cancel</button>`;
    $("#block-finish").onclick = finishBlock;
    $("#block-cancel").onclick = () => { state.blockDraft = []; render(); };
    return;
  }
  if (sel?.layer === "cast" && state.tool === "select") return castPanel(panel, sel.id);  // find.js
  if (state.tool === "place") return placingPanel(panel);
  if (state.tool === "prop") {
    panel.innerHTML = `<h2>Add prop</h2>` + field("Type", selectInput("proptype", state.meta.kinds.prop, state.propType))
      + `<p class="hint">Click the map where the ${esc(state.propType)} goes.</p>`;
    panel.querySelector("select").addEventListener("change", (e) => { state.propType = e.target.value; renderPanel(); });
    return;
  }
  if (!f) {
    const hints = { select: "Click a road, building, area, point of interest, prop, ramp or the spawn arrow to edit it. Drag markers to move them.",
      poi: "Click the map where the new point of interest goes.", spawn: "Click the map where the car should start.",
      ramp: "Click the map where the ramp goes." };
    panel.innerHTML = `<h2>${state.tool === "select" ? "Selection" : "Add"}</h2><p class="hint">${hints[state.tool]}</p>`;
    return;
  }
  const k = state.meta.kinds;
  let html = `<h2>${{ roads: "Road", buildings: "Building", areas: "Area", anchors: "Point of interest", props: "Prop", ramps: "Ramp", spawn: "Spawn" }[sel.layer]}</h2>`;
  if (sel.layer === "anchors" && addedPoi(sel.id)) html += field("Id", `<input name="id" value="${esc(sel.id)}" pattern="[a-z0-9_]+" title="Missions refer to a point by this id">`);
  else if (sel.layer !== "spawn") html += `<p class="id">id ${esc(sel.id)}</p>`;
  if (sel.layer === "roads") html += field("Kind", selectInput("kind", k.road, f.kind)) + field("Width m", `<input name="width" type="number" min="1" step="0.5" value="${f.width}">` + (!addedFeature("roads", sel.id) && state.ov.features?.[sel.id]?.width ? `<button id="width-reset" title="Back to the original width (times the all-roads slider)">Reset width</button>` : "")) + field("Name", `<input name="name" value="${esc(f.name)}">`);
  if (sel.layer === "buildings") html += field("Kind", selectInput("kind", k.building, f.kind)) + field("Height m", `<input name="height" type="number" min="2" step="1" value="${f.height}">`) + field("Name", `<input name="name" value="${esc(f.name)}">`);
  if (sel.layer === "areas") html += field("Kind", selectInput("kind", k.area, f.kind)) + field("Name", `<input name="name" value="${esc(f.name)}">`);
  if (sel.layer === "anchors") html += field("Type", `<input name="type" list="anchor-types" value="${esc(f.type)}" pattern="[a-z][a-z0-9_]*">`) + `<datalist id="anchor-types">${k.anchor.map((t) => `<option value="${t}">`).join("")}</datalist>` + field("Name", `<input name="name" value="${esc(f.name)}">`);
  if (sel.layer === "ramps") html += ["heading_deg", "length", "width", "height"].map((n) => field({ heading_deg: "Heading °", length: "Length m", width: "Width m", height: "Height m" }[n], `<input name="${n}" type="number" step="0.5" value="${f[n]}">`)).join("");
  if (sel.layer === "props") {
    const edited = !addedProp(sel.id) && state.ov.prop_edits?.[sel.id];
    const labels = { heading_deg: "Heading °", size: "Size", width: "Width m", color: "Colour", label: "Sign" };
    html += `<p class="hint">${esc(f.type)} · ${addedProp(sel.id) ? "added by you" : edited ? "generated, changed by you" : "generated"}</p>`;
    html += PROP_INPUTS[f.type].map((n) => field(labels[n], n === "label" ? selectInput(n, state.meta.kinds.label, f.label)
      : n === "color" ? `<input name="color" type="color" value="${esc(f.color || PROP_COLORS[f.type])}">`
        : `<input name="${n}" type="number" step="${n === "size" ? 0.1 : 0.5}" value="${f[n] ?? (n === "size" ? 1 : 0)}">`)).join("");
    if (edited) html += `<p><button id="prop-reset">Back to generated</button></p>`;
  }
  if (sel.layer === "spawn") html += field("Heading °", `<input name="heading_deg" type="number" step="15" value="${f.heading_deg}">`) + `<p class="hint">0 = north, 90 = west. Drag the arrow to move it.</p>`;
  if (sel.layer !== "spawn") html += `<p><button class="danger" id="delete">Delete</button></p>`;
  panel.innerHTML = html;

  panel.querySelectorAll("input, select").forEach((input) => {
    input.addEventListener("change", () => applyField(sel, input.name, input.type === "number" ? Number(input.value) : input.value.trim()));
  });
  $("#delete")?.addEventListener("click", () => deleteSelected(sel));
  $("#prop-reset")?.addEventListener("click", () => change((ov) => { delete ov.prop_edits[sel.id]; }));
  if (typeof designPanelExtras === "function") designPanelExtras(panel, sel, f);
  if (sel.layer === "anchors" && typeof anchorExtras === "function") anchorExtras(panel, f);
  $("#width-reset")?.addEventListener("click", () => change((ov) => { delete featureEdit(sel.id).width; if (!Object.keys(featureEdit(sel.id)).length) delete ov.features[sel.id]; }));
}

async function applyField(sel, name, value) {
  if (name === "type" && !/^[a-z][a-z0-9_]*$/.test(value)) return status("Type: lowercase letters, digits and _ only", true);
  if (typeof value === "number" && !(value > 0) && name !== "heading_deg") return status(`${name} must be above 0`, true);
  if (name === "id") return renamePoi(sel.id, value);
  if (sel.layer === "props") return editProp(sel.id, (p) => { p[name] = value; });
  await change((ov) => {
    if (sel.layer === "spawn") {
      const sp = state.city.spawn;
      ov.spawn = { position: ov.spawn?.position || sp.position, heading_deg: value };
    } else if (sel.layer === "ramps") {
      ov.ramps.find((r) => r.id === sel.id)[name] = value;
    } else if (sel.layer === "anchors" && addedPoi(sel.id)) {
      addedPoi(sel.id)[name] = value;
    } else if (addedFeature(sel.layer, sel.id)) {
      if (value === "" && name === "name") delete addedFeature(sel.layer, sel.id).name; else addedFeature(sel.layer, sel.id)[name] = value;
    } else if (name === "name" && value === "") {
      delete featureEdit(sel.id).name;
    } else {
      featureEdit(sel.id)[name] = value;
    }
  });
}

/** A point you added gets a readable id ("paco_bar"), so missions can name it. */
async function renamePoi(from, to) {
  const used = ["pois", "ramps", "roads", "buildings", "areas"].flatMap((k) => state.ov[k] || []).some((x) => x.id === to)
    || state.city.anchors.some((a) => a.id === to);
  if (to === from) return;
  if (!/^[a-z0-9_]+$/.test(to) || used) { render(); return status(used ? `Id ${to} is taken` : "Id: lowercase letters, digits and _ only", true); }
  state.selected = { layer: "anchors", id: to };
  await change((ov) => { ov.pois.find((p) => p.id === from).id = to; });
}

async function deleteSelected(sel) {
  state.selected = null;
  await change((ov) => {
    if (sel.layer === "props") {
      if (addedProp(sel.id)) ov.props = ov.props.filter((p) => p.id !== sel.id);
      else (ov.prop_edits ??= {})[sel.id] = { delete: true };
    } else if (sel.layer === "ramps") ov.ramps = ov.ramps.filter((r) => r.id !== sel.id);
    else if (sel.layer === "anchors" && addedPoi(sel.id)) ov.pois = ov.pois.filter((p) => p.id !== sel.id);
    else if (addedFeature(sel.layer, sel.id)) ov[sel.layer] = ov[sel.layer].filter((f) => f.id !== sel.id);
    else featureEdit(sel.id).delete = true;
  });
}

async function movePoi(id, latlng) {
  await change((ov) => {
    const p = addedPoi(id);
    if (p) p.position = ll(latlng);
    else featureEdit(id).position = ll(latlng);
  });
}

async function setSpawn(latlng) {
  await change((ov) => { ov.spawn = { position: ll(latlng), heading_deg: ov.spawn?.heading_deg ?? state.city.spawn.heading_deg }; });
}

function renderEdits() {
  const ov = state.ov;
  const items = [];
  for (const [id, f] of Object.entries(ov.features || {})) {
    const what = f.delete ? "deleted" : Object.keys(f).join(", ");
    items.push({ text: `${id}: ${what}`, revert: (o) => { delete o.features[id]; } });
  }
  (ov.pois || []).forEach((p) => items.push({ text: `${p.id}: new ${p.type} “${p.name}”`, revert: (o) => { o.pois = o.pois.filter((x) => x.id !== p.id); } }));
  (ov.props || []).forEach((p) => items.push({ text: `${p.id}: new ${p.type}`, revert: (o) => { o.props = o.props.filter((x) => x.id !== p.id); } }));
  for (const [id, e] of Object.entries(ov.prop_edits || {})) {
    items.push({ text: `${id}: ${e.delete ? "deleted" : Object.keys(e).join(", ")}`, revert: (o) => { delete o.prop_edits[id]; } });
  }
  (ov.ramps || []).forEach((r) => items.push({ text: `${r.id}: new ramp`, revert: (o) => { o.ramps = o.ramps.filter((x) => x.id !== r.id); } }));
  for (const [layer, what] of [["roads", "road"], ["buildings", "building"], ["areas", "area"]]) {
    (ov[layer] || []).forEach((f) => items.push({ text: `${f.id}: new ${f.kind} ${what}${f.name ? ` “${f.name}”` : ""}`, revert: (o) => { o[layer] = o[layer].filter((x) => x.id !== f.id); } }));
  }
  (ov.blocks || []).forEach((b, i) => items.push({ text: `blocked area ${i + 1}`, revert: (o) => { o.blocks.splice(i, 1); } }));
  const sig = ov.signals || {};
  if ((sig.auto || []).length) items.push({ text: `${sig.auto.length} automatic traffic lights`, revert: (o) => { o.signals.auto = []; } });
  const cwa = (ov.crossings || {}).auto || [];
  if (cwa.length) items.push({ text: `${cwa.length} automatic crosswalks`, revert: (o) => { o.crossings = { auto: [] }; } });
  if ((sig.add || []).length) items.push({ text: `${sig.add.length} traffic lights added`, revert: (o) => { o.signals.add = []; } });
  if ((sig.remove || []).length) items.push({ text: `${sig.remove.length} traffic lights removed`, revert: (o) => { o.signals.remove = []; } });
  if (ov.spawn) items.push({ text: "spawn moved", revert: (o) => { delete o.spawn; } });
  if (ov.road_scale) items.push({ text: `all roads ${Math.round(ov.road_scale * 100)}% wide`, revert: (o) => { delete o.road_scale; } });
  if (ov.aerial) items.push({ text: "traced on the aerial photo (credited)", revert: (o) => { delete o.aerial; } });
  if (ov.name) items.push({ text: `renamed “${ov.name}”`, revert: (o) => { delete o.name; } });
  $("#edit-count").textContent = items.length ? `(${items.length})` : "";
  const ul = $("#edits");
  ul.innerHTML = "";
  items.forEach((it) => {
    const li = document.createElement("li");
    li.innerHTML = `<span>${esc(it.text)}</span>`;
    const b = document.createElement("button");
    b.textContent = "Revert";
    b.onclick = () => change(it.revert);
    li.appendChild(b);
    ul.appendChild(li);
  });
}

// --- map clicks and tools -----------------------------------------------------------------------------

function onFeatureClick(e, layer, id) {
  if (state.tool !== "select") return; // let the map click handler add things on top of features
  L.DomEvent.stopPropagation(e);
  select(layer, id);
}

map.on("click", async (e) => {
  const p = ll(e.latlng);
  if (state.tool === "select") {
    state.selected = null;
    render();
  } else if (state.tool === "poi") {
    const id = nextId("p");
    state.selected = { layer: "anchors", id };
    setTool("select");
    await change((ov) => { (ov.pois ??= []).push({ id, type: DEFAULT_POI_TYPE, name: "New place", position: p }); });
  } else if (state.tool === "prop") {
    const id = nextId("pr"), type = state.propType;
    state.selected = { layer: "props", id };
    showLayer("props");
    setTool("select");
    await change((ov) => { (ov.props ??= []).push({ id, type, position: p, ...propDefaults(type) }); });
  } else if (state.tool === "place") {
    await placeCharacter(p);
  } else if (state.tool === "spawn") {
    setTool("select");
    state.selected = { layer: "spawn", id: "spawn" };
    await setSpawn(e.latlng);
  } else if (state.tool === "ramp") {
    const id = nextId("r");
    state.selected = { layer: "ramps", id };
    setTool("select");
    await change((ov) => { (ov.ramps ??= []).push({ id, position: p, heading_deg: 0, length: 14, width: 8, height: 2.2 }); });
  } else if (state.tool === "block") {
    state.blockDraft.push(p);
    render();
  }
});

async function finishBlock() {
  if (state.blockDraft.length < 3) return;
  const poly = state.blockDraft;
  state.blockDraft = [];
  setTool("select");
  await change((ov) => { (ov.blocks ??= []).push(poly); });
}

/** Turns a layer's checkbox on (a new or found item must be visible). */
function showLayer(name) {
  const box = document.querySelector(`[data-layer="${name}"]`);
  if (box.checked) return;
  box.checked = true;
  box.dispatchEvent(new Event("change"));
}

function setTool(tool) {
  state.tool = tool;
  if (tool !== "block") state.blockDraft = [];
  if (typeof designToolChanged === "function") designToolChanged(tool);
  document.querySelectorAll("#tools button").forEach((b) => b.classList.toggle("active", b.dataset.tool === tool));
  map.getContainer().style.cursor = tool === "select" ? "" : "crosshair";
  if (tool === "block" || ["road", "building", "area"].includes(tool)) map.doubleClickZoom.disable(); else map.doubleClickZoom.enable();
  render();
}

document.querySelectorAll("#tools button").forEach((b) => b.addEventListener("click", () => setTool(b.dataset.tool)));
document.querySelectorAll("[data-layer]").forEach((cb) => cb.addEventListener("change", () => {
  const g = layers[cb.dataset.layer];
  if (cb.checked) g.addTo(map); else map.removeLayer(g);
  if (cb.dataset.layer === "props" || cb.dataset.layer === "signals") render();
  if (cb.dataset.layer === "ramps") cb.checked ? layers.blocks.addTo(map) : map.removeLayer(layers.blocks);
}));
$("#osm-bg").addEventListener("change", (e) => { if (e.target.checked) osmTiles.addTo(map); else map.removeLayer(osmTiles); });
$("#aerial-bg").addEventListener("change", (e) => { if (e.target.checked) aerialTiles.addTo(map); else map.removeLayer(aerialTiles); });
$("#city-name").addEventListener("change", (e) => change((ov) => { const v = e.target.value.trim(); if (v) ov.name = v; else delete ov.name; }));
$("#undo").addEventListener("click", undo);
$("#save").addEventListener("click", save);
$("#export").addEventListener("click", exportPackage);
map.on("zoomend", render);

document.addEventListener("keydown", (e) => {
  if (e.target.matches("input, select")) return;
  if ((e.ctrlKey || e.metaKey) && e.key === "z") { e.preventDefault(); undo(); }
  else if ((e.ctrlKey || e.metaKey) && e.key === "s") { e.preventDefault(); save(); }
  else if (e.key === "Escape") { setTool("select"); state.selected = null; render(); }
  else if (e.key === "Enter" && state.tool === "block") finishBlock();
  else if ((e.key === "Delete" || e.key === "Backspace") && state.tool === "select" && state.selected && !["spawn", "cast"].includes(state.selected.layer)) deleteSelected(state.selected);
});

window.addEventListener("beforeunload", (e) => { if (state.dirty) { e.preventDefault(); e.returnValue = ""; } });

async function save() {
  try {
    await api("PUT", "/api/overrides", state.ov);
    state.dirty = false;
    status("Saved overrides.json");
  } catch (e) { status(e.message, true); }
}

async function exportPackage() {
  status("Exporting…");
  try {
    const r = await api("POST", "/api/export", state.ov);
    state.dirty = false;
    const c = r.counts;
    status(`Exported: ${c.chunks} chunks, ${c.roads} roads, ${c.buildings} buildings, ${c.areas} areas, ${c.anchors} points of interest, ${c.ramps} ramps`);
  } catch (e) { status(e.message, true); }
}

// --- start --------------------------------------------------------------------------------------------

(async () => {
  try {
    const data = await api("GET", "/api/city");
    state.meta = data;
    state.ov = data.overrides;
    state.city = data.city;
    document.title = `citygen · ${data.id}`;
    $("#attribution").textContent = data.attribution;
    map.fitBounds(data.bbox);
    render();
    status("Ready");
  } catch (e) {
    status(e.message, true);
  }
})();

document.addEventListener("module-shown", (e) => { if (e.detail === "map") map.invalidateSize(); });
