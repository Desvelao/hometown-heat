// citygen editor, map tab: the Find view (search and filter characters, points of interest, props, ramps and the
// spawn; a click selects) and the Characters layer. Shares app.js's `state`, `map`, `layers`, `change`, `select`.
// A character's spot is worked out here from the points as you are editing them, so it follows a drag at once.
"use strict";

const FIND_MAX = 200;
const find = { cast: [], entries: [], placing: null, pack: null };
const route = { missions: [], value: "", asked: "", data: null };  // value: "pack|mission id" of the drawn one  // pack: whose characters show ("" all)

async function loadCast() {
  try { find.cast = (await api("GET", "/api/cast")).cast; } catch (e) { find.cast = []; }
  find.pack ??= find.cast.find((c) => c.default)?.pack ?? "";  // start on the story this city plays
  try { route.missions = (await api("GET", "/api/missions")).packs; } catch (e) { route.missions = []; }
  route.asked = "";  // the files may have changed
  $("#route-mission").innerHTML = `<option value="">(pick a mission)</option>` + route.missions.map((p) =>
    `<optgroup label="${esc(p.title)}">${p.missions.map((m) => `<option value="${esc(`${p.key}|${m.id}`)}">${esc(m.id)}: ${esc(m.title || "")}</option>`).join("")}</optgroup>`).join("");
  $("#route-mission").value = route.value;
  if (state.city) render();
}

// --- characters ---------------------------------------------------------------------------------------

function nearestOfType(type) {
  const spawn = L.latLng(state.city.spawn.position);
  return state.city.anchors.filter((a) => a.type === type)
    .sort((a, b) => spawn.distanceTo(a.position) - spawn.distanceTo(b.position))[0];
}

/** Where a place spec puts someone, as Places.resolve / crew_homes would: {mode: point | type | road | phone | missing, anchor}. */
function spotOf(spec, crew) {
  const byId = (id) => state.city.anchors.find((a) => a.id === id);
  if (!spec) return { mode: "phone" };
  if (spec.crew_home) {
    if (byId(crew?.anchor)) return { mode: "point", anchor: byId(crew.anchor) };
    const found = (crew?.home || []).map(nearestOfType).find(Boolean);
    return found ? { mode: "type", anchor: found } : { mode: "road" };
  }
  if (spec.anchor && byId(spec.anchor)) return { mode: "point", anchor: byId(spec.anchor) };
  for (const t of [...(spec.type || []), ...(spec.fallback || [])]) {
    if (t === "road") return { mode: "road" };
    if (nearestOfType(t)) return { mode: "type", anchor: nearestOfType(t) };
  }
  return { mode: spec.road ? "road" : "missing" };
}

/** One entry per character and spot, with everything that happens there. */
function castEntries() {
  const out = new Map();
  for (const c of find.cast) {
    const spot = spotOf(c.place, c.crew);
    const where = spot.anchor?.id ?? `${spot.mode}:${JSON.stringify(c.place)}`;
    const key = `${c.pack}|${c.name}|${where}`;
    const entry = out.get(key) ?? { key, pack: c.pack, pack_title: c.pack_title, name: c.name, color: c.color,
      initials: c.initials, spot, roles: [], also: new Set() };
    entry.roles.push(c);
    c.also.forEach((n) => entry.also.add(n));
    out.set(key, entry);
  }
  return [...out.values()];
}

const SPOT_TEXT = {
  point: (e) => `at ${e.spot.anchor.name || e.spot.anchor.id}`,
  type: (e) => `about ${e.spot.anchor.name || e.spot.anchor.type} (by kind of place)`,
  road: () => "a random road near the player",
  phone: () => "on the phone",
  missing: () => "no such place in this city",
};

