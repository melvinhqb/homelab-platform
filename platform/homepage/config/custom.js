// Mello touches that the YAML cannot express (see docs/runbooks/homepage.md).
// Reference: https://gethomepage.dev/configs/custom-css-js/
//
// 1. The greeting follows the hour: "Bonjour" by day, "Bonsoir" from 18:00.
// 2. A sentence under it answers "is anything down?", read from the status
//    dots of the tiles: "Tout est réveillé." or "Proxmox dort."
//
// Homepage renders with React, so both are reapplied on a timer: the dots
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
    if (down.length === 1) return ["attention", `${down[0]} dort.`];
    if (down.length > 1) {
      const last = down.pop();
      return ["attention", `${down.join(", ")} et ${last} dorment.`];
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
  }

  tick();
  setInterval(tick, 2000);
})();
