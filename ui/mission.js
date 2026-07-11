// Discworld Mission Manager — panel UI.
// Receives a full snapshot per push and re-renders. Cooldown rows tick locally
// from ready_at (absolute unix seconds) so Lua needn't post every second.

const activeEl       = document.getElementById("active");
const readyEl        = document.getElementById("ready");
const readySectionEl = document.getElementById("ready-section");
const coolingEl      = document.getElementById("cooling");

let lastSnap = { active: null, ready: [], cooling: [] };

// `active` is a list (one entry per active mission — the game allows one per
// job family, so several can run at once). Absent/null when nothing is active.
// Tolerate the pre-list single-object shape from a stale snapshot.
function activeList(snap) {
  if (Array.isArray(snap.active)) return snap.active;
  if (snap.active && snap.active.label) return [snap.active];
  return [];
}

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
function esc(s) {
  return String(s == null ? "" : s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}
function nowSecs() { return Math.floor(Date.now() / 1000); }

// Seconds an active mission has been running. Prefer the absolute `since`
// timestamp so we can recompute it every second client-side; fall back to the
// snapshot's precomputed elapsed if `since` is absent.
function activeElapsed(active) {
  if (!active) return null;
  if (typeof active.since === "number") return nowSecs() - active.since;
  return active.elapsed;
}

function render(snap) {
  lastSnap = snap || lastSnap;

  // Active band — one row per active mission, longest-running first.
  const actives = activeList(lastSnap);
  activeEl.innerHTML = "";
  activeEl.hidden = actives.length === 0;
  for (const a of actives) {
    const div = document.createElement("div");
    div.className = "active";
    if (typeof a.since === "number") div.dataset.since = a.since;
    div.innerHTML =
      `<span class="label">${esc(a.label)}</span>` +
      `<span class="elapsed">${fmtDuration(activeElapsed(a))}</span>`;
    activeEl.appendChild(div);
  }

  // Ready — the whole section is hidden unless the user opts in (show_ready).
  readySectionEl.hidden = lastSnap.show_ready === false;
  readyEl.innerHTML = "";
  if (!lastSnap.ready || lastSnap.ready.length === 0) {
    readyEl.innerHTML = `<li class="empty">Nothing ready.</li>`;
  } else {
    for (const r of lastSnap.ready) {
      const li = document.createElement("li");
      li.className = "row";
      li.innerHTML =
        `<span class="label">${esc(r.label)}</span>` +
        `<span class="meta"><span class="rate">${fmtThousands(r.rate)}</span> xp/hr</span>`;
      readyEl.appendChild(li);
    }
  }

  // Cooling (rendered once; the ticker updates the countdown spans in place)
  coolingEl.innerHTML = "";
  if (!lastSnap.cooling || lastSnap.cooling.length === 0) {
    coolingEl.innerHTML = `<li class="empty">None on cooldown.</li>`;
  } else {
    for (const c of lastSnap.cooling) {
      const li = document.createElement("li");
      li.className = "row cooling";
      li.dataset.readyAt = c.ready_at;
      li.innerHTML =
        `<span class="label">${esc(c.label)}</span>` +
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
    if (span) span.textContent = rem <= 0 ? "Ready" : fmtClock(rem);
  }
  // Tick each active mission's elapsed counter, too.
  for (const div of activeEl.querySelectorAll(".active")) {
    const since = Number(div.dataset.since);
    if (!Number.isFinite(since)) continue;
    const span = div.querySelector(".elapsed");
    if (span) span.textContent = fmtDuration(t - since);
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