function drawCast() {
  layers.cast.clearLayers();
  const stacked = {};
  for (const e of find.entries) {
    if (!e.spot.anchor || (find.pack && e.pack !== find.pack)) continue;
    const n = stacked[e.spot.anchor.id] = (stacked[e.spot.anchor.id] ?? -1) + 1;  // side by side on one point
    const stand = e.spot.anchor.roadside;
    L.polyline([e.spot.anchor.position, stand], { color: "#111", weight: 1, dashArray: "3 3", interactive: false }).addTo(layers.cast);
    L.marker(stand, {
      title: `${e.name}: ${SPOT_TEXT[e.spot.mode](e)}`, zIndexOffset: 500,
      icon: L.divIcon({ className: "", iconSize: [28, 18], iconAnchor: [14 - n * 28, 9],
        html: `<div class="cast-icon${e.spot.mode === "type" ? " approx" : ""}${isSelected("cast", e.key) ? " selected" : ""}" style="background:${esc(e.color || "#444")}">${esc(e.initials || e.name[0])}</div>` }),
    }).on("click", (ev) => onFeatureClick(ev, "cast", e.key)).addTo(layers.cast);
  }
}

function castPanel(panel, key) {
  const e = find.entries.find((x) => x.key === key);
  if (!e) { panel.innerHTML = `<h2>Character</h2><p class="hint">Gone: it moved. Pick it again in the list.</p>`; return; }
  const spec = e.roles[0].place, spot = e.spot;
  const uses = e.roles.map((r) => `<li>${r.role === "boss" ? "gives the crew's jobs" : `${esc(r.mission_title)} <small>(${esc(r.mission)}, step ${r.objective + 1})</small>`}</li>`).join("");
  const wanted = spec?.anchor || (spec?.crew_home && e.roles[0].crew?.anchor);
  let action = "";
  if (spot.mode === "point") action = `<p><button id="cast-point">Select the point to move it</button></p>`;
  else if (spot.mode !== "phone" && wanted) action = `<p><button id="cast-fix">Add the point “${esc(wanted)}”…</button></p>`;
  else if (spot.mode !== "phone" && !spec.crew_home) action = `<p><button id="cast-fix">Fix a place…</button></p>`;
  panel.innerHTML = `<h2>Character</h2><p><strong>${esc(e.name)}</strong> · ${esc(e.pack_title)}</p>
    <p class="hint">${esc(SPOT_TEXT[spot.mode](e))}${spot.anchor ? ` · id ${esc(spot.anchor.id)}` : ""}${e.also.size ? ` · with ${esc([...e.also].join(", "))}` : ""}</p>
    <ul>${uses}</ul>${action}`;
  if (spot.anchor) {
    const pack = route.missions.find((p) => p.key === e.pack);
    panel.append(playButton(() => `${pack ? `--missions=${pack.id} ` : ""}--at=${spot.anchor.xz.join(",")}`, "Play here"));
  }
  panel.querySelector("#cast-point")?.addEventListener("click", () => select("anchors", spot.anchor.id));
  panel.querySelector("#cast-fix")?.addEventListener("click", () => startPlacing(e, wanted));
}

// --- play from here -----------------------------------------------------------------------------------

/** A button that shows the command to play with those arguments. */
function playButton(args, label) {
  const b = document.createElement("button");
  b.className = "play";
  b.textContent = `▶ ${label}`;
  b.addEventListener("click", () => {
    $("#play-text").textContent = `make play CITY=${state.meta.id} ARGS="${args()}"`;
    $("#play-warn").hidden = !state.dirty;
    $("#play-copy").textContent = "Copy";
    $("#play-cmd").showModal();
  });
  return b;
}

// --- mission route (the server works it out: route.py) ------------------------------------------------

async function routeRender() {
  drawRoute();
  const key = route.value + JSON.stringify(state.ov);
  if (!route.value || key === route.asked) return;
  route.asked = key;
  const [pack, id] = route.value.split("|");
  try { route.data = await api("POST", "/api/route", { pack, id, overrides: state.ov }); } catch (e) { route.data = null; status(e.message, true); }
  if (key === route.asked) drawRoute();  // else a newer question is on its way
}

