// citygen editor, conversations module. The page keeps one conversation object (`conv`, the file's JSON) of one
// pack. Typing edits `conv` in place; adding, removing or renaming things re-draws the form. Rules live on the
// server (conversations.py): Save sends the conversation and shows what it refused.
"use strict";

(() => {
  const $ = (sel) => document.querySelector(sel);
  const ID_RE = /^[a-z0-9_]+$/;

  const S = { data: null, pack: null, conv: null, isNew: false, dirty: false, loaded: false };

  async function api(method, path, body) {
    const res = await fetch(path, { method, headers: { "Content-Type": "application/json" },
                                    body: body === undefined ? undefined : JSON.stringify(body) });
    return { status: res.status, body: await res.json() };
  }

  const pack = () => S.data.packs.find((p) => p.key === S.pack);
  const clone = (x) => JSON.parse(JSON.stringify(x));
  const nodeIds = () => Object.keys(S.conv.nodes);

  async function load() {
    const { body } = await api("GET", "/api/dialogue");
    S.data = body;
    S.loaded = true;
    const before = S.pack;
    if (!S.pack || !pack()) S.pack = S.data.packs[0]?.key ?? null;
    if (before && S.pack !== before) { S.conv = null; S.dirty = false; renderConv(); }  // its pack is gone
    $("#conv-pack").innerHTML = S.data.packs.map((p) => `<option value="${esc(p.key)}">${esc(p.title)} (${esc(p.kind || "pack")})</option>`).join("");
    $("#conv-pack").value = S.pack;
    renderList();
  }

  function renderList() {
    const p = pack();
    if (!p) { $("#conv-list").innerHTML = "<li class='hint'>No packs found.</li>"; return; }
    const ids = Object.keys(p.conversations);
    const missing = p.required.filter((r) => !ids.includes(r));
    $("#conv-list").innerHTML = ids.map((id) =>
      `<li><button data-open="${esc(id)}" class="${!S.isNew && S.conv?.id === id ? "active" : ""}">${esc(id)}</button></li>`).join("")
      + missing.map((id) => `<li><button data-create="${esc(id)}"><span class="need">missing</span> ${esc(id)}</button></li>`).join("");
  }

  function blank(id) {
    const crew = pack().crews.find((c) => `${c.id}_boss` === id);
    const speaker = crew ? { name: crew.boss || crew.name, portrait: crew.portrait || { initials: "??", color: crew.color || "#2b2f3a" } }
                         : { name: "Someone", portrait: { initials: "??", color: "#2b2f3a" } };
    return { id, speaker, nodes: { start: { lines: [{ text: "", mood: "neutral" }], choices: [{ text: "Bye.", do: [{ end: true }] }] } } };
  }

  function open(conv, isNew) {
    S.conv = clone(conv);
    S.isNew = isNew;
    S.dirty = isNew;
    messages([], []);
    renderConv();
  }

  function messages(errors, warnings) {
    $("#conv-msgs").innerHTML = errors.map((e) => `<div class="err">✖ ${esc(e)}</div>`).join("")
      + warnings.map((w) => `<div class="warn">⚠ ${esc(w)}</div>`).join("");
  }

  function markDirty() { S.dirty = true; $("#conv-save").disabled = false; }

  // --- forms ---------------------------------------------------------------------------------------

  const moodSelect = (v) => `<select data-f="mood">${S.data.vocab.moods.map((m) => `<option ${m === (v || "neutral") ? "selected" : ""}>${m}</option>`).join("")}</select>`;

  function valueInput(kind, v) {
    const p = pack();
    if (kind === "flag") return "";
    if (kind === "number") return `<input type="number" data-v value="${esc(v ?? 0)}" style="width:7em">`;
    if (kind === "mission") return `<select data-v>${p.missions.map((m) => `<option ${m === v ? "selected" : ""}>${esc(m)}</option>`).join("")}</select>`;
    if (kind === "ids") return `<input data-v value="${esc((v || []).join(", "))}" placeholder="mission ids, comma separated" list="cv-missions">`;
    if (kind === "crew_numbers") return `<input data-v value="${esc(Object.entries(v || {}).map(([c, n]) => `${c}:${n}`).join(", "))}" placeholder="${esc(p.crews.map((c) => c.id + ":10").join(", ") || "crew:10")}">`;
    return `<input data-v value="${esc(v ?? "")}" placeholder="id">`;
  }

  function readValue(kind, el) {
    if (kind === "flag") return true;
    const v = el.querySelector("[data-v]").value;
    if (kind === "number") return Number(v) || 0;
    if (kind === "ids") return v.split(",").map((s) => s.trim()).filter(Boolean);
    if (kind === "crew_numbers") {
      const out = {};
      for (const part of v.split(",")) {
        const [c, n] = part.split(":").map((s) => s.trim());
        if (c) out[c] = Number(n) || 0;
      }
      return out;
    }
    return v;
  }

  function condRow(name, v) {
    const kinds = S.data.vocab.conditions;
    return `<span class="row" data-cond><select data-k>${Object.keys(kinds).map((k) => `<option ${k === name ? "selected" : ""}>${k}</option>`).join("")}</select>`
      + `${valueInput(kinds[name], v)}<button class="cv-small danger" data-act="del-cond">✕</button></span>`;
  }

  function effRow(name, v) {
    const kinds = S.data.vocab.effects;
    return `<span class="row" data-eff><select data-k>${Object.keys(kinds).map((k) => `<option ${k === name ? "selected" : ""}>${k}</option>`).join("")}</select>`
      + `${valueInput(kinds[name], v)}<button class="cv-small danger" data-act="del-eff">✕</button></span>`;
  }

  function choiceHtml(nid, ci, ch) {
    const conds = Object.entries(ch.if || {}).map(([k, v]) => condRow(k, v)).join("");
    const effs = (ch.do || []).flatMap((e) => Object.entries(e).map(([k, v]) => effRow(k, v))).join("");
    const opts = ["", ...nodeIds()].map((n) => `<option value="${esc(n)}" ${(ch.next ?? "") === n ? "selected" : ""}>${n ? "→ " + esc(n) : "(no next node)"}</option>`).join("");
    return `<div class="cv-choice" data-ci="${ci}">
      <div class="row"><span class="lbl">Say</span><input class="text" data-f="text" value="${esc(ch.text)}">
        <select data-f="next">${opts}</select>${ch.chat ? `<span class="hint" title="Small talk: does not raise the giver's !">chat</span>` : ""}
        <button class="cv-small" data-act="up" title="Move up">↑</button><button class="cv-small danger" data-act="del-choice">✕</button></div>
      <div class="row"><span class="lbl">If</span><span data-conds>${conds}</span><button class="cv-small" data-act="add-cond">+ condition</button></div>
      <div class="row"><span class="lbl">Do</span><span data-effs>${effs}</span><button class="cv-small" data-act="add-eff">+ effect</button></div>
    </div>`;
  }

  function nodeHtml(nid, node) {
    const lines = node.lines.map((l, i) => `<div class="cv-line" data-li="${i}">
      <textarea rows="2" data-f="text">${esc(l.text)}</textarea>${moodSelect(l.mood)}${l.speaker ? `<span class="hint" title="This line has its own speaker">${esc(l.speaker.name)}</span>` : ""}
      <button class="cv-small danger" data-act="del-line">✕</button></div>`).join("");
    const targets = (node.choices || []).filter((c) => c.next).map((c) => `<a data-goto="${esc(c.next)}">→ ${esc(c.next)}</a>`).join("");
    return `<div class="cv-node ${nid === "start" ? "start" : ""}" id="cvn-${esc(nid)}" data-nid="${esc(nid)}">
      <header><span class="nid">${esc(nid)}</span>
        ${nid === "start" ? "<span class='hint'>where it begins</span>" : `<button class="cv-small" data-act="rename">Rename</button><button class="cv-small danger" data-act="del-node">Delete node</button>`}
        <span class="cv-links">${targets}</span></header>
      ${lines}<button class="cv-small" data-act="add-line">+ line</button>
      ${(node.choices || []).map((c, i) => choiceHtml(nid, i, c)).join("")}
      <button class="cv-small" data-act="add-choice">+ choice</button></div>`;
  }

  function renderConv() {
    const c = S.conv;
    $("#conv-save").disabled = !c || !S.dirty;
    $("#conv-delete").hidden = !c || S.isNew;
    $("#conv-play").hidden = !c;
    renderList();
    if (!c) { $("#conv-body").innerHTML = ""; $("#conv-title").textContent = "Pick or create a conversation"; return; }
    $("#conv-title").textContent = `${pack().title} / ${c.id}${S.isNew ? " (new, not saved)" : ""}`;
    const sp = c.speaker, pt = sp.portrait || {};
    $("#conv-body").innerHTML = `<datalist id="cv-missions">${pack().missions.map((m) => `<option value="${esc(m)}">`).join("")}</datalist>
      <div class="cv-speaker"><label>Speaker <input data-sp="name" value="${esc(sp.name)}"></label>
        <label>Initials <input data-sp="initials" size="3" value="${esc(pt.initials)}"></label>
        <label>Colour <input type="color" data-sp="color" value="${esc(pt.color || "#2b2f3a")}"></label></div>
      ${Object.entries(c.nodes).map(([id, n]) => nodeHtml(id, n)).join("")}
      <button id="cv-add-node">+ node</button>`;
  }

  // --- events --------------------------------------------------------------------------------------

  const node = (el) => S.conv.nodes[el.closest("[data-nid]").dataset.nid];
  const choice = (el) => node(el).choices[Number(el.closest("[data-ci]").dataset.ci)];

  function rebuildChoice(el) {  // read the if/do rows of one choice back into the object
    const ch = choice(el), box = el.closest("[data-ci]"), v = S.data.vocab;
    const cond = {};
    for (const r of box.querySelectorAll("[data-cond]")) cond[r.querySelector("[data-k]").value] = readValue(v.conditions[r.querySelector("[data-k]").value], r);
    const eff = [];
    for (const r of box.querySelectorAll("[data-eff]")) { const k = r.querySelector("[data-k]").value; eff.push({ [k]: readValue(v.effects[k], r) }); }
    if (Object.keys(cond).length) ch.if = cond; else delete ch.if;
    if (eff.length) ch.do = eff; else delete ch.do;
  }

  function onInput(e) {
    const t = e.target;
    if (!S.conv) return;
    if (t.dataset.sp) {
      const sp = S.conv.speaker;
      if (t.dataset.sp === "name") sp.name = t.value;
      else { sp.portrait = sp.portrait || {}; sp.portrait[t.dataset.sp] = t.value; }
    } else if (t.closest("[data-li]") && t.dataset.f) {
      node(t).lines[Number(t.closest("[data-li]").dataset.li)][t.dataset.f] = t.value;
    } else if (t.closest("[data-ci]")) {
      if (t.dataset.f === "text") choice(t).text = t.value;
      else if (t.dataset.f === "next") { if (t.value) choice(t).next = t.value; else delete choice(t).next; renderConv(); }
      else if (t.dataset.k !== undefined) {  // kind of a row changed: reset its value input
        const row = t.closest("[data-cond],[data-eff]"), isCond = row.hasAttribute("data-cond");
        const kind = (isCond ? S.data.vocab.conditions : S.data.vocab.effects)[t.value];
        row.querySelector("[data-v]")?.remove();
        t.insertAdjacentHTML("afterend", valueInput(kind, undefined));
        rebuildChoice(t);
      } else rebuildChoice(t);
    } else return;
    markDirty();
  }

  function onClick(e) {
    const t = e.target.closest("button, a");
    if (!t || !S.conv) return;
    if (t.dataset.goto) { document.getElementById(`cvn-${t.dataset.goto}`)?.scrollIntoView({ behavior: "smooth", block: "start" }); return; }
    if (t.id === "cv-add-node") {
      const id = prompt("New node id (lowercase letters, digits, _):", "");
      if (!id) return;
      if (!ID_RE.test(id) || S.conv.nodes[id]) { alert("That id is invalid or already used."); return; }
      S.conv.nodes[id] = { lines: [{ text: "", mood: "neutral" }], choices: [{ text: "Bye.", do: [{ end: true }] }] };
    } else {
      const act = t.dataset.act;
      if (!act) return;
      const n = node(t);
      if (act === "add-line") n.lines.push({ text: "", mood: "neutral" });
      else if (act === "del-line") n.lines.splice(Number(t.closest("[data-li]").dataset.li), 1);
      else if (act === "add-choice") (n.choices = n.choices || []).push({ text: "", do: [{ end: true }] });
      else if (act === "del-choice") n.choices.splice(Number(t.closest("[data-ci]").dataset.ci), 1);
      else if (act === "up") { const i = Number(t.closest("[data-ci]").dataset.ci); if (i > 0) n.choices.splice(i - 1, 0, n.choices.splice(i, 1)[0]); }
      else if (act === "add-cond") { const ch = choice(t); ch.if = ch.if || {}; const free = Object.keys(S.data.vocab.conditions).find((k) => !(k in ch.if)); if (!free) return; ch.if[free] = S.data.vocab.conditions[free] === "number" ? 0 : S.data.vocab.conditions[free] === "ids" ? [] : {}; }
      else if (act === "del-cond") { const box = t.closest("[data-ci]"); t.closest("[data-cond]").remove(); rebuildChoice(box); }
      else if (act === "add-eff") { const ch = choice(t); (ch.do = ch.do || []).push({ end: true }); }
      else if (act === "del-eff") { const box = t.closest("[data-ci]"); t.closest("[data-eff]").remove(); rebuildChoice(box); }
      else if (act === "rename") {
        const from = t.closest("[data-nid]").dataset.nid, to = prompt(`Rename node ${from} to:`, from);
        if (!to || to === from) return;
        if (!ID_RE.test(to) || S.conv.nodes[to]) { alert("That id is invalid or already used."); return; }
        S.conv.nodes = Object.fromEntries(Object.entries(S.conv.nodes).map(([k, v]) => [k === from ? to : k, v]));
        for (const nd of Object.values(S.conv.nodes)) for (const c of nd.choices || []) if (c.next === from) c.next = to;
      } else if (act === "del-node") {
        const id = t.closest("[data-nid]").dataset.nid;
        if (!confirm(`Delete node ${id}? Choices leading to it lose their next node.`)) return;
        delete S.conv.nodes[id];
        for (const nd of Object.values(S.conv.nodes)) for (const c of nd.choices || []) if (c.next === id) delete c.next;
      } else return;
    }
    markDirty();
    if (!["del-cond", "del-eff"].includes(t.dataset.act)) renderConv();
  }

  async function save() {
    const { status, body } = await api("PUT", "/api/dialogue", { pack: S.pack, conversation: S.conv });
    messages(body.errors || [], body.warnings || []);
    if (status !== 200) return;
    S.dirty = false;
    S.isNew = false;
    pack().conversations[S.conv.id] = clone(S.conv);
    $("#conv-save").disabled = true;
    renderList();
    $("#conv-title").textContent = `${pack().title} / ${S.conv.id} (saved)`;
  }

  async function remove() {
    if (!S.conv || S.isNew) return;
    const id = S.conv.id;
    const { body: uses } = await api("POST", "/api/dialogue/uses", { pack: S.pack, id });
    if (uses.blocking?.length) { alert(`${id} cannot be deleted:\n\n- ${uses.blocking.join("\n- ")}`); return; }
    const extra = uses.soft?.length ? `\n\nAlso:\n- ${uses.soft.join("\n- ")}` : "";
    if (!confirm(`Delete conversation ${id}?${extra}\n\nA copy is kept in the pack's .trash folder.`)) return;
    const { status, body } = await api("DELETE", "/api/dialogue", { pack: S.pack, id });
    if (status !== 200) { messages(body.errors || [], []); return; }
    S.conv = null;
    S.dirty = false;
    await load();
    renderConv();
    messages([], []);
    $("#conv-title").textContent = `${id} deleted (a copy is in .trash)`;
  }

  // --- playing (the rules are the server's: conversations.play) --------------------------------------

  const P = { node: "start", state: null };

  function testState() {
    const respect = {};
    for (const part of $("#cp-respect").value.split(",")) { const [c, n] = part.split(":").map((x) => x.trim()); if (c) respect[c] = Number(n) || 0; }
    return { done: $("#cp-done").value.split(",").map((x) => x.trim()).filter(Boolean), respect, money: Number($("#cp-money").value) || 0 };
  }

  async function turn(choice) {
    const { status, body } = await api("POST", "/api/dialogue/play", { conversation: S.conv, state: P.state, node: P.node, choice });
    const log = $("#cp-log");
    if (status !== 200) { log.insertAdjacentHTML("beforeend", `<p class="err">✖ ${esc((body.errors || []).join(" "))}</p>`); return; }
    P.node = body.node;
    P.state = body.state;
    if (body.effects.length) log.insertAdjacentHTML("beforeend", `<p class="cp-effect">${esc(body.effects.join(" · "))}</p>`);
    for (const l of body.lines) {
      log.insertAdjacentHTML("beforeend", `<p><span class="cp-face" style="background:${esc(l.portrait.color || "#2b2f3a")}">${esc(l.portrait.initials || "?")}</span>
        <strong>${esc(l.name)}</strong> <small>${esc(l.mood)}</small><br>${esc(l.text)}</p>`);
    }
    $("#cp-choices").innerHTML = body.end ? `<p class="hint">The conversation ends.</p>` : body.choices.map((c) =>
      `<button data-choice="${c.index}" data-text="${esc(c.text)}" ${c.why.length ? "disabled" : ""}>${esc(c.text)}${c.why.length ? `<small> (hidden: ${esc(c.why.join(", "))})</small>` : ""}</button>`).join("");
    log.scrollTop = log.scrollHeight;
  }

  function restart() {
    P.node = "start";
    P.state = testState();
    $("#cp-log").innerHTML = "";
    turn(null);
  }

  $("#conv-play").addEventListener("click", () => { $("#cv-player").showModal(); restart(); });
  $("#cp-restart").addEventListener("click", restart);
  $("#cp-close").addEventListener("click", () => $("#cv-player").close());
  $("#cp-choices").addEventListener("click", (e) => {
    const b = e.target.closest("button[data-choice]");
    if (!b) return;
    $("#cp-log").insertAdjacentHTML("beforeend", `<p class="cp-you">▶ ${esc(b.dataset.text)}</p>`);
    turn(Number(b.dataset.choice));
  });

  function guard() { return !S.dirty || confirm("Discard the unsaved changes to this conversation?"); }

  $("#conv-pack").addEventListener("change", (e) => { if (!guard()) { e.target.value = S.pack; return; } S.pack = e.target.value; S.conv = null; S.dirty = false; renderConv(); });
  $("#conv-list").addEventListener("click", (e) => {
    const b = e.target.closest("button");
    if (!b || !guard()) return;
    if (b.dataset.open) open(pack().conversations[b.dataset.open], false);
    else if (b.dataset.create) open(blank(b.dataset.create), true);
  });
  $("#conv-new").addEventListener("click", () => {
    if (!guard()) return;
    const id = prompt("Conversation id (lowercase letters, digits, _), e.g. velvet_boss:", "");
    if (!id) return;
    if (!ID_RE.test(id) || pack().conversations[id]) { alert("That id is invalid or already used."); return; }
    open(blank(id), true);
  });
  $("#conv-save").addEventListener("click", save);
  $("#conv-delete").addEventListener("click", remove);
  $("#conv-body").addEventListener("input", onInput);
  $("#conv-body").addEventListener("change", onInput);
  $("#conv-body").addEventListener("click", onClick);
  document.addEventListener("keydown", (e) => {
    if ((e.ctrlKey || e.metaKey) && e.key === "s" && !$("#conv").hidden) { e.preventDefault(); if (S.conv && S.dirty) save(); }
  });
  let loading = null;
  const ensureLoaded = () => (S.loaded ? Promise.resolve() : (loading ||= load()));
  document.addEventListener("module-shown", (e) => {  // missions and packs change in other tabs: read them again
    if (e.detail !== "conversations") return;
    if (!S.loaded) ensureLoaded(); else if (!S.dirty) load();
  });
  document.addEventListener("module-open", async (e) => {  // from the story tab: open this conversation
    if (e.detail.module !== "conversations") return;
    await ensureLoaded();
    if (!guard()) return;
    S.pack = e.detail.pack;
    $("#conv-pack").value = S.pack;
    S.dirty = false;
    const found = pack()?.conversations[e.detail.id];
    if (found) open(found, false); else { S.conv = null; renderConv(); }
  });
})();
