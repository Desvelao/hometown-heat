// citygen editor, New area module. Pick an area of OpenStreetMap on the map (search a place, then draw a
// rectangle or take the current view), name it and generate a city from it. The server (areas.py) checks the area,
// builds in a background job and never touches an existing city; this page draws, measures and polls that job.
"use strict";

(() => {
  const $ = (sel) => document.querySelector(sel);
  // The server's check is the real one (steps/area.py); these only tell you early. A 0.2 degree side is about 22 km.
  const MAX_SPAN = 0.2, SOFT_KM = 3, MIN_M = 150, ID_RE = /^[a-z0-9][a-z0-9_-]*$/, M_PER_DEG = 111320;
  const S = { map: null, rect: null, handles: [], bbox: null, drawing: false, start: null, prev: null, cities: [], city: null, idTouched: false, timer: null, job: null, ready: false };

  const slug = (t) => t.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/[^a-z0-9]+/g, "_").replace(/^_+|_+$/g, "").slice(0, 40);

  function measure([s, w, n, e]) {
    return { width: (e - w) * M_PER_DEG * Math.cos(((s + n) / 2) * Math.PI / 180), height: (n - s) * M_PER_DEG };
  }
  const km = (m) => (m / 1000).toFixed(m < 10000 ? 2 : 1);

  /** {error, warn}: what is wrong with the area (error: the server would refuse) or worth a thought. */
  function judge(b) {
    if (!b) return {};
    const [s, w, n, e] = b, m = measure(b);
    if (n - s > MAX_SPAN + 1e-9 || e - w > MAX_SPAN + 1e-9) return { error: "Too large: the area can be at most about 22 km a side. Draw a neighbourhood." };
    if (!(s >= -90 && n <= 90 && w >= -180 && e <= 180)) return { error: "That is outside the map." };
    if (Math.min(m.width, m.height) < MIN_M) return { warn: "Very small: the city would be only a few streets." };
    if (Math.max(m.width, m.height) > SOFT_KM * 1000) return { warn: `Large: a slow download and a heavy city for a phone (the sample, Gràcia, is 0.9 × 0.9 km).` };
    return {};
  }

  // --- the rectangle -------------------------------------------------------------------------------

  function normalize(a, b) { return [Math.min(a.lat, b.lat), Math.min(a.lng, b.lng), Math.max(a.lat, b.lat), Math.max(a.lng, b.lng)]; }

  function setBbox(b) {
    S.bbox = b;
    if (!b) { S.rect?.remove(); S.rect = null; for (const h of S.handles) h.remove(); S.handles = []; refresh(); return; }
    const bounds = [[b[0], b[1]], [b[2], b[3]]];
    if (!S.rect) S.rect = L.rectangle(bounds, { color: "#e0453a", weight: 2, fillOpacity: 0.12, interactive: false }).addTo(S.map);
    else S.rect.setBounds(bounds);
    const corners = [[b[0], b[1]], [b[2], b[3]]];
    if (!S.handles.length) {
      S.handles = corners.map((c) => {
        const h = L.marker(c, { draggable: true, icon: L.divIcon({ className: "ar-handle", iconSize: [14, 14] }) }).addTo(S.map);
        h.on("drag", () => { S.bbox = normalize(S.handles[0].getLatLng(), S.handles[1].getLatLng()); S.rect.setBounds([[S.bbox[0], S.bbox[1]], [S.bbox[2], S.bbox[3]]]); refresh(); });
        h.on("dragend", () => setBbox(S.bbox));
        return h;
      });
    } else S.handles.forEach((h, i) => h.setLatLng(corners[i]));
    refresh();
  }

  function setDrawing(on) {
    S.drawing = on;
    $("#ar-draw").classList.toggle("active", on);
    $("#ar-map").classList.toggle("drawing", on);
    if (on) S.map.dragging.disable(); else S.map.dragging.enable();
  }

  function wireMap() {
    S.map.on("mousedown", (e) => { if (S.drawing) { S.start = e.latlng; S.prev = S.bbox; } });
    S.map.on("mousemove", (e) => { if (S.drawing && S.start) setBbox(normalize(S.start, e.latlng)); });
    S.map.on("mouseup", (e) => {
      if (!S.drawing || !S.start) return;
      const b = normalize(S.start, e.latlng);
      S.start = null;
      setDrawing(false);
      if (b[2] - b[0] < 1e-5 || b[3] - b[1] < 1e-5) setBbox(S.prev);  // a click, not a drag: keep what you had
      else setBbox(b);
    });
    S.map.on("moveend", () => { const c = S.map.getCenter(); localStorage.setItem("citygen-areas-view", JSON.stringify([c.lat, c.lng, S.map.getZoom()])); });
  }

  // --- readout and the form ------------------------------------------------------------------------

  function idProblem() {
    const id = $("#ar-id").value;
    if (!id) return "";
    if (!ID_RE.test(id) || id.startsWith("_")) return "Use lowercase letters, digits, - and _.";
    if (S.cities.some((c) => c.id === id)) return `A city called ${id} already exists: pick another id.`;
    return "";
  }

  function refresh() {
    const j = judge(S.bbox), m = S.bbox && measure(S.bbox);
    $("#ar-readout").innerHTML = !S.bbox ? "<span class='hint'>No area yet: search a place, then draw one.</span>"
      : `<div class="big">${km(m.width)} × ${km(m.height)} km</div>${((m.width * m.height) / 1e6).toFixed(2)} km²`
        + (j.error ? `<div class="bad">${esc(j.error)}</div>` : "") + (j.warn ? `<div class="warn">${esc(j.warn)}</div>` : "");
    const problem = idProblem();
    $("#ar-idmsg").textContent = problem;
    $("#ar-idmsg").classList.toggle("bad", !!problem);
    const running = S.job?.state === "running";
    $("#ar-go").disabled = running || !S.bbox || !!j.error || !$("#ar-name").value.trim() || !$("#ar-id").value || !!problem;
    $("#ar-draw").disabled = running;
  }

  function renderCities() {
    $("#ar-cities").innerHTML = S.cities.map((c) => {
      const size = c.size_m ? `${km(c.size_m[0])} × ${km(c.size_m[1])} km` : "";
      return `<li><span class="what"><b>${esc(c.name)}</b> <small>${esc(c.id)} · ${size}${c.editable ? "" : " · hand-made"}${c.id === S.city ? ' · <span class="open">open</span>' : ""}</small></span>
        <button data-act="open" data-id="${esc(c.id)}" ${c.id === S.city ? "disabled" : ""}>Open</button>
        <button class="danger" data-act="delete" data-id="${esc(c.id)}">Delete…</button></li>`;
    }).join("") || "<li class='hint'>No cities yet: generate one above.</li>";
  }

  async function removeCity(id) {
    const { body: info } = await post("/api/cities/uses", { id });
    if (!info.ok) { $("#ar-progress").innerHTML = `<div class="err">${(info.errors || []).map(esc).join("<br>")}</div>`; return; }
    const s = info.summary, e = s.edits;
    const edits = [e.pois && `${e.pois} point${e.pois === 1 ? "" : "s"} of interest`, e.ramps && `${e.ramps} ramp${e.ramps === 1 ? "" : "s"}`,
      e.blocks && `${e.blocks} blocked area${e.blocks === 1 ? "" : "s"}`, e.features && `${e.features} road/building edit${e.features === 1 ? "" : "s"}`, e.spawn && "a moved spawn point"].filter(Boolean);
    const lines = [`Delete the city "${s.name}" (${s.id}, ${s.megabytes} MB)?`, "",
      edits.length ? `Your edits go with it: ${edits.join(", ")}.` : "It has no edits of yours.",
      s.packs.length ? `Its own mission packs go with it: ${s.packs.join(", ")}.` : "It has no mission packs of its own.",
      ...info.soft.map((x) => `• ${x}`), "", "A zip copy is kept in the .trash folder next to the cities."];
    if (!confirm(lines.join("\n"))) return;
    const typed = prompt(`To delete the whole city, type its id (${s.id}):`, "");
    if (typed === null) return;
    const { status, body } = await send("DELETE", "/api/cities", { id, confirm: typed.trim() });
    if (status !== 200) { $("#ar-progress").innerHTML = `<div class="err">${(body.errors || []).map((x) => "✖ " + esc(x)).join("<br>")}</div>`; return; }
    sessionStorage.setItem("citygen-module", "areas");  // every tab and the city menu read the cities again
    location.reload();
  }

  async function send(method, path, body) {
    const res = await fetch(path, { method, headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
    return { status: res.status, body: await res.json() };
  }
  const post = (path, body) => send("POST", path, body);

  async function loadCities() {
    const info = await (await fetch("/api/modules")).json();
    S.cities = info.cities || [];
    S.city = info.city;
    renderCities();
    refresh();
  }

  async function search(e) {
    e.preventDefault();
    const q = $("#ar-q").value.trim();
    if (!q) return;
    $("#ar-results").innerHTML = "<li class='hint'>Searching…</li>";
    const { body } = await post("/api/areas/search", { q });
    if (!body.ok) { $("#ar-results").innerHTML = `<li class="bad">${esc((body.errors || ["search failed"])[0])}</li>`; return; }
    $("#ar-results").innerHTML = body.places.map((p, i) => `<li><button data-i="${i}">${esc(p.name)}</button></li>`).join("") || "<li class='hint'>Nothing found.</li>";
    S.places = body.places;
  }

  function usePlace(p) {
    const [s, w, n, e] = p.bbox;
    S.map.fitBounds([[s, w], [n, e]]);
    if (!judge(p.bbox).error) setBbox(p.bbox); else $("#ar-readout").innerHTML = "<div class='bad'>That place is bigger than a city can be: zoom in and draw an area inside it.</div>";
    if (!$("#ar-name").value.trim()) { $("#ar-name").value = p.name.split(",")[0].trim(); onName(); }
  }

  function onName() { if (!S.idTouched) $("#ar-id").value = slug($("#ar-name").value); refresh(); }

  // --- generating ----------------------------------------------------------------------------------

  function renderJob() {
    const j = S.job, box = $("#ar-progress");
    if (!j || j.state === "idle") { box.innerHTML = ""; return; }
    if (j.state === "running") {
      const pct = Math.round((100 * (j.stage_index ?? 0)) / (j.stages || 10));
      box.innerHTML = `<div class="bar"><i style="width:${pct}%"></i></div>Building <b>${esc(j.id)}</b>: ${esc(j.stage)}… (this takes a minute or more)`;
    } else if (j.state === "done") {
      const counts = Object.entries(j.counts || {}).map(([k, v]) => `${v} ${k}`).join(", ");
      box.innerHTML = `<div class="bar"><i style="width:100%"></i></div>✔ <b>${esc(j.id)}</b> is ready${counts ? ": " + esc(counts) : ""}.<br><button id="ar-open" class="primary">Open this city</button>`;
    } else {
      box.innerHTML = `<div class="err">✖ ${esc(j.error)}</div>Nothing was created. Check the network and try again.`;
    }
  }

  async function poll() {
    clearTimeout(S.timer);
    S.job = await (await fetch("/api/areas/job")).json();
    renderJob();
    refresh();
    if (S.job.state === "running") S.timer = setTimeout(poll, 1000);
    else if (S.job.state === "done") loadCities();
  }

  async function generate() {
    const { body } = await post("/api/areas/build", { id: $("#ar-id").value, name: $("#ar-name").value.trim(), bbox: S.bbox, blank: $("#ar-blank").checked });
    if (!body.ok) { $("#ar-progress").innerHTML = `<div class="err">${body.errors.map((e) => "✖ " + esc(e)).join("<br>")}</div>`; return; }
    S.job = { state: "running", id: body.id, stage: "starting", stage_index: 0, stages: 10 };
    renderJob();
    refresh();
    S.timer = setTimeout(poll, 600);
  }

  async function openCity(id) {
    const { status } = await post("/api/cities/open", { id });
    if (status !== 200) return;
    sessionStorage.setItem("citygen-module", "map");
    location.reload();
  }

  // --- wiring --------------------------------------------------------------------------------------

  function init() {
    S.map = L.map("ar-map", { zoomSnap: 0.25 });
    L.tileLayer("https://tile.openstreetmap.org/{z}/{x}/{y}.png", { maxZoom: 19, attribution: "© OpenStreetMap contributors" }).addTo(S.map);
    const view = JSON.parse(localStorage.getItem("citygen-areas-view") || "null") || [30, 0, 2];
    S.map.setView([view[0], view[1]], view[2]);
    wireMap();
    S.ready = true;
  }

  $("#ar-search-form").addEventListener("submit", search);
  $("#ar-results").addEventListener("click", (e) => { const b = e.target.closest("button"); if (b) usePlace(S.places[Number(b.dataset.i)]); });
  $("#ar-draw").addEventListener("click", () => setDrawing(!S.drawing));
  $("#ar-view").addEventListener("click", () => {
    const b = S.map.getBounds(), dy = (b.getNorth() - b.getSouth()) * 0.1, dx = (b.getEast() - b.getWest()) * 0.1;  // a margin inside the view
    setBbox([b.getSouth() + dy, b.getWest() + dx, b.getNorth() - dy, b.getEast() - dx]);
  });
  $("#ar-name").addEventListener("input", onName);
  $("#ar-id").addEventListener("input", () => { S.idTouched = true; refresh(); });
  $("#ar-go").addEventListener("click", generate);
  $("#ar-blank").addEventListener("change", () => {
    $("#ar-blank-hint").hidden = !$("#ar-blank").checked;
    $("#ar-go").textContent = $("#ar-blank").checked ? "Create blank city" : "Generate city";
  });
  $("#ar-cities").addEventListener("click", (e) => {
    const b = e.target.closest("button");
    if (!b || b.disabled) return;
    if (b.dataset.act === "open") openCity(b.dataset.id); else if (b.dataset.act === "delete") removeCity(b.dataset.id);
  });
  $("#ar-progress").addEventListener("click", (e) => { if (e.target.id === "ar-open") openCity(S.job.id); });
  document.addEventListener("keydown", (e) => { if (e.key === "Escape" && S.drawing) { setDrawing(false); if (S.start) setBbox(S.prev); S.start = null; } });
  document.addEventListener("module-shown", async (e) => {
    if (e.detail !== "areas") return;
    if (!S.ready) init();
    S.map.invalidateSize();
    await loadCities();
    poll();  // a build may be running (or have finished) since the page was opened
  });
})();
