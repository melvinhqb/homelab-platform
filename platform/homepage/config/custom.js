// Mello touches that the YAML cannot express (see docs/runbooks/homepage.md).
// Reference: https://gethomepage.dev/configs/custom-css-js/
//
// 1. The greeting follows the hour: "Bonjour" by day, "Bonsoir" from 18:00.
// 2. A status sentence under the date answers "do I have anything to do?",
//    read from the status dots of the tiles (statusStyle: dot).
//
// Homepage renders with React, so both are reapplied on a timer: the dots
// appear as the checks come back and change when a service falls asleep.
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

  // A tile is asleep when one of its dots is red or orange, awake when all
  // its dots are the "ok" colour, and unknown while its checks are pending.
  function readTiles() {
    const tiles = [];
    document.querySelectorAll("li.service").forEach((li) => {
      const dots = li.querySelectorAll(".service-tag .rounded-full");
      if (dots.length === 0) return;
      const classes = Array.from(dots, (d) => d.className);
      let state = "awake";
      if (classes.some((c) => /bg-(rose|orange)-/.test(c))) state = "asleep";
      else if (!classes.every((c) => c.includes("bg-emerald-"))) state = "unknown";
      tiles.push({ name: li.dataset.name, state });
    });
    return tiles;
  }

  function sentence(tiles) {
    const asleep = tiles.filter((t) => t.state === "asleep").map((t) => t.name);
    if (asleep.length === 1) return ["attention", `${asleep[0]} dort.`];
    if (asleep.length > 1) {
      const last = asleep.pop();
      return ["attention", `${asleep.join(", ")} et ${last} dorment.`];
    }
    if (tiles.length === 0 || tiles.some((t) => t.state === "unknown")) {
      return ["waiting", "Je fais le tour des services…"];
    }
    return ["ok", "Tout est réveillé."];
  }

  function status() {
    const anchor = document.querySelector("#information-widgets");
    if (!anchor) return;
    let line = document.getElementById("mello-status");
    if (!line) {
      line = document.createElement("p");
      line.id = "mello-status";
      line.setAttribute("role", "status");
      anchor.appendChild(line);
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
