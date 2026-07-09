// Discworld Mission Manager — panel UI.
// Receives a full snapshot per push and re-renders. Cooldown rows tick locally
// from ready_at (absolute unix seconds) so Lua needn't post every second.

const activeEl  = document.getElementById("active");
const readyEl   = document.getElementById("ready");
const coolingEl = document.getElementById("cooling");

let lastSnap = { active: null, ready: [], cooling: [] };

function fmtThousands(n) {
  if (typeof n !== "number") return "—";
  return Math.floor(n).toString().replace(/\B(?=(\d{3})+(?!\d))/g, ",");
}
function fmtClock(secs) {
  if (typeof secs !== "number" || secs < 0) secs = 0;
  secs = Math.floor(secs);
  const h = Math.floor(secs / 3600), m = Math.floor((secs % 3600) / 60), s = secs % 60;
  const pad = (x) => String(x).padStart(2, "0");
  return h > 0 ? `${pad(h)}:${pad(m)}:${pad(s)}` : `${pad(m)}:${pad(s)}`;
}
function fmtDuration(secs) {
  if (typeof secs !== "number" || secs < 0) return "?";
  secs = Math.floor(secs);
  if (secs < 60) return secs + "s";
  const m = Math.floor(secs / 60), rs = secs % 60;
  if (m < 60) return `${m}m ${rs}s`;
  const h = Math.floor(m / 60), rm = m % 60;
  return `${h}h ${rm}m`;
}
function nowSecs() { return Math.floor(Date.now() / 1000); }

function render(snap) {
  lastSnap = snap || lastSnap;

  // Active band
  if (lastSnap.active) {
    activeEl.hidden = false;
    activeEl.innerHTML =
      `<span class="label">${lastSnap.active.label}</span>` +
      `<span class="elapsed">${fmtDuration(lastSnap.active.elapsed)}</span>`;
  } else {
    activeEl.hidden = true;
    activeEl.textContent = "";
  }

  // Ready
  readyEl.innerHTML = "";
  if (!lastSnap.ready || lastSnap.ready.length === 0) {
    readyEl.innerHTML = `<li class="empty">Nothing ready</li>`;
  } else {
    for (const r of lastSnap.ready) {
      const li = document.createElement("li");
      li.className = "row ready";
      li.innerHTML =
        `<span class="label">${r.label}</span>` +
        `<span class="meta"><span class="rate">${fmtThousands(r.rate)}</span> xp/hr</span>`;
      if (r.apply_cmd) {
        li.addEventListener("click", () => panel.post("apply", { cmd: r.apply_cmd }));
      }
      readyEl.appendChild(li);
    }
  }

  // Cooling (rendered once; the ticker updates the countdown spans in place)
  coolingEl.innerHTML = "";
  if (!lastSnap.cooling || lastSnap.cooling.length === 0) {
    coolingEl.innerHTML = `<li class="empty">None on cooldown</li>`;
  } else {
    for (const c of lastSnap.cooling) {
      const li = document.createElement("li");
      li.className = "row cooling";
      li.dataset.readyAt = c.ready_at;
      li.innerHTML =
        `<span class="label">${c.label}</span>` +
        `<span class="meta countdown">${fmtClock(c.remaining)}</span>`;
      coolingEl.appendChild(li);
    }
  }
}

// Local 1s ticker: recompute each cooling row's remaining from ready_at.
setInterval(() => {
  const t = nowSecs();
  for (const li of coolingEl.querySelectorAll(".cooling")) {
    const readyAt = Number(li.dataset.readyAt);
    const rem = readyAt - t;
    const span = li.querySelector(".countdown");
    if (span) span.textContent = rem <= 0 ? "ready" : fmtClock(rem);
  }
  // Also live-tick the active elapsed.
  if (lastSnap.active) {
    const span = activeEl.querySelector(".elapsed");
    // elapsed came as a snapshot; approximate forward motion isn't tracked without
    // a base timestamp, so leave as-is — Lua re-pushes on the next state change.
  }
}, 1000);

panel.on("state", render);
panel.post("ready", {});

// Right-click context menu (feature-detected).
if (panel.menu && typeof panel.menu.show === "function") {
  document.addEventListener("contextmenu", (e) => {
    panel.menu.show(e, [
      { header: true, label: lastSnap.character ? ("Missions: " + lastSnap.character) : "Missions" },
      { label: "Reset all cooldowns", danger: true, onClick: () => panel.post("reset", {}) },
    ]);
  });
}
