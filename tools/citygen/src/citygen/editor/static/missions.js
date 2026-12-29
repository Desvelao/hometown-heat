// citygen editor, missions module. One mission object (`m`, the file's JSON) of one pack is edited in place;
// typing changes `m`, structural changes (objectives, place mode...) redraw the form. The server owns the rules
// (missions.py): every change is sent to /api/missions/check (debounced), which answers with errors, warnings and
// what each place can resolve to in this city; the map highlights those anchors for the objective in focus.
"use strict";

(() => {
  const $ = (sel) => document.querySelector(sel);
  const clone = (x) => JSON.parse(JSON.stringify(x));
  const ID_RE = /^[a-z0-9_]+$/;
  const TYPE_COLORS = { police: "#1d4fd6", hospital: "#d6332b", fuel: "#e08a12", shop: "#8f4bd6", market: "#b0527a", harbour: "#127a99",
                        garage: "#555", respray: "#2f8f4e", payphone: "#c9a400", safehouse: "#e0453a", dealer: "#1e90ff" };

  const S = { data: null, pack: null, view: "mission", m: null, isNew: false, dirty: false, focus: 0, picking: null,
              places: [], manifest: null, loaded: false, timer: null };
  let map = null, markers = {}, osm = null;

  async function api(method, path, body) {
    const res = await fetch(path, { method, headers: { "Content-Type": "application/json" }, body: body === undefined ? undefined : JSON.stringify(body) });
    return { status: res.status, body: await res.json() };
  }

  const pack = () => S.data.packs.find((p) => p.key === S.pack);
  const crews = () => pack().manifest.crews || [];
  const isCityPack = () => pack().kind.startsWith("city:");
  const V = () => S.data.vocab;

  // --- loading and lists ---------------------------------------------------------------------------

  async function load(keepPack) {
    const { body } = await api("GET", "/api/missions");
    S.data = body;
    S.loaded = true;
    if (!keepPack || !pack()) S.pack = S.data.packs[0]?.key ?? null;
    $("#mis-pack").innerHTML = S.data.packs.map((p) => `<option value="${esc(p.key)}">${esc(p.title)} (${esc(p.kind)})</option>`).join("");
    if (S.pack) $("#mis-pack").value = S.pack;
    drawAnchors();
    renderSide();
  }

  function renderSide() {
    const p = pack();
    if (!p) { $("#mis-list").innerHTML = "<li class='hint'>No packs found.</li>"; $("#mis-compat").textContent = ""; return; }
    $("#mis-compat").innerHTML = p.compatible.length
      ? `<span class="no">✖ does not fit ${esc(S.data.city.id)}:</span><br>${p.compatible.map(esc).join("<br>")}`
      : `<span class="ok">✔ plays on ${esc(S.data.city.id)}</span>`;
    const sorted = [...p.missions].sort((a, b) => (a.crew || "").localeCompare(b.crew || "") || a.id.localeCompare(b.id));
    $("#mis-list").innerHTML = sorted.map((m) => {
      const bad = (p.problems[m.id] || []).length;
      return `<li><button data-open="${esc(m.id)}" class="${S.view === "mission" && !S.isNew && S.m?.id === m.id ? "active" : ""}">`
        + `${bad ? "<span class='bad'>✖</span> " : ""}${esc(m.id)}<span class="tag">${esc(m.giver === "phone" ? "side job" : m.crew || m.giver)}</span></button></li>`;
    }).join("");
  }

  const guard = () => !S.dirty || confirm("Discard the unsaved changes?");

  function setDirty(v) { S.dirty = v; $("#mis-save").disabled = !v; }

  function messages(errors, warnings) {
    $("#mis-msgs").innerHTML = errors.map((e) => `<div class="err">✖ ${esc(e)}</div>`).join("") + warnings.map((w) => `<div class="warn">⚠ ${esc(w)}</div>`).join("");
  }

  // --- the mission form ----------------------------------------------------------------------------

  const list = (v) => (v || []).join(", ");
  const parseList = (s) => s.split(",").map((x) => x.trim()).filter(Boolean);
  const crewNumbers = (o) => Object.entries(o || {}).map(([c, n]) => `${c}:${n}`).join(", ");
  function parseCrewNumbers(s) {
    const out = {};
    for (const part of s.split(",")) { const [c, n] = part.split(":").map((x) => x.trim()); if (c) out[c] = Number(n) || 0; }
    return out;
  }
  const options = (items, cur, blank) => (blank !== undefined ? `<option value="">${esc(blank)}</option>` : "")
    + items.map((i) => `<option ${i === cur ? "selected" : ""}>${esc(i)}</option>`).join("");

  function placeHtml(oi, spec, key) {
    const picking = `${oi}:${key}`;
    const mode = !spec ? (S.m.objectives[oi].type === "talk" ? "call" : "type") : "anchor" in spec ? "anchor" : "crew_home" in spec ? "crew_home" : "road" in spec ? "road" : "type";
    const modes = ["type", "crew_home", "road", "anchor"];
    const names = { type: "kind of place", crew_home: "crew home", road: "road point", anchor: "a point of interest" };
    if (S.m.objectives[oi].type === "talk") { modes.unshift("call"); names.call = "phone call (no place)"; }
    let inner = "";
    if (mode === "call") {
      inner = "";
    } else if (mode === "type") {
      inner = `<input data-pf="type" size="18" list="ms-types" value="${esc(list(spec?.type))}" placeholder="harbour, market"> or <input data-pf="fallback" size="14" list="ms-types" value="${esc(list(spec?.fallback))}" placeholder="fallback: shop, road">
        <select data-pf="pick">${options(V().picks, spec?.pick || "nearest")}</select>`;
    } else if (mode === "crew_home") {
      inner = `<select data-pf="crew_home">${options(crews().map((c) => c.id), spec.crew_home)}</select>`;
    } else if (mode === "road") {
      inner = `<input type="number" data-pf="min" style="width:6em" value="${esc(spec.road?.min ?? 100)}"> to <input type="number" data-pf="max" style="width:6em" value="${esc(spec.road?.max ?? 300)}"> m from the player`;
    } else {
      inner = `<input data-pf="anchor" list="ms-anchors" value="${esc(spec.anchor)}" placeholder="anchor id"><button class="cv-small" data-act="pick">${S.picking === picking ? "Click an anchor on the map…" : "Pick on map"}</button>
        ${spec.road ? `else a road point ${esc(spec.road.min ?? 100)} to ${esc(spec.road.max ?? 300)} m away` : `else <input data-pf="type" size="12" list="ms-types" value="${esc(list(spec.type))}" placeholder="bar"> or <input data-pf="fallback" size="12" list="ms-types" value="${esc(list(spec.fallback))}" placeholder="shop, road">`}`;
    }
    return `<div class="ms-row ms-place" data-key="${key}"><span class="lbl">${key === "to" ? "To" : "Place"}</span><select data-pmode>${modes.map((k) => `<option value="${k}" ${k === mode ? "selected" : ""}>${names[k]}</option>`).join("")}</select>${inner}</div>
      ${key === "place" ? `<div class="ms-note" data-note="${oi}"></div>` : ""}`;
  }

  function objectiveHtml(oi, o) {
    const fields = V().objectives[o.type] || {};
    const parts = Object.entries(fields).map(([k, kind]) => {
      if (kind === "place") return placeHtml(oi, o[k], k);
      if (kind === "objectives") return `<label>objectives (JSON list)<br><textarea data-f="${k}" rows="8" cols="90">${esc(JSON.stringify(o[k] ?? [], null, 2))}</textarea></label>`;
      if (kind === "choice") return `<label>${k} <select data-f="${k}">${options(V().choices[k], o[k], "(default)")}</select></label>`;
      if (kind === "text") return `<label>${k} <input data-f="${k}" size="20" value="${esc(o[k] ?? "")}"></label>`;
      if (kind === "bool") return `<label><input type="checkbox" data-f="${k}" ${o[k] ? "checked" : ""}> ${k.replace("_", " ")}</label>`;
      if (kind === "dialogue") return `<label>conversation <select data-f="${k}">${options(pack().conversations, o[k], "(pick one)")}</select></label>`;
      if (kind === "vehicle") return `<label>${k} <select data-f="${k}">${options(V().vehicles, o[k], "(default)")}</select></label>`;
      return `<label>${k.replace("_", " ")} <input type="number" step="any" data-f="${k}" style="width:6em" value="${esc(o[k] ?? "")}"></label>`;
    });
    const place = parts.filter((p) => p.startsWith('<div class="ms-row ms-place"'));
    const rest = parts.filter((p) => !place.includes(p));
    const extras = Object.entries(V().options).map(([k, kind]) => (kind === "bool"
      ? `<label><input type="checkbox" data-f="${k}" ${o[k] ? "checked" : ""}> ${k.replace("_", " ")}</label>`
      : `<label>${k.replace("_", " ")} <input type="number" step="any" data-f="${k}" style="width:5em" value="${esc(o[k] ?? "")}"></label>`));
    return `<div class="ms-obj ${S.focus === oi ? "focus" : ""}" data-oi="${oi}">
      <div class="ms-row"><strong>${oi + 1}.</strong><select data-f="type">${options(Object.keys(V().objectives), o.type)}</select>
        <input data-f="text" size="44" value="${esc(o.text)}" placeholder="what the player reads">
        <label>time <input data-f="time" size="6" value="${esc(o.time ?? "")}" placeholder="auto / s"></label>
        <button class="cv-small" data-act="up">↑</button><button class="cv-small" data-act="down">↓</button><button class="cv-small danger" data-act="del-obj">✕</button></div>
      ${rest.length ? `<div class="ms-row"><span class="lbl"></span>${rest.join(" ")}</div>` : ""}${place.join("")}
      <div class="ms-row"><span class="lbl"></span>${extras.join(" ")}</div></div>`;
  }

  function renderMission() {
    S.view = "mission";
    const m = S.m;
    renderSide();
    setDirty(S.dirty);
    $("#mis-delete").hidden = !m || S.isNew;
    $("#mis-route").hidden = !m || S.isNew;
    if (!m) { $("#mis-body").innerHTML = ""; $("#mis-title").textContent = "Pick or create a mission"; return; }
    const p = pack();
    $("#mis-title").textContent = `${p.title} / ${m.id}${S.isNew ? " (new, not saved)" : ""}`;
    const types = [...new Set([...V().anchor_types, ...S.data.city.anchors.map((a) => a.type)])].sort();
    $("#mis-body").innerHTML = `
      <datalist id="ms-types">${types.map((t) => `<option value="${t}">`).join("")}<option value="road"></datalist>
      <datalist id="ms-anchors">${S.data.city.anchors.map((a) => `<option value="${esc(a.id)}">${esc(a.name || a.type)}</option>`).join("")}</datalist>
      <datalist id="ms-missions">${p.missions.filter((x) => x.id !== m.id).map((x) => `<option value="${esc(x.id)}">`).join("")}</datalist>
      <div class="ms-row"><span class="lbl">Id</span><input data-m="id" value="${esc(m.id)}" ${S.isNew ? "" : "readonly"}>
        <span class="lbl">Title</span><input data-m="title" size="30" value="${esc(m.title)}"></div>
      <div class="ms-row"><span class="lbl">Given by</span><select data-m="giver">${options(V().givers, m.giver)}</select>
        <span class="lbl">Crew</span><select data-m="crew">${options(crews().map((c) => c.id), m.crew || "", "(none)")}</select>
        <label><input type="checkbox" data-m="repeat" ${m.repeat ? "checked" : ""}> repeatable</label></div>
      <h3>Unlocked when</h3>
      <div class="ms-row"><span class="lbl">Done</span><input data-r="done" size="40" list="ms-missions" value="${esc(list(m.requires?.done))}" placeholder="mission ids, comma separated"></div>
      <div class="ms-row"><span class="lbl">Respect</span><input data-r="respect" size="40" value="${esc(crewNumbers(m.requires?.respect))}" placeholder="${esc(crews().map((c) => c.id + ":10").join(", ") || "crew:10")}"></div>
      <h3>Objectives, in order</h3>
      ${(m.objectives || []).map((o, i) => objectiveHtml(i, o)).join("")}
      <div class="ms-row"><select id="ms-newobj">${options(Object.keys(V().objectives))}</select><button data-act="add-obj">+ objective</button></div>
      <h3>Fails when</h3>
      <div class="ms-row">${V().fail_if.map((f) => `<label><input type="checkbox" data-fail="${f}" ${(m.fail_if || []).includes(f) ? "checked" : ""}> ${f.replace("_", " ")}</label>`).join(" ")}</div>
      <div class="ms-row"><label>whole mission time limit (s) <input type="number" data-top="time_limit" style="width:6em" value="${esc(m.time_limit ?? "")}"></label></div>
      <h3>Bonus, on top of the reward</h3>
      <div class="ms-row"><span class="lbl">Money</span><input type="number" data-b="money" style="width:6em" value="${esc(m.bonus?.money ?? "")}">
        <label>if done within (s) <input type="number" data-b="time" style="width:6em" value="${esc(m.bonus?.time ?? "")}"></label>
        <label>car condition at least <input type="number" step="0.05" data-b="min_condition" style="width:5em" value="${esc(m.bonus?.min_condition ?? "")}"></label>
        <label><input type="checkbox" data-b="no_wanted" ${m.bonus?.no_wanted ? "checked" : ""}> no new stars</label></div>
      <div class="ms-row"><span class="lbl">Respect</span><input data-b="respect" size="30" value="${esc(crewNumbers(m.bonus?.respect))}"></div>
      <h3>Reward</h3>
      <div class="ms-row"><span class="lbl">Money</span><input type="number" data-w="money" style="width:7em" value="${esc(m.reward?.money ?? 0)}">
        <span class="lbl">Respect</span><input data-w="respect" size="30" value="${esc(crewNumbers(m.reward?.respect))}" placeholder="velvet:10, neon:-5"></div>
      <div class="ms-row"><span class="lbl">Weapon</span><select data-w="weapon">${options(V().weapons, m.reward?.weapon, "(none)")}</select>
        <label>rounds <input type="number" data-w="ammo" style="width:5em" value="${esc(m.reward?.ammo ?? "")}"></label>
        <span class="lbl">Car (to the garage)</span><select data-w="vehicle">${options(V().vehicles, m.reward?.vehicle, "(none)")}</select></div>`;
    applyPlaces();
  }

  // --- editing -------------------------------------------------------------------------------------

  function newObjective(type) {
    const o = { type, text: "" };
    for (const [k, kind] of Object.entries(V().objectives[type])) {
      if (kind === "place" && type !== "talk") o[k] = defaultPlace("road");
      if (kind === "objectives") o[k] = [{ type: "goto", place: defaultPlace("road") }];
    }
    return o;
  }

  function defaultPlace(mode) {
    return { type: { type: ["shop"], fallback: ["road"] }, crew_home: { crew_home: crews()[0]?.id ?? "" },
             road: { road: { min: 100, max: 300 } }, anchor: { anchor: "" } }[mode];
  }

  function readPlace(oi, box, key) {
    const old = S.m.objectives[oi][key];
    const get = (k) => box.querySelector(`[data-pf="${k}"]`)?.value;
    const mode = box.querySelector("[data-pmode]").value;
    if (mode === "type") {
      const spec = { type: parseList(get("type") ?? "") };
      const fb = parseList(get("fallback") ?? "");
      if (fb.length) spec.fallback = fb;
      if (get("pick") && get("pick") !== "nearest") spec.pick = get("pick");
      return spec;
    }
    if (mode === "crew_home") return { crew_home: get("crew_home") };
    if (mode === "road") return { road: { min: Number(get("min")) || 0, max: Number(get("max")) || 0 } };
    const out = { anchor: get("anchor") ?? "" };
    if (old?.road) return { ...out, road: old.road };
    for (const k of ["type", "fallback"]) { const v = parseList(get(k) ?? ""); if (v.length) out[k] = v; }
    return out;
  }

  function onInput(e) {
    const t = e.target;
    if (!S.m) return;
    const obj = t.closest("[data-oi]");
    if (obj) {
      const oi = Number(obj.dataset.oi), o = S.m.objectives[oi];
      focusObjective(oi, false);
      const box = t.closest(".ms-place");
      if (t.dataset.pmode !== undefined) { if (t.value === "call") delete o[box.dataset.key]; else o[box.dataset.key] = defaultPlace(t.value); markChanged(true); return; }
      if (t.dataset.pf !== undefined) o[box.dataset.key] = readPlace(oi, box, box.dataset.key);
      else if (t.dataset.f === "type") {
        o.type = t.value;
        const keep = new Set(["type", "text", "time", ...Object.keys(V().options), ...Object.keys(V().objectives[o.type])]);
        for (const k of Object.keys(o)) if (!keep.has(k)) delete o[k];
        for (const [k, v] of Object.entries(newObjective(o.type))) if (!(k in o)) o[k] = v;
        markChanged(true); return;
      }
      else if (t.dataset.f === "objectives") { try { o.objectives = JSON.parse(t.value); } catch { messages(["objectives: not valid JSON yet"], []); return; } }
      else if (t.dataset.f === "text") o.text = t.value;
      else if (t.dataset.f === "time") { const v = t.value.trim(); if (!v) delete o.time; else o.time = v === "auto" ? "auto" : Number(v) || v; }
      else if (t.type === "checkbox") { if (t.checked) o[t.dataset.f] = true; else delete o[t.dataset.f]; }
      else if (t.type === "number") { if (t.value === "") delete o[t.dataset.f]; else o[t.dataset.f] = Number(t.value); }
      else if (t.dataset.f) { if (t.value) o[t.dataset.f] = t.value; else delete o[t.dataset.f]; }  // vehicle class
    } else if (t.dataset.m) {
      const k = t.dataset.m;
      if (t.type === "checkbox") { if (t.checked) S.m[k] = true; else delete S.m[k]; }
      else S.m[k] = t.value;
      if (k === "crew" && !t.value) delete S.m.crew;
    } else if (t.dataset.r) {
      const req = S.m.requires = S.m.requires || {};
      const v = t.dataset.r === "done" ? parseList(t.value) : parseCrewNumbers(t.value);
      if (t.dataset.r === "done" ? v.length : Object.keys(v).length) req[t.dataset.r] = v; else delete req[t.dataset.r];
    } else if (t.dataset.fail) {
      const set = new Set(S.m.fail_if || []);
      if (t.checked) set.add(t.dataset.fail); else set.delete(t.dataset.fail);
      S.m.fail_if = V().fail_if.filter((f) => set.has(f));
    } else if (t.dataset.top) {
      if (t.value === "") delete S.m[t.dataset.top]; else S.m[t.dataset.top] = Number(t.value);
    } else if (t.dataset.b) {
      const b = S.m.bonus = S.m.bonus || {}, k = t.dataset.b;
      const v = k === "no_wanted" ? t.checked : k === "respect" ? parseCrewNumbers(t.value) : t.value === "" ? null : Number(t.value);
      if (v === null || v === false || (k === "respect" && !Object.keys(v).length)) delete b[k]; else b[k] = v;
      if (!Object.keys(b).length) delete S.m.bonus;
    } else if (t.dataset.w) {
      const r = S.m.reward = S.m.reward || {};
      if (t.dataset.w === "money") r.money = Number(t.value) || 0;
      else if (t.dataset.w === "weapon" || t.dataset.w === "vehicle") { if (t.value) r[t.dataset.w] = t.value; else delete r[t.dataset.w]; }
      else if (t.dataset.w === "ammo") { if (t.value === "") delete r.ammo; else r.ammo = Number(t.value); }
      else { const v = parseCrewNumbers(t.value); if (Object.keys(v).length) r.respect = v; else delete r.respect; }
    } else return;
    markChanged(false);
  }

  function markChanged(redraw) {
    setDirty(true);
    if (redraw) renderMission();
    scheduleCheck();
  }

  function focusObjective(oi, redraw) {
    if (S.focus === oi) return;
    S.focus = oi;
    for (const el of document.querySelectorAll(".ms-obj")) el.classList.toggle("focus", Number(el.dataset.oi) === oi);
    highlight();
  }

  function onClick(e) {
    const t = e.target.closest("button");
    const obj = e.target.closest("[data-oi]");
    if (obj) focusObjective(Number(obj.dataset.oi), false);
    if (!t || !S.m) return;
    const act = t.dataset.act, oi = obj ? Number(obj.dataset.oi) : -1, objs = S.m.objectives;
    if (act === "add-obj") {
      objs.push(newObjective($("#ms-newobj").value));
      S.focus = objs.length - 1;
    } else if (act === "del-obj") { objs.splice(oi, 1); S.focus = 0; }
    else if (act === "up" && oi > 0) { objs.splice(oi - 1, 0, objs.splice(oi, 1)[0]); S.focus = oi - 1; }
    else if (act === "down" && oi < objs.length - 1) { objs.splice(oi + 1, 0, objs.splice(oi, 1)[0]); S.focus = oi + 1; }
    else if (act === "pick") { const at = `${oi}:${t.closest(".ms-place").dataset.key}`; S.picking = S.picking === at ? null : at; renderMission(); return; }
    else return;
    markChanged(true);
  }

  // --- check, save ---------------------------------------------------------------------------------

  function scheduleCheck() {
    clearTimeout(S.timer);
    S.timer = setTimeout(async () => {
      if (!S.m) return;
      const { body } = await api("POST", "/api/missions/check", { pack: S.pack, mission: S.m });
      messages(body.errors || [], body.warnings || []);
      S.places = body.places || [];
      applyPlaces();
    }, 250);
  }

  function applyPlaces() {
    for (const el of document.querySelectorAll("[data-note]")) {
      const info = S.places[Number(el.dataset.note)];
      el.textContent = !info ? "" : info.anchors.length ? `${info.anchors.length} here: ${info.anchors.slice(0, 4).map((id) => S.data.city.anchors.find((a) => a.id === id)?.name || id).join(", ")}${info.anchors.length > 4 ? "…" : ""}${info.note ? " · " + info.note : ""}` : info.note;
      el.classList.toggle("no", !!info && !info.ok);
    }
    highlight();
  }

  async function save() {
    const { status, body } = await api("PUT", "/api/missions", { pack: S.pack, mission: S.m });
    messages(body.errors || [], body.warnings || []);
    if (status !== 200) return;
    await load(true);
    S.isNew = false;
    setDirty(false);
    renderMission();
    messages([], body.warnings || []);
    $("#mis-title").textContent = `${pack().title} / ${S.m.id} (saved)`;
  }

  async function remove() {
    if (!S.m || S.isNew) return;
    const id = S.m.id;
    const { body: uses } = await api("POST", "/api/missions/uses", { pack: S.pack, id });
    if (uses.blocking?.length) { alert(`${id} cannot be deleted yet:\n\n- ${uses.blocking.join("\n- ")}\n\nChange those first.`); return; }
    const extra = uses.soft?.length ? `\n\nAlso:\n- ${uses.soft.join("\n- ")}` : "";
    if (!confirm(`Delete mission ${id}?${extra}\n\nA copy is kept in the pack's .trash folder.`)) return;
    const { status, body } = await api("DELETE", "/api/missions", { pack: S.pack, id });
    if (status !== 200) { messages(body.errors || [], []); return; }
    S.m = null;
    S.dirty = false;
    await load(true);
    renderMission();
    messages([], []);
    $("#mis-title").textContent = `${id} deleted (a copy is in .trash)`;
  }

  // --- pack settings and crews ---------------------------------------------------------------------

  function renderPack() {
    S.view = "pack";
    renderSide();
    const mf = S.manifest, p = pack();
    $("#mis-delete").hidden = true;
    $("#mis-route").hidden = true;
    $("#mis-title").textContent = `${p.title}: pack settings`;
    setDirty(S.dirty);
    $("#mis-body").innerHTML = `<datalist id="ms-convs">${p.conversations.map((c) => `<option value="${esc(c)}">`).join("")}</datalist>
      <div class="ms-row"><span class="lbl">Title</span><input data-k="title" size="30" value="${esc(mf.title)}">
        ${isCityPack() ? `<label><input type="checkbox" data-k="primary" ${mf.primary ? "checked" : ""}> this map's default story</label>` : ""}</div>
      <div class="ms-row"><span class="lbl">About</span><input data-k="description" size="70" value="${esc(mf.description || "")}"></div>
      <div class="ms-row"><span class="lbl">Payphone</span><input data-k="payphone_dialogue" list="ms-convs" size="20" value="${esc(mf.payphone_dialogue || "")}" placeholder="conversation id"></div>
      <h3>Crews</h3>
      <div class="ms-crew"><b>id</b><b>name</b><b>boss</b><b>initials</b><b>colour</b><b>home place types</b><b>home point id</b><span></span></div>
      ${(mf.crews || []).map((c, i) => `<div class="ms-crew" data-ci="${i}"><input data-c="id" value="${esc(c.id)}" ${c._saved ? "readonly" : ""}>
        <input data-c="name" value="${esc(c.name)}"><input data-c="boss" value="${esc(c.boss)}">
        <input data-c="initials" maxlength="3" value="${esc(c.portrait?.initials || "")}"><input type="color" data-c="color" value="${esc(c.color || "#ff2d55")}">
        <input data-c="home" list="ms-types" value="${esc(list(c.home))}" placeholder="garage, respray"><input data-c="anchor" list="ms-crew-anchors" value="${esc(c.anchor || "")}" placeholder="optional"><button class="cv-small danger" data-act="del-crew">✕</button></div>`).join("")}
      <datalist id="ms-types">${[...new Set([...V().anchor_types, ...S.data.city.anchors.map((a) => a.type)])].sort().map((t) => `<option value="${esc(t)}">`).join("")}</datalist>
      <datalist id="ms-crew-anchors">${S.data.city.anchors.map((a) => `<option value="${esc(a.id)}">${esc(a.name || a.type)}</option>`).join("")}</datalist>
      <button data-act="add-crew">+ crew</button>
      <p class="hint">Each crew needs a <code>&lt;id&gt;_boss</code> conversation (Conversations tab). Its home is the first of its place types this city has.</p>
      <h3>Danger zone</h3>
      <button class="danger" data-act="del-pack">Delete this whole pack…</button>
      <span class="hint">Every mission, conversation and translation in it. A zip copy is kept in the <code>.trash</code> folder next to the packs.</span>`;
  }

  function onPackInput(e) {
    const t = e.target, mf = S.manifest;
    if (t.dataset.k) { mf[t.dataset.k] = t.type === "checkbox" ? t.checked : t.value; }
    else if (t.dataset.c) {
      const c = mf.crews[Number(t.closest("[data-ci]").dataset.ci)], k = t.dataset.c;
      if (k === "home") c.home = parseList(t.value);
      else if (k === "initials") (c.portrait = c.portrait || {}).initials = t.value.toUpperCase();
      else if (k === "color") { c.color = t.value; (c.portrait = c.portrait || {}).color = t.value; }
      else if (k === "anchor" && !t.value) delete c.anchor;
      else c[k] = t.value;
    } else return;
    setDirty(true);
  }

  async function removePack() {
    const key = S.pack, p = pack();
    const { body: info } = await api("POST", "/api/pack/uses", { pack: key });
    if (!info.ok) { messages(info.errors || [], []); return; }
    const s = info.summary;
    const lines = [`Delete the pack "${p.title}" (folder ${s.folder})?`, "",
      `${s.missions} mission${s.missions === 1 ? "" : "s"}, ${s.conversations} conversation${s.conversations === 1 ? "" : "s"}` + (s.languages.length ? `, translations: ${s.languages.join(", ")}` : "") + " go with it.",
      ...info.soft.map((x) => `• ${x}`), "", "A zip copy is kept in the .trash folder next to the packs."];
    if (!confirm(lines.join("\n"))) return;
    const typed = prompt(`To delete the whole pack, type its folder name (${s.folder}):`, "");
    if (typed === null) return;
    const { status, body } = await api("DELETE", "/api/pack", { pack: key, confirm: typed.trim() });
    if (status !== 200) { messages(body.errors || [], []); return; }
    S.m = null;
    S.dirty = false;
    S.view = "mission";
    await load();
    renderMission();
    messages([], []);
    $("#mis-title").textContent = `Pack ${s.folder} deleted (zip in ${body.backup})`;
    packsChanged();
  }

  const packsChanged = () => document.dispatchEvent(new CustomEvent("packs-changed"));

  function onPackClick(e) {
    const t = e.target.closest("button");
    if (!t) return;
    if (t.dataset.act === "del-pack") { removePack(); return; }
    if (t.dataset.act === "add-crew") (S.manifest.crews = S.manifest.crews || []).push({ id: "", name: "", boss: "", color: "#ff2d55", portrait: { initials: "", color: "#ff2d55" }, home: [] });
    else if (t.dataset.act === "del-crew") {
      const i = Number(t.closest("[data-ci]").dataset.ci), c = S.manifest.crews[i];
      if (c.id && pack().missions.some((m) => m.crew === c.id) && !confirm(`Missions still use crew ${c.id}. Remove it anyway?`)) return;
      S.manifest.crews.splice(i, 1);
    } else return;
    setDirty(true);
    renderPack();
  }

  async function savePack() {
    const crewsOut = S.manifest.crews.map((c) => { const { _saved, ...rest } = c; return rest; });
    const { status, body } = await api("PUT", "/api/pack", { pack: S.pack, manifest: { ...S.manifest, crews: crewsOut } });
    messages(body.errors || [], []);
    if (status !== 200) return;
    await load(true);
    setDirty(false);
    openPack();
    packsChanged();
  }

  function openPack() {
    S.manifest = clone(pack().manifest);
    for (const c of S.manifest.crews || []) c._saved = true;
    S.m = null;
    messages([], []);
    renderPack();
  }

  // --- the map -------------------------------------------------------------------------------------

  function drawAnchors() {
    const anchors = S.data.city.anchors.filter((a) => a.position);
    $("#mis-mapcol").hidden = !S.data.city.bbox;
    if (!S.data.city.bbox) return;
    if (!map) {
      map = L.map("mis-map", { preferCanvas: false, zoomSnap: 0.25 });
      osm = L.tileLayer("https://tile.openstreetmap.org/{z}/{x}/{y}.png", { maxZoom: 19, opacity: 0.55, attribution: "© OpenStreetMap contributors" });
      map.fitBounds(S.data.city.bbox);
    }
    for (const mk of Object.values(markers)) mk.remove();
    markers = {};
    for (const a of anchors) {
      const mk = L.circleMarker(a.position, { radius: 6, weight: 2, color: "#fff", fillColor: TYPE_COLORS[a.type] || "#6b6f78", fillOpacity: 0.9 }).addTo(map);
      mk.bindTooltip(esc(`${a.name || a.type} (${a.id})`));
      mk.on("click", () => anchorClicked(a));
      markers[a.id] = mk;
    }
    $("#mis-maphint").textContent = `${anchors.length} anchors. Ringed: where the selected objective's place can resolve.`;
  }

  function anchorClicked(a) {
    if (S.picking === null || !S.m) return;
    const [oi, key] = S.picking.split(":");
    const old = S.m.objectives[oi][key] || {};
    S.m.objectives[oi][key] = "anchor" in old ? { ...old, anchor: a.id } : { anchor: a.id };
    S.picking = null;
    markChanged(true);
  }

  function highlight() {
    const hit = new Set(S.places[S.focus]?.anchors || []);
    for (const [id, mk] of Object.entries(markers)) {
      const on = hit.has(id);
      mk.setStyle({ radius: on ? 10 : 5, weight: on ? 4 : 1, color: on ? "#f2b134" : "#fff", fillOpacity: !hit.size || on ? 0.95 : 0.35 });
      if (on) mk.bringToFront();
    }
  }

  // --- wiring --------------------------------------------------------------------------------------

  function blank(id) {
    const crew = crews()[0];
    return { id, crew: crew?.id ?? "", title: "", giver: crew ? "boss" : "payphone", requires: {},
             objectives: [{ type: "goto", place: defaultPlace("road"), radius: 8, text: "" }], fail_if: ["busted", "wasted"], reward: { money: 500 } };
  }

  function openMission(m, isNew) {
    S.m = clone(m); S.isNew = isNew; S.focus = 0; S.picking = null; S.places = [];
    S.dirty = isNew;
    messages([], []);
    renderMission();
    scheduleCheck();
  }

  $("#mis-pack").addEventListener("change", (e) => { if (!guard()) { e.target.value = S.pack; return; } S.pack = e.target.value; S.m = null; setDirty(false); S.view = "mission"; messages([], []); renderMission(); });
  $("#mis-list").addEventListener("click", (e) => {
    const b = e.target.closest("button");
    if (!b || !guard()) return;
    openMission(pack().missions.find((m) => m.id === b.dataset.open), false);
  });
  $("#mis-new").addEventListener("click", () => {
    if (!guard()) return;
    const id = prompt("Mission id (lowercase letters, digits, _), e.g. velvet_5:", "");
    if (!id) return;
    if (!ID_RE.test(id) || pack().missions.some((m) => m.id === id)) { alert("That id is invalid or already used."); return; }
    openMission(blank(id), true);
  });
  $("#mis-packsettings").addEventListener("click", () => { if (guard()) { setDirty(false); openPack(); } });
  $("#mis-newpack").addEventListener("click", async () => {
    if (!guard()) return;
    const id = prompt("New pack id (lowercase letters, digits, _):", "");
    if (!id) return;
    const city = confirm(`Make it specific to ${S.data.city.id}? OK = this map only (can use its anchors), Cancel = generic (any map).`);
    const { status, body } = await api("POST", "/api/pack/new", { kind: city ? "city" : "generic", id, title: id });
    if (status !== 200) { messages(body.errors || [], []); return; }
    S.pack = body.key;
    await load(true);
    setDirty(false);
    openPack();
    packsChanged();
  });
  $("#mis-delete").addEventListener("click", remove);
  $("#mis-route").addEventListener("click", () => window.citygenGo("map", { pack: S.pack, id: S.m.id }));
  $("#mis-save").addEventListener("click", () => (S.view === "pack" ? savePack() : save()));
  $("#mis-body").addEventListener("input", (e) => (S.view === "pack" ? onPackInput(e) : onInput(e)));
  $("#mis-body").addEventListener("change", (e) => (S.view === "pack" ? onPackInput(e) : onInput(e)));
  $("#mis-body").addEventListener("click", (e) => (S.view === "pack" ? onPackClick(e) : onClick(e)));
  $("#mis-osm").addEventListener("change", (e) => { if (map) (e.target.checked ? osm.addTo(map) : osm.remove()); });
  document.addEventListener("keydown", (e) => {
    if ((e.ctrlKey || e.metaKey) && e.key === "s" && !$("#mis").hidden) { e.preventDefault(); if (S.dirty) $("#mis-save").click(); }
  });
  let loading = null;
  const ensureLoaded = () => (S.loaded ? Promise.resolve() : (loading ||= load()));
  document.addEventListener("module-shown", (e) => {
    if (e.detail !== "missions") return;
    if (!S.loaded) ensureLoaded().then(() => map && map.invalidateSize());
    else { if (!S.dirty) load(true); if (map) map.invalidateSize(); }  // conversations and packs change in other tabs
  });
  document.addEventListener("module-open", async (e) => {  // from the story tab: open this mission
    if (e.detail.module !== "missions") return;
    await ensureLoaded();
    if (!guard()) return;
    S.pack = e.detail.pack;
    $("#mis-pack").value = S.pack;
    setDirty(false);
    const found = pack()?.missions.find((x) => x.id === e.detail.id);
    if (found) openMission(found, false); else { S.m = null; renderMission(); }
  });
})();