function drawRoute() {
  layers.route.clearLayers();
  const data = route.value && route.data, box = $("#route-steps");
  if (!data) { box.innerHTML = ""; return; }
  L.circleMarker(data.start, { radius: 7, color: "#111", fillColor: "#fff", fillOpacity: 1 }).bindTooltip("start").addTo(layers.route);
  for (const s of data.steps) {
    if (s.path.length) L.polyline(s.path, { color: s.flags.length ? "#d6332b" : "#1d4fd6", weight: 4, opacity: 0.7, interactive: false }).addTo(layers.route);
    if (s.at) L.marker(s.at, { title: s.text, zIndexOffset: 800, icon: L.divIcon({ className: "", iconSize: [20, 20], iconAnchor: [10, -2], html: `<div class="route-icon">${s.n}</div>` }) }).addTo(layers.route);
  }
  const where = { road: (s) => `somewhere ${s.range[0]}–${s.range[1]} m away`, phone: () => "phone call", missing: () => "nowhere", none: () => "" };
  box.innerHTML = `<ol>${data.steps.map((s) => {
    const facts = [s.distance != null ? `${s.distance} m` : where[s.mode]?.(s) ?? "", s.estimate != null ? `about ${s.estimate} s` : "",
      s.limit != null ? `limit ${Math.round(s.limit)} s` : ""].filter(Boolean).join(" · ");
    return `<li><button data-step="${s.n}">${esc(s.text)}<small>${esc(s.type)}${facts ? ` · ${esc(facts)}` : ""}</small>${s.flags.map((f) => `<small class="flag">⚠ ${esc(f)}</small>`).join("")}</button></li>`;
  }).join("")}</ol>`;
  const [key, id] = route.value.split("|"), pack = route.missions.find((p) => p.key === key);
  box.append(playButton(() => `--missions=${pack?.id ?? key.split(":")[1]} --mission=${id}`, "Play this mission"));
}

function showRoute(value) {
  route.value = value;
  route.data = null;
  route.asked = "";
  $("#route-mission").value = value;
  routeRender().then(() => {
    const points = route.data ? [route.data.start, ...route.data.steps.flatMap((s) => s.path), ...route.data.steps.map((s) => s.at).filter(Boolean)] : [];
    if (points.length > 1) map.fitBounds(points, { padding: [30, 30], animate: false });
  });
}

// --- where the game really puts things --------------------------------------------------------------

const FAR_FROM_POINT = 15;  // metres

/** For a selected point: the road spot cars and targets use, drawn and, when it is far, warned about. */
function anchorExtras(panel, a) {
  const off = Math.round(map.distance(a.position, a.on_road));
  L.polyline([a.position, a.on_road], { color: "#f2b134", weight: 2, dashArray: "4 4", interactive: false }).addTo(layers.cast);
  L.circleMarker(a.on_road, { radius: 6, weight: 3, color: "#f2b134", fillOpacity: 0 }).bindTooltip("cars and targets").addTo(layers.cast);
  const note = document.createElement("p");
  note.className = off > FAR_FROM_POINT ? "hint warn" : "hint";
  note.textContent = off > FAR_FROM_POINT ? `⚠ The nearest road is ${off} m away: things appear there, not on the point.`
    : `In the game: cars and targets on the road (ring), ${off} m away; people beside it.`;
  const del = panel.querySelector("#delete");
  if (del) del.closest("p").before(note); else panel.append(note);
  note.after(playButton(() => `--at=${a.xz.join(",")}`, "Play here"));
}

// --- fixing a character's place -----------------------------------------------------------------------

const slug = (s) => s.toLowerCase().normalize("NFD").replace(/[^a-z0-9]+/g, "_").replace(/^_+|_+$/g, "");

function startPlacing(entry, wanted) {
  let id = wanted;
  if (!id) {
    id = prompt(`Id for ${entry.name}'s point (lowercase letters, digits, _):`, slug(entry.name));
    if (!id) return;
    if (!/^[a-z0-9_]+$/.test(id) || state.city.anchors.some((a) => a.id === id)) return status(`Id ${id} is invalid or taken`, true);
    const missions = [...new Set(entry.roles.map((r) => r.mission))].join(", ");
    if (!confirm(`This changes and saves ${missions} (pack “${entry.pack_title}”) so ${entry.name} stands at “${id}”.\n\nThe point itself is saved when you press Export.`)) return;
  }
  find.placing = { entry, id, rewrite: !wanted };
  setTool("place");
}

