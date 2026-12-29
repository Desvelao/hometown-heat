// citygen editor, translations module. The server lists a pack's strings in reading order (translations.py) and
// each language's table (lang/<lang>.json: English text -> translation). This page edits one table in place and
// sends it whole; the server refuses mismatched %s / {action} markers and drops empty translations.
"use strict";

(() => {
  const $ = (sel) => document.querySelector(sel);
  const S = { data: null, pack: null, lang: null, table: {}, dirty: false, filter: "all", query: "", loaded: false };

  async function api(method, path, body) {
    const res = await fetch(path, { method, headers: { "Content-Type": "application/json" }, body: body === undefined ? undefined : JSON.stringify(body) });
    return { status: res.status, body: await res.json() };
  }
  const pack = () => S.data?.packs.find((p) => p.key === S.pack);
  const langName = (code) => { try { return `${new Intl.DisplayNames(["en"], { type: "language" }).of(code)} (${code})`; } catch { return code; } };
  const guard = () => !S.dirty || confirm("Discard the unsaved changes to this table?");
  const setDirty = (v) => { S.dirty = v; $("#tr-save").disabled = !v || !S.lang; };

  async function load(keepSelection) {
    const { body } = await api("GET", "/api/lang");
    S.data = body;
    S.loaded = true;
    if (!keepSelection || !pack()) S.pack = body.packs[0]?.key ?? null;
    $("#tr-pack").innerHTML = body.packs.map((p) => `<option value="${esc(p.key)}">${esc(p.title)} (${esc(p.kind)})</option>`).join("");
    if (S.pack) $("#tr-pack").value = S.pack;
    pickLanguage(keepSelection ? S.lang : null);
  }

  function pickLanguage(want) {
    const langs = Object.keys(pack()?.tables ?? {});
    S.lang = langs.includes(want) ? want : langs[0] ?? null;
    $("#tr-lang").innerHTML = langs.map((l) => `<option value="${l}">${esc(langName(l))}</option>`).join("") || "<option value=''>(no language yet)</option>";
    if (S.lang) $("#tr-lang").value = S.lang;
    S.table = S.lang ? { ...pack().tables[S.lang] } : {};
    setDirty(false);
    $("#tr-msgs").innerHTML = "";
    render();
  }

  const required = (s) => !s.optional;
  const isDone = (s) => !!(S.table[s.text] || "").trim();

  function stats() {
    const p = pack();
    if (!p || !S.lang) { $("#tr-stats").innerHTML = ""; return; }
    const need = p.strings.filter(required), done = need.filter(isDone).length;
    const names = p.strings.filter((s) => s.optional), namesDone = names.filter(isDone).length;
    const stale = Object.keys(S.table).filter((k) => !p.strings.some((s) => s.text === k)).length;
    $("#tr-stats").innerHTML = `<div class="bar"><i style="width:${need.length ? (100 * done) / need.length : 100}%"></i></div>
      <b>${done} / ${need.length}</b> translated${done < need.length ? `, <b>${need.length - done}</b> to do` : " ✔"}<br>
      ${names.length ? `${namesDone} / ${names.length} names (optional)<br>` : ""}${stale ? `<span style="color:#8a6a00">${stale} no longer in the pack</span>` : ""}`;
  }

  function render() {
    const p = pack();
    stats();
    $("#tr-title").textContent = p ? `${p.title}${S.lang ? " → " + langName(S.lang) : ""}` : "Pick a pack and a language";
    if (!p) { $("#tr-body").innerHTML = ""; return; }
    if (!S.lang) { $("#tr-body").innerHTML = "<p class='hint'>This pack has no translation yet. Use <b>New language</b>.</p>"; return; }
    const q = S.query.toLowerCase();
    const rows = p.strings.filter((s) => (S.filter === "all" || (S.filter === "todo" ? required(s) && !isDone(s) : isDone(s)))
      && (!q || s.text.toLowerCase().includes(q) || (S.table[s.text] || "").toLowerCase().includes(q)));
    const stale = Object.keys(S.table).filter((k) => !p.strings.some((s) => s.text === k) && (!q || k.toLowerCase().includes(q)));
    $("#tr-body").innerHTML = rows.map((s) => {
      const idx = p.strings.indexOf(s), v = S.table[s.text] || "";
      return `<div class="tr-row ${required(s) && !v.trim() ? "todo" : ""} ${s.optional ? "opt" : ""}" data-i="${idx}">
        <div><div class="en">${esc(s.text)}</div><div class="meta">${s.kinds.map((k) => `<b>${esc(k)}</b>`).join(" ")} ${esc(s.where.join(", "))}${s.more ? ` +${s.more}` : ""}${s.optional ? " · a name: may stay" : ""}</div></div>
        <textarea rows="${Math.max(1, Math.ceil(Math.max(s.text.length, v.length) / 48))}" ${s.optional ? 'placeholder="(unchanged)"' : ""}>${esc(v)}</textarea></div>`;
    }).join("") || "<p class='hint'>Nothing to show.</p>";
    if (stale.length) {
      $("#tr-body").insertAdjacentHTML("beforeend", `<div class="tr-stale"><h3>No longer in the pack (the English text changed or was removed)</h3>${stale.map((k) => `<div class="tr-row" data-stale="${esc(k)}">
        <div class="en">${esc(k)}</div><div><textarea rows="2" readonly>${esc(S.table[k])}</textarea><button class="cv-small danger">Delete</button></div></div>`).join("")}</div>`);
    }
  }

  async function save() {
    const { status, body } = await api("PUT", "/api/lang", { pack: S.pack, lang: S.lang, table: S.table });
    $("#tr-msgs").innerHTML = (body.errors || []).map((e) => `<div class="err">✖ ${esc(e)}</div>`).join("");
    if (status !== 200) return;
    await load(true);
    $("#tr-title").textContent += ` (saved, ${body.saved} texts)`;
  }

  $("#tr-body").addEventListener("input", (e) => {
    const row = e.target.closest("[data-i]");
    if (!row || e.target.tagName !== "TEXTAREA") return;
    const s = pack().strings[Number(row.dataset.i)], v = e.target.value;
    if (v.trim()) S.table[s.text] = v; else delete S.table[s.text];
    row.classList.toggle("todo", required(s) && !v.trim());
    setDirty(true);
    stats();
  });
  $("#tr-body").addEventListener("click", (e) => {
    const row = e.target.closest("[data-stale]");
    if (!row || e.target.tagName !== "BUTTON") return;
    delete S.table[row.dataset.stale];
    setDirty(true);
    render();
  });
  $("#tr-pack").addEventListener("change", (e) => { if (!guard()) { e.target.value = S.pack; return; } S.pack = e.target.value; pickLanguage(null); });
  $("#tr-lang").addEventListener("change", (e) => { if (!guard()) { e.target.value = S.lang; return; } pickLanguage(e.target.value); });
  $("#tr-newlang").addEventListener("click", async () => {
    if (!S.pack || !guard()) return;
    const code = (prompt("Language code (two letters, e.g. ca, fr, de):", "") || "").trim().toLowerCase();
    if (!code) return;
    const { status, body } = await api("POST", "/api/lang/new", { pack: S.pack, lang: code });
    if (status !== 200) { $("#tr-msgs").innerHTML = (body.errors || []).map((x) => `<div class="err">✖ ${esc(x)}</div>`).join(""); return; }
    S.lang = code;
    await load(true);
  });
  for (const r of document.querySelectorAll("input[name=tr-filter]")) r.addEventListener("change", (e) => { S.filter = e.target.value; render(); });
  $("#tr-search").addEventListener("input", (e) => { S.query = e.target.value; render(); });
  $("#tr-save").addEventListener("click", save);
  document.addEventListener("keydown", (e) => {
    if ((e.ctrlKey || e.metaKey) && e.key === "s" && !$("#tr").hidden) { e.preventDefault(); if (S.dirty && S.lang) save(); }
  });
  // missions and conversations change in other tabs: read the strings again when coming back, unless there is work here
  document.addEventListener("module-shown", (e) => { if (e.detail === "translations" && !S.dirty) load(S.loaded); });
})();
