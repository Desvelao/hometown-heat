// citygen editor shell: one tab per module the server runs, and the menu of cities. A module's page parts carry
// data-module="<name>"; the shell only shows the active module's parts and fires "module-shown" (detail: name) so a
// module can redraw (a Leaflet map needs invalidateSize() after it was hidden). Modules do not call each other.
// Opening another city reloads the page: every tab then reads the new city from scratch.
"use strict";

// Text from OpenStreetMap, packs or the user goes through this before it is put in HTML (every script uses it).
const esc = (s) => String(s ?? "").replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));

(async () => {
  const nav = document.querySelector("#modules");
  const menu = document.querySelector("#city-select");
  const { modules, city, cities } = await (await fetch("/api/modules")).json();
  // a module whose panel the page does not have yet gets no tab; with no city open only the modules that do not
  // need one (New area) are usable
  const known = modules.filter((m) => document.querySelector(`[data-module="${m.name}"]`) && (city || !m.needs_city));

  function show(name) {
    for (const el of document.querySelectorAll("[data-module]")) el.hidden = el.dataset.module !== name;
    for (const b of nav.querySelectorAll("button")) b.classList.toggle("active", b.dataset.name === name);
    sessionStorage.setItem("citygen-module", name);
    document.dispatchEvent(new CustomEvent("module-shown", { detail: name }));
  }

  // modules never call each other: one opens an item of another by asking the shell, which shows that module
  // and then fires "module-open" (detail: {module, pack, id}) for it to pick up
  window.citygenGo = (module, item) => {
    show(module);
    document.dispatchEvent(new CustomEvent("module-open", { detail: { module, ...item } }));
  };

  for (const m of known) {
    const b = document.createElement("button");
    b.dataset.name = m.name;
    b.textContent = m.title;
    b.addEventListener("click", () => show(m.name));
    nav.append(b);
  }
  nav.hidden = known.length < 2;

  menu.innerHTML = (city ? "" : "<option value=''>(no city open)</option>")
    + cities.map((c) => `<option value="${esc(c.id)}">${esc(c.name)} (${esc(c.id)})</option>`).join("") + "<option value='__new'>＋ New area…</option>";
  menu.value = city ?? "";
  menu.addEventListener("change", async () => {
    if (menu.value === "__new") { menu.value = city ?? ""; show("areas"); return; }
    if (!menu.value || menu.value === city) return;
    const res = await fetch("/api/cities/open", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ id: menu.value }) });
    if (res.ok) location.reload(); else menu.value = city ?? "";
  });

  const saved = sessionStorage.getItem("citygen-module");
  show(known.some((m) => m.name === saved) ? saved : (city ? "map" : "areas"));
})();