function placingPanel(panel) {
  panel.innerHTML = `<h2>Fix a place</h2><p class="hint">Click the map where ${esc(find.placing.entry.name)} should stand. Esc cancels.</p>`;
}

async function placeCharacter(position) {
  const { entry, id, rewrite } = find.placing;
  find.placing = null;
  const spec = entry.roles[0].place || {};
  const type = spec.type?.[0] ?? entry.roles[0].crew?.home?.[0] ?? "meet";
  state.selected = { layer: "anchors", id };
  setTool("select");
  if (rewrite && !await useInMissions(entry, id)) return;
  await change((ov) => { (ov.pois ??= []).push({ id, type, name: entry.name, position }); });
  await loadCast();
  if (rewrite) status(`${entry.name} stands at ${id}. Missions saved; press Export to save the point.`);
}

/** Points the entry's objectives at anchor `id`, keeping what they had as the fallback. */
async function useInMissions(entry, id) {
  try {
    const pack = (await api("GET", "/api/missions")).packs.find((p) => p.key === entry.pack);
    for (const mid of new Set(entry.roles.map((r) => r.mission))) {
      const mission = pack.missions.find((m) => m.id === mid);
      for (const r of entry.roles.filter((x) => x.mission === mid)) {
        const place = mission.objectives[r.objective].place;
        mission.objectives[r.objective].place = { anchor: id, ...place };
      }
      await api("PUT", "/api/missions", { pack: entry.pack, mission });
    }
    return true;
  } catch (e) {
    status(e.message, true);
    return false;
  }
}

// --- the list -----------------------------------------------------------------------------------------

/** Everything that can be found: {layer, id, title, sub, type, source, position, pack, text}. */
function findItems() {
  const c = state.city, ov = state.ov;
  const items = find.entries.map((e) => ({ layer: "cast", id: e.key, title: e.name, sub: `${SPOT_TEXT[e.spot.mode](e)}`,
    type: e.roles.some((r) => r.role === "boss") ? "boss" : "contact", source: "", position: e.spot.anchor?.position, pack: e.pack,
    text: [e.name, ...e.also, e.pack_title, e.spot.anchor?.id, ...e.roles.flatMap((r) => [r.mission, r.mission_title])].join(" ") }));
  for (const a of c.anchors) {
    items.push({ layer: "anchors", id: a.id, title: a.name || a.type, sub: `${a.type} · ${a.id}`, type: a.type,
      source: addedPoi(a.id) || ov.features?.[a.id] ? "you" : "osm", position: a.position, text: `${a.name} ${a.id} ${a.type}` });
  }
  for (const r of c.ramps) items.push({ layer: "ramps", id: r.id, title: "Ramp", sub: r.id, type: "ramp",
    source: (ov.ramps || []).some((x) => x.id === r.id) ? "you" : "generated", position: r.position, text: `ramp ${r.id}` });
  items.push({ layer: "spawn", id: "spawn", title: "Spawn", sub: "where the player starts", type: "spawn",
    source: ov.spawn ? "you" : "generated", position: c.spawn.position, text: "spawn start player" });
  for (const p of c.props || []) {
    items.push({ layer: "props", id: p.id, title: p.label ? `${p.type} ${p.label}` : p.type, sub: p.id, type: p.type,
      source: addedProp(p.id) || ov.prop_edits?.[p.id] ? "you" : "generated", position: p.position, text: `${p.type} ${p.label ?? ""} ${p.id}` });
  }
  return items;
}

/** Fills a filter's options, keeping what is picked if it is still there. */
function fillFilter(select, blank, values) {
  const cur = select.value;
  select.innerHTML = `<option value="">${esc(blank)}</option>` + values.map(([v, label]) => `<option value="${esc(v)}">${esc(label)}</option>`).join("");
  select.value = values.some(([v]) => v === cur) ? cur : "";
}

