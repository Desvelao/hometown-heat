// citygen editor, story module (read-only). The server (story.py) works out the graph: nodes with a lane (crew),
// a layer (the longest chain of requirements before it) and a slot, plus edges and issues. This page only draws it
// as SVG: columns are layers, rows are crew lanes. Selecting a mission lights up what it needs (orange, upstream)
// and what it unlocks (green, downstream); the side panel links to the Missions and Conversations tabs.
"use strict";

(() => {
  const $ = (sel) => document.querySelector(sel);
  const W = 176, H = 50, GX = 60, GY = 14, LABEL = 120, PAD = 16, TOP = 8;
  const S = { data: null, pack: null, sel: null, zoom: 1 };

  const pack = () => S.data?.packs.find((p) => p.key === S.pack);
  const short = (t, n) => (t.length > n ? t.slice(0, n - 1) + "…" : t);

  async function load() {
    const res = await fetch("/api/story");
    S.data = await res.json();
    if (!pack()) S.pack = S.data.packs[0]?.key ?? null;
    if (!pack()?.nodes.some((n) => n.id === S.sel)) S.sel = null;
    $("#story-pack").innerHTML = S.data.packs.map((p) => `<option value="${esc(p.key)}">${esc(p.title)} (${esc(p.kind)})</option>`).join("");
    if (S.pack) $("#story-pack").value = S.pack;
    render();
  }

  function reach(edges, from, dir) {  // every node upstream (dir "up") or downstream ("down") of `from`
    const seen = new Set(), todo = [from];
    while (todo.length) {
      const n = todo.pop();
      for (const e of edges) {
        const [a, b] = dir === "up" ? [e.to, e.from] : [e.from, e.to];
        if (a === n && !seen.has(b)) { seen.add(b); todo.push(b); }
      }
    }
    return seen;
  }

  function layout(p) {
    const laneY = {};
    let y = TOP;
    for (const l of p.lanes) { laneY[l.id] = y; y += l.rows * (H + GY) + PAD; }
    const pos = {};
    for (const n of p.nodes) pos[n.id] = { x: LABEL + n.layer * (W + GX), y: laneY[n.lane] + PAD / 2 + n.slot * (H + GY) };
    return { laneY, pos, width: LABEL + Math.max(1, p.layers) * (W + GX), height: y + TOP };
  }

  function render() {
    const p = pack();
    if (!p) { $("#story-graph").innerHTML = "<p class='hint' style='padding:12px'>No packs found.</p>"; $("#story-issues").innerHTML = ""; return; }
    $("#story-issues").innerHTML = p.issues.map((i) => `<div class="${i.level === "error" ? "err" : "warn"}" ${i.node ? `data-node="${esc(i.node)}"` : ""}>${i.level === "error" ? "✖" : "⚠"} ${esc(i.text)}</div>`).join("");
    const { laneY, pos, width, height } = layout(p);
    const up = S.sel ? reach(p.edges, S.sel, "up") : new Set(), down = S.sel ? reach(p.edges, S.sel, "down") : new Set();
    const lit = (id) => !S.sel || id === S.sel || up.has(id) || down.has(id);
    const lanes = p.lanes.map((l) => `<g class="lane"><rect x="0" y="${laneY[l.id]}" width="${width}" height="${l.rows * (H + GY) + PAD}" fill="${esc(l.color)}" opacity=".07"/>
      <rect x="0" y="${laneY[l.id]}" width="6" height="${l.rows * (H + GY) + PAD}" fill="${esc(l.color)}"/>
      <text x="14" y="${laneY[l.id] + 22}">${esc(short(l.name, 14))}</text></g>`).join("");
    const edges = p.edges.map((e) => {
      const a = pos[e.from], b = pos[e.to];
      if (!a || !b) return "";
      const x1 = a.x + W, y1 = a.y + H / 2, x2 = b.x, y2 = b.y + H / 2, c = Math.max(GX * 0.6, Math.abs(x2 - x1) / 2);
      const cls = !S.sel ? "" : (e.to === S.sel || up.has(e.to)) && (e.from === S.sel || up.has(e.from)) ? "up"
        : (e.from === S.sel || down.has(e.from)) && (e.to === S.sel || down.has(e.to)) ? "down" : "dim";
      return `<path class="edge ${e.kind === "conversation" ? "conv" : ""} ${cls}" d="M${x1},${y1} C${x1 + c},${y1} ${x2 - c},${y2} ${x2},${y2}"><title>${esc(e.from)} → ${esc(e.to)}${e.label ? " (offered by " + esc(e.label) + ")" : ""}</title></path>`;
    }).join("");
    const colorOf = Object.fromEntries(p.lanes.map((l) => [l.id, l.color]));
    const bad = new Set(p.issues.filter((i) => i.node).map((i) => i.node));
    const nodes = p.nodes.map((n) => {
      const { x, y } = pos[n.id];
      const badges = [n.side ? "side job" : "", n.repeat ? "↻" : "", n.money ? "$" + n.money : "", ...n.gates].filter(Boolean).join(" · ");
      return `<g class="node ${n.id === S.sel ? "sel" : ""} ${lit(n.id) ? "" : "dim"}" data-id="${esc(n.id)}" transform="translate(${x},${y})">
        <title>${esc(n.title)} (${esc(n.id)})</title>
        <rect class="box" width="${W}" height="${H}" rx="${n.kind === "event" ? H / 2 : 8}" stroke="${esc(colorOf[n.lane] || "#6b6f78")}" ${n.kind === "event" ? 'stroke-dasharray="5 3"' : ""}/>
        <text x="${W / 2}" y="20" text-anchor="middle" font-weight="700">${esc(short(n.title, 24))}</text>
        <text x="${W / 2}" y="38" text-anchor="middle" fill="#6b6f78" font-size="11">${esc(short(badges || n.id, 30))}</text>
        ${bad.has(n.id) ? '<circle cx="' + (W - 4) + '" cy="4" r="6" fill="#b4423a"/>' : ""}</g>`;
    }).join("");
    $("#story-graph").innerHTML = `<svg width="${width * S.zoom}" height="${height * S.zoom}" viewBox="0 0 ${width} ${height}">${lanes}${edges}${nodes}</svg>`;
    renderSide(p);
  }

  function renderSide(p) {
    const n = p.nodes.find((x) => x.id === S.sel);
    if (!n) { $("#story-side").innerHTML = `<p class="hint">Click a mission to see what it needs and what it unlocks. ${p.nodes.length} nodes, ${p.edges.length} links.</p>`; return; }
    const title = (id) => p.nodes.find((x) => x.id === id)?.title || id;
    const link = (id) => `<a data-sel="${esc(id)}">${esc(title(id))}</a>`;
    const needs = p.edges.filter((e) => e.to === n.id), unlocks = p.edges.filter((e) => e.from === n.id);
    const mine = p.issues.filter((i) => i.node === n.id);
    $("#story-side").innerHTML = `<h3>${esc(n.title)}</h3><span class="hint">${esc(n.id)} · ${n.kind === "event" ? "event, marked by a conversation" : esc(n.giver) + (n.side ? " (side job)" : "")}${n.crew ? " · " + esc(n.crew) : ""}</span>
      <dl>${needs.length ? `<dt>Needs done first</dt><dd>${needs.map((e) => link(e.from) + (e.kind === "conversation" ? ` <span class="hint">(${esc(e.label)})</span>` : "")).join("<br>")}</dd>` : ""}
      ${n.gates.length ? `<dt>Needs respect</dt><dd>${n.gates.map(esc).join(", ")}</dd>` : ""}
      ${unlocks.length ? `<dt>Unlocks</dt><dd>${unlocks.map((e) => link(e.to)).join("<br>")}</dd>` : ""}
      <dt>Offered by</dt><dd>${n.offered_by.length ? n.offered_by.map((c) => `<a data-conv="${esc(c)}">${esc(c)}</a>`).join("") : n.kind === "event" ? "—" : "<b>nothing</b>"}</dd>
      ${n.kind === "mission" ? `<dt>Reward</dt><dd>$${n.money}${Object.entries(n.respect).map(([c, v]) => `, ${esc(c)} ${v > 0 ? "+" : ""}${v}`).join("")}</dd>` : ""}
      ${mine.length ? `<dt>Problems</dt><dd>${mine.map((i) => esc(i.text)).join("<br>")}</dd>` : ""}</dl>
      ${n.kind === "mission" ? `<button data-edit="${esc(n.id)}">Edit mission</button>` : ""}`;
  }

  function select(id) { S.sel = S.sel === id ? null : id; render(); }

  $("#story-graph").addEventListener("click", (e) => {
    const g = e.target.closest(".node");
    if (g) select(g.dataset.id); else if (S.sel) { S.sel = null; render(); }
  });
  $("#story-issues").addEventListener("click", (e) => { const el = e.target.closest("[data-node]"); if (el) { S.sel = el.dataset.node; render(); } });
  $("#story-side").addEventListener("click", (e) => {
    const t = e.target.closest("a, button");
    if (!t) return;
    if (t.dataset.sel) { S.sel = t.dataset.sel; render(); }
    else if (t.dataset.conv) window.citygenGo("conversations", { pack: S.pack, id: t.dataset.conv });
    else if (t.dataset.edit) window.citygenGo("missions", { pack: S.pack, id: t.dataset.edit });
  });
  $("#story-pack").addEventListener("change", (e) => { S.pack = e.target.value; S.sel = null; render(); });
  $("#story-refresh").addEventListener("click", load);
  $("#story-zoom-in").addEventListener("click", () => { S.zoom = Math.min(1.6, S.zoom + 0.15); render(); });
  $("#story-zoom-out").addEventListener("click", () => { S.zoom = Math.max(0.4, S.zoom - 0.15); render(); });
  document.addEventListener("module-shown", (e) => { if (e.detail === "story") load(); });  // always fresh: the files change in other tabs
})();
