# Discworld Mission Manager

A [Mallard](https://github.com/wizardquack/mallard) plugin that tracks Discworld's
repeatable jobs and missions — **cooldowns**, **per-mission XP**, and an **XP-per-hour
ranking** so you always know the best thing to do next.

## v1 coverage

| Family | Missions | Cooldown |
|--------|----------|----------|
| AM Job Market (Mr Werks) | 13 employment writs (Thirst Quencher → Expert Street Maintenance Technician) | 1h from completion |
| Dead Letter Office (Frank) | 9 letters DLA–DLI | 1h from completion |
| Sam Slager | sausage delivery (single mission) | 1h from completion |

XP is **observed + seeded**: never-done missions show a seeded estimate; once you
complete a mission the real awarded XP (read from "You have been awarded N experience
points…") is used thereafter.

## Panel

Dock the **Missions** panel (right side by default). It shows the active mission, a
**Ready** list ranked by XP/hour, and an **On cooldown** list with live countdowns.
Click a ready mission to send its `apply for …` / `offer to deliver …` command.
Right-click for "Reset all cooldowns".

## Commands

| Command | Effect |
|---------|--------|
| `/missions` | Summary: counts + top-rate ready missions + active mission |
| `/missions list` | Full ranked table (ready XP/rate, cooldown countdowns) |
| `/missions status` | The active mission and how long it's been running |
| `/missions reset <key>` | Clear one mission's cooldown |
| `/missions reset` | Clear ALL cooldowns (run twice within 10s to confirm) |

## Settings

- **Travel time estimate (s)** — added to each mission's measured time in the rate math (default 120).
- **Desktop notification when ready** — OS notification on expiry (default off; a note always prints).
- **Ready-alert XP/hr floor** — only alert for missions at/above this rate (default 0).
- **Show never-done missions** — list seeded missions you've never completed (default on).

## Known v1 limitations

- Sausages are a single mission; plain/spiced and per-critter splits are deferred.
- A late-delivered difficult letter (no award line) isn't recorded that round.
- If the plugin loads while a mission is already active, that completion may be missed
  (start is latched from your outgoing `apply`/`offer` command).
- No mapper integration — travel time is a flat setting.

## Development

Pure-logic modules (`engine`, `xp`, `cooldowns`, `store`, `format`, `commands`, families)
are unit-tested with the system `lua`:

```sh
for f in tests/*_test.lua; do echo "== $f =="; lua "$f" || exit 1; done
```

### Manual verification (in the running app)

1. Load the plugin against `discworld.starturtle.net`; open the **Missions** panel.
2. Log in a character → panel header shows the name (via `char.info`).
3. Go to the Job Market, `apply for Gofer`, accept the writ → panel shows **Active: Gofer**;
   `/missions status` confirms it.
4. Complete the job → note prints the XP; Gofer moves to **On cooldown** with a ~60:00
   countdown that ticks down each second; `/missions list` shows the countdown.
5. `/missions reset market_gofer` → Gofer returns to **Ready** immediately.
6. Disconnect and reconnect → the remaining cooldown survives (persisted per character).
7. `/missions reset` twice within 10s → all cooldowns clear.