function findRender() {
  find.entries = castEntries();
  drawCast();
  routeRender();
  if (!$("#map-side").classList.contains("finding")) return;
  const cat = $("#find-cat").value, category = (i) => (i.layer === "spawn" ? "ramps" : i.layer);
  const items = findItems().filter((i) => !cat || category(i) === cat);
  fillFilter($("#find-type"), "Any type", [...new Set(items.map((i) => i.type))].sort().map((t) => [t, t]));
  fillFilter($("#find-pack"), "Any story pack", [...new Map(find.cast.map((c) => [c.pack, c.pack_title]))]);
  $("#find-pack").value = find.pack || "";
  const q = $("#find-q").value.trim().toLowerCase(), type = $("#find-type").value, source = $("#find-source").value;
  const bounds = $("#find-view").checked ? map.getBounds() : null;
  const hits = items.filter((i) => (!type || i.type === type) && (!source || i.source === source) && (!find.pack || i.layer !== "cast" || i.pack === find.pack)
    && (!q || i.text.toLowerCase().includes(q)) && (!bounds || (i.position && bounds.contains(i.position))));
  $("#find-count").textContent = `${hits.length} result${hits.length === 1 ? "" : "s"}${hits.length > FIND_MAX ? `, first ${FIND_MAX} shown: refine the search` : ""}`;
  find.hits = hits.slice(0, FIND_MAX);
  $("#find-list").innerHTML = find.hits.map((i, n) => `<li><button data-n="${n}" class="${isSelected(i.layer, i.id) ? "active" : ""}">${esc(i.title)}<small>${esc(i.sub)}</small></button></li>`).join("");
}

function showFound(item) {
  if (state.tool !== "select") setTool("select");
  if (item.layer === "props" || item.layer === "anchors" || item.layer === "cast") showLayer(item.layer);
  if (item.layer === "ramps" || item.layer === "spawn") showLayer("ramps");
  state.selected = { layer: item.layer, id: item.id };
  if (item.position) map.setView(item.position, Math.max(map.getZoom(), 18), { animate: false });
  render();
}

// --- wiring -------------------------------------------------------------------------------------------

document.querySelectorAll("#side-tabs button").forEach((b) => b.addEventListener("click", () => {
  $("#map-side").classList.toggle("finding", b.dataset.side === "find");
  document.querySelectorAll("#side-tabs button").forEach((x) => x.classList.toggle("active", x === b));
  if (state.city) render();
}));
$("#find-q").addEventListener("input", findRender);
$("#find-pack").addEventListener("change", (e) => { find.pack = e.target.value; render(); });
["#find-cat", "#find-type", "#find-source", "#find-view"].forEach((id) => $(id).addEventListener("change", findRender));
$("#find-list").addEventListener("click", (e) => {
  const b = e.target.closest("button");
  if (b) showFound(find.hits[Number(b.dataset.n)]);
});
$("#play-close").addEventListener("click", () => $("#play-cmd").close());
$("#play-copy").addEventListener("click", async () => {
  await navigator.clipboard.writeText($("#play-text").textContent);
  $("#play-copy").textContent = "Copied";
});
$("#route-mission").addEventListener("change", (e) => showRoute(e.target.value));
$("#route-steps").addEventListener("click", (e) => {
  const s = route.data?.steps[Number(e.target.closest("button")?.dataset.step) - 1];
  if (s?.at) map.setView(s.at, Math.max(map.getZoom(), 18), { animate: false });
});
document.addEventListener("module-open", async (e) => {  // from the Missions tab: draw this mission
  if (e.detail.module !== "map") return;
  document.querySelector("#side-tabs [data-side=find]").click();
  await loadCast();
  map.invalidateSize();
  showRoute(`${e.detail.pack}|${e.detail.id}`);
});
map.on("moveend", () => { if (state.city && $("#find-view").checked) findRender(); });
document.addEventListener("module-shown", (e) => { if (e.detail === "map") loadCast(); });  // packs change in other tabs
loadCast();
