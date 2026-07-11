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

Dock the **Missions** panel (right side by default). It shows your active missions
(several can run at once — the game allows one active job per family, e.g. a Werks job
alongside a dead letter delivery) and an
**On cooldown** list with live countdowns. The **Ready** list (missions available now,
ranked by XP/hour) is off by default — turn on *Show ready missions in panel* to enable it.
Right-click for "Reset all cooldowns".

## Commands

All commands are also available under the shorter alias `/mm` (e.g. `/mm list`).

| Command | Effect |
|---------|--------|
| `/missions` or `/missions help` | Show command help |
| `/missions list` | Full ranked table of every mission (active runtimes + ready XP/rate + cooldown countdowns). Always shows everything, regardless of the panel display settings. |
| `/missions status` | Your active missions and how long each has been running |
| `/missions cancel [job]` | Clear a stuck "active" mission (e.g. after a completion the plugin missed). With several missions active, name the one to clear — bare `cancel` lists them. |
| `/missions reset <job>` | Clear one mission's cooldown (e.g. `/mm reset gofer`) |

`<job>` is any case-insensitive fragment of the label shown in `/missions list` (or an
exact internal key — the disambiguation output prints those). `/mm cancel lackey`,
`/mm reset dlc`, and `/mm reset far away` all resolve (no quotes needed — the fragment
may contain spaces); an ambiguous fragment lists the candidates instead of guessing.
| `/missions reset` | Clear ALL cooldowns (run twice within 10s to confirm) |

## Settings

- **Travel time estimate (s)** — added to each mission's measured time in the rate math (default 120).
- **Desktop notification when ready** — OS notification on expiry (default off; a note always prints).
- **Ready-alert XP/hr floor** — only alert for missions at/above this rate (default 0).
- **Show ready missions in panel** — show the panel's Ready section at all (default **off**). Does not affect `/missions list`.
- **Show never-done missions in panel** — when the Ready section is shown, also include missions you've never completed, using their seeded XP (default on). Does not affect `/missions list`.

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
