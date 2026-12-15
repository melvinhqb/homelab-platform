// Mello touches that the YAML cannot express (see docs/runbooks/homepage.md).
// Reference: https://gethomepage.dev/configs/custom-css-js/
//
// 1. The greeting follows the hour: "Bonjour" by day, "Bonsoir" from 18:00.
// 2. A sentence under it answers "is anything down?", read from the status
//    dots of the tiles: "Tout est réveillé." or "Proxmox dort."
// 3. The log out link (bookmark id "logout" in bookmarks.yaml) moves to the
//    top right corner, first in the keyboard order. Without this script it
//    stays in the bookmark list.
// 4. Accessibility fixes Homepage does not ship: pinch zoom allowed again,
//    landmarks for screen readers, a name for the quick launch dialog, and
//    the duplicate icon links of the tiles taken out of the tab order.
//
// Homepage renders with React, so everything is reapplied on a timer: the dots
// appear as the checks come back and change when a service goes down.
(function mello() {
  const NAME = "Melvin";

  function greeting() {
    const span = document.querySelector(".information-widget-greeting span");
    if (!span) return;
    const hour = new Date().getHours();
    const word = hour >= 5 && hour < 18 ? "Bonjour" : "Bonsoir";
    const text = `${word}, ${NAME}.`;
    if (span.textContent !== text) span.textContent = text;
    // The greeting is the title of the page for screen readers.
    if (!span.hasAttribute("role")) {
      span.setAttribute("role", "heading");
      span.setAttribute("aria-level", "1");
    }
  }

  // The bar lives in #inner_wrapper, before the page: it scrolls with the
  // page and comes first when tabbing. React does not manage it.
  function logout() {
    const source = document.querySelector("#logout a[href]");
    const wrapper = document.getElementById("inner_wrapper");
    if (!source || !wrapper) return;
    let bar = document.getElementById("mello-topbar");
    if (!bar) {
      bar = document.createElement("header");
      bar.id = "mello-topbar";
      const link = document.createElement("a");
      link.id = "mello-logout";
      link.innerHTML =
        '<svg aria-hidden="true" viewBox="0 0 24 24" width="16" height="16" fill="none" ' +
        'stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">' +
        '<path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4"/><path d="m16 17 5-5-5-5"/>' +
        '<path d="M21 12H9"/></svg><span></span>';
      bar.appendChild(link);
      wrapper.prepend(bar);
      document.documentElement.classList.add("mello-logout-moved");
    }
    const link = bar.firstChild;
    const name = source.querySelector(".bookmark-name")?.textContent?.trim() || "Log out";
    if (link.getAttribute("href") !== source.href) link.setAttribute("href", source.href);
    if (link.lastChild.textContent !== name) link.lastChild.textContent = name;
  }

  function setAttrs(el, attrs) {
    if (!el) return;
    for (const [k, v] of Object.entries(attrs)) {
      if (el.getAttribute(k) !== v) el.setAttribute(k, v);
    }
  }

  function accessibility() {
    // Homepage sets maximum-scale=1, which blocks pinch zoom (WCAG 1.4.4).
    setAttrs(document.querySelector('meta[name="viewport"]'), {
      content: "width=device-width, initial-scale=1",
    });
    setAttrs(document.getElementById("information-widgets"), { role: "complementary", "aria-label": "Aujourd'hui" });
    setAttrs(document.getElementById("layout-groups"), { role: "main" });
    setAttrs(document.getElementById("bookmarks"), { role: "navigation", "aria-label": "Liens" });
    setAttrs(document.getElementById("footer"), { role: "contentinfo" });
    setAttrs(document.querySelector('#inner_wrapper [role="dialog"]'), { "aria-label": "Recherche rapide" });
    // The icon of a tile links to the same place as its name: one tab stop.
    document.querySelectorAll("a.service-icon").forEach((a) => {
      setAttrs(a, { tabindex: "-1", "aria-hidden": "true" });
    });
  }

  // A tile is down when one of its dots is red or orange, up when all its
  // dots are green, and unknown while its checks are pending.
  function readTiles() {
    const tiles = [];
    document.querySelectorAll("li.service").forEach((li) => {
      const dots = li.querySelectorAll(".service-tag .rounded-full");
      if (dots.length === 0) return;
      const classes = Array.from(dots, (d) => d.className);
      let state = "up";
      if (classes.some((c) => /bg-(rose|orange)-/.test(c))) state = "down";
      else if (!classes.every((c) => c.includes("bg-emerald-"))) state = "unknown";
      tiles.push({ name: li.dataset.name, state });
    });
    return tiles;
  }

  function sentence(tiles) {
    const down = tiles.filter((t) => t.state === "down").map((t) => t.name);
    // At most two names: the red rings on the tiles show the rest.
    if (down.length === 1) return ["attention", `${down[0]} dort.`];
    if (down.length === 2) return ["attention", `${down[0]} et ${down[1]} dorment.`];
    if (down.length === 3) return ["attention", `${down[0]}, ${down[1]} et un autre service dorment.`];
    if (down.length > 3) {
      return ["attention", `${down[0]}, ${down[1]} et ${down.length - 2} autres services dorment.`];
    }
    if (tiles.length === 0 || tiles.some((t) => t.state === "unknown")) {
      return ["waiting", "Je fais le tour des services…"];
    }
    return ["ok", "Tout est réveillé."];
  }

  function status() {
    const wrap = document.getElementById("widgets-wrap");
    if (!wrap) return;
    let line = document.getElementById("mello-status");
    if (!line) {
      line = document.createElement("p");
      line.id = "mello-status";
      line.setAttribute("role", "status");
      wrap.appendChild(line);
    }
    const [state, text] = sentence(readTiles());
    if (line.dataset.state !== state) line.dataset.state = state;
    if (line.textContent !== text) line.textContent = text;
  }

  function tick() {
    greeting();
    status();
    logout();
    accessibility();
  }

  tick();
  setInterval(tick, 2000);
})();
