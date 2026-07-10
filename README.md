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

Dock the **Missions** panel (right side by default). It shows the active mission and an
**On cooldown** list with live countdowns. The **Ready** list (missions available now,
ranked by XP/hour) is off by default — turn on *Show ready missions in panel* to enable it;
click a ready mission there to send its `apply for …` / `offer to deliver …` command.
Right-click for "Reset all cooldowns".

## Commands

All commands are also available under the shorter alias `/mm` (e.g. `/mm list`).

| Command | Effect |
|---------|--------|
| `/missions` or `/missions help` | Show command help |
| `/missions list` | Full ranked table of every mission (ready XP/rate + cooldown countdowns). Always shows everything, regardless of the panel display settings. |
| `/missions status` | The active mission and how long it's been running |
| `/missions cancel` | Clear a stuck "active" mission (e.g. after a completion the plugin missed) |
| `/missions reset <key>` | Clear one mission's cooldown (key from the list, e.g. `market_gofer`) |
| `/missions reset` | Clear ALL cooldowns (run twice within 10s to confirm) |

## Job board enrichment

Two listings are enriched in place. On each row the **code** becomes a clickable that
sends the accept command, and a vertically-aligned `(<xp>, <xp/hr>)` annotation is
appended.

**Mr Werks' employment board** — clicking the `BA` code sends `apply for ba`:

```
BA) Advertising Manager                   (24,000 xp, 0 xp/hr)
BB) Gofer                                 (6,400 xp, 0 xp/hr)
```

**Dead Letter Office** (`check pigeonholes`) — clicking the `DLA` code sends
`offer to deliver DLA`:

```
DLA: Close by; smudged address            (12,800 xp, 0 xp/hr)
DLB: Close by; terrible handwriting       (25,600 xp, 0 xp/hr)
```

XP/hour is 0 until you've completed that job at least once (it needs a measured
duration).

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

### Manual verification (in the running app)

1. Load the plugin against `discworld.starturtle.net`; open the **Missions** panel.
2. Log in a character → panel header shows the name (via `char.info`).
3. Go to the Job Market, `apply for Gofer`, accept the writ → panel shows **Active: Gofer**;
   `/missions status` confirms it.
4. Complete the job → note prints the XP; Gofer moves to **On cooldown** with a ~60:00
   countdown that ticks down each second; `/missions list` shows the countdown.
5. `/missions reset market_gofer` → Gofer leaves the cooldown list immediately; it also
   reappears in `/missions list` under Ready.
6. Turn on *Show ready missions in panel* → the panel's **Ready** section appears; turn it
   off → the section disappears.
7. Disconnect and reconnect → the remaining cooldown survives (persisted per character).
8. `/missions reset` twice within 10s → all cooldowns clear.
