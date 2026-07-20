# NIGHT SHIFT [HORROR]

A Roblox survival horror game: you are the night-shift technician crew of the **HELIOS-7** research facility, working system tasks through 5 escalating nights while the **SENTINEL** — a rogue security machine that **only moves when unobserved** — hunts you through the dark. First person is forced, the halls are pitch black, and your flashlight, stamina, and nerve are all limited.

**The whole facility is built by code** — rooms, holo task terminals, hiding pods, patrol waypoints, lighting, the SENTINEL rig, even the players' tech suits. Sync the scripts and press Play; there is nothing to build by hand.

## Core loop

1. Round starts → the crew spawns in the atrium checkpoint (PREP)
2. Night begins → 2 + night random task terminals light up red across the facility (TASKS)
3. Each terminal is a **calibration sequence**: 3–5 server-timed skill checks — a needle sweeps the gauge and you lock it inside the zone. **Miss one and the terminal faults**: a klaxon blares, you lose a locked stage, and the SENTINEL surges toward the alarm.
4. The SENTINEL patrols. **It freezes while any player looks at it. It moves when nobody does.** It kills the lights around itself, and completing a task makes noise it comes to investigate.
5. Finish every task → **the power dies** → sprint back to the exit elevator in emergency-red darkness (ESCAPE)
6. Each night: more tasks, a faster SENTINEL, faster sweeps and thinner lock zones, more blackouts
7. Death → jumpscare → respawn (if everyone is down at once, the night restarts)
8. Beat Night 5 → survive screen → **the doors don't open: OVERTIME** — endless nights 6, 7, 8... until the facility claims everyone, then a new shift starts
9. Your best night, escapes, and tasks persist between sessions (leaderstats + the **LONGEST SHIFTS** board in the lobby)

## Controls

| Input | Action |
|---|---|
| WASD | Move |
| **Shift** (hold) / RUN button | Sprint (drains the stamina bar) |
| **F** / LIGHT button | Flashlight (battery drains on, recharges off) |
| **E** | Start terminal calibrations, enter/exit maintenance pods |
| **E** / Click / Tap | Lock the needle during a skill check |

## The chase math (why running feels fair)

| Who | Speed |
|---|---|
| Player walking | 16 |
| **SENTINEL (night 1 → 5)** | **19 → 23** (+1 during the escape, capped at 23.5) |
| Player sprinting | 24 (+50%) |

The SENTINEL is always faster than a walking player and always slower than a sprinting one — but a full stamina bar only lasts ~5 seconds, regens ~7, and hitting zero winds you until it recovers to 25. Sprint too early and it runs you down; that's the game.

Hiding in a maintenance pod removes you from its targeting — and the pods are hollow with a vent slit, so in first person you genuinely watch it glide past. It won't let you climb in if it's within 9 studs, though. It already saw you.

## Reading the SENTINEL

The machine broadcasts its state through its visor, chest core, and glow — learn the colors and you know how much trouble you're in:

| Color | State |
|---|---|
| Cyan | Patrolling its loop. Stay off its route. |
| Amber | Investigating a noise — a finished task, or a fault klaxon (it surges faster to those). |
| Violet | **Searching.** It lost you and it is prowling where you were. Breaking line of sight is not safety. |
| **Red** | **HUNTING you. Sprint or hide.** |
| White | Frozen — someone's eyes are on it. It moves the moment they blink. |

The red beacon on its antenna blinks on a slow pulse — often the first thing you spot across a dark room. It also **kills the ceiling lights around itself**: when the room dies around you, it's already there. The moment it locks onto you, your suit HUD takes a TARGET LOCK hit — a red sting and a deep machine tone — and at close range the HUD blinks out in static dropouts.

## The crew

Every player spawns in the HELIOS-7 night-shift suit (applied server-side, so it's what teammates see): faceless helmet, glowing visor strip, chest lamp, back-mounted power cell. Each crew member gets a stable personal accent color — visor, lamp, and holographic name tag all match, so you can tell who's who across a dark hall. Name tags are occluded by walls (no wallhacks) and hidden from their owner.

## Repository layout

```
default.project.json                      Rojo project (Remotes folder, forced first person, Future lighting)
docs/BuildGuide.md                        Full design, map legend, monetization & launch guide
src/
  ServerScriptService/
    MapBuilder.server.lua                 Builds the ENTIRE HELIOS-7 facility + SENTINEL rig in code
    GameManager.server.lua                Night/phase state machine (PREP/TASKS/ESCAPE/FAILED/WON + Overtime)
    EntityAI.server.lua                   Freeze-when-seen hunter; drives the SENTINEL's state colors
    PlayerSuit.server.lua                 Night-shift tech suits + accent colors + holo name tags
    SprintService.server.lua              Server-authoritative sprint + stamina
    FlashlightServer.server.lua           Replicates your beam to other players
    TaskStation.server.lua                Skill-check calibration sequences, server-timed (tag: TaskStation)
    HidingSpot.server.lua                 Enter/exit maintenance pods (tag: HidingSpot)
    NightEvents.server.lua                Random blackouts + the escape-phase power cut
    LightFlicker.server.lua               Flickering lights (tag: FlickerLight)
    StatsService.server.lua               Persistent stats (Best Night/Escapes/Tasks) + lobby leaderboard
    Monetization.server.lua               Revive pass, 2x battery pass, Skip Night product (ids off by default)
  StarterPlayerScripts/
    Sprint.client.lua                     Shift/mobile sprint intent
    Flashlight.client.lua                 First-person beam with sway + battery
    HUD.client.lua                        Banner, objective, stamina/battery bars, win/fail screens
    SkillCheck.client.lua                 Calibration needle/zone UI (input + rendering only)
    EntitySense.client.lua                Proximity heartbeat vignette, hunt tint, static dropouts, TARGET LOCK sting
    Jumpscare.client.lua                  Asset-free SENTINEL visor jumpscare on death
```

## Setup

### Option A — Rojo (recommended)

1. Install [Rojo](https://rojo.space) and the Rojo Studio plugin
2. `rojo serve` in this repo, connect from Studio, press Play
3. The project file creates the RemoteEvents, forces first person, and sets `Lighting.Technology = Future`; `MapBuilder` builds everything else at runtime

### Option B — manual copy/paste

1. Create `ReplicatedStorage/Remotes` with RemoteEvents named `TaskUpdate`, `Jumpscare`, `EntityAlert`, `NightChanged`, `FlashlightToggle`, `SprintRequest`
2. Copy each `src/ServerScriptService/*.server.lua` into a **Script** in ServerScriptService
3. Copy each `src/StarterPlayerScripts/*.client.lua` into a **LocalScript** in StarterPlayer/StarterPlayerScripts
4. Set `StarterPlayer.CameraMode = LockFirstPerson` and `Lighting.Technology = Future` in Properties
5. Press Play — the map, tags, entity, and spawn are created by `MapBuilder` at runtime

### Optional asset slots (everything works without them)

- `Jumpscare.client.lua` → `SOUND_ID` (scream/sting)
- `EntitySense.client.lua` → `HEARTBEAT_SOUND_ID` (looped heartbeat)
- `MapBuilder.server.lua` → `AMBIENT_LOOP_ID` (facility drone)

## Editing the map

Everything is data-driven at the top sections of `MapBuilder.server.lua`: `ROOMS`, `wall(...)` calls, `STATIONS` (task name/position/skill-check count), `LOCKERS`, `WAYPOINTS`, `EMERGENCY_LIGHTS`, and the props section. Move an entry, press Play, and the facility rebuilds. The full floor plan and placement legend are in **[docs/BuildGuide.md](docs/BuildGuide.md)**.

## Overtime, stats & the leaderboard

Beating Night 5 doesn't end the game anymore — after the survive screen the shift rolls into **OVERTIME**: endless nights numbered 6+ at night-5 difficulty (speed, senses, and blackouts are capped there). One wipe in Overtime ends the run and starts a fresh shift at night 1 — so "Best Night 9" on the leaderboard means someone survived four extra nights they didn't have to.

`StatsService.server.lua` keeps **Best Night / Escapes / Tasks** in leaderstats, persists them with DataStores, and mounts the **LONGEST SHIFTS** top-10 board on the lobby wall (Overtime runs show in red). To see persistence while testing in Studio: Game Settings → Security → **Enable Studio Access to API Services**. Without it the game plays normally; stats just reset per session.

## Turning on monetization

The three products from the BuildGuide launch plan are wired in `Monetization.server.lua` and **fully disabled by default** (every id is 0):

| Product | Type | What it does |
|---|---|---|
| Revive pass | Game Pass | One revive per night, where you died, after the jumpscare |
| 2x Battery pass | Game Pass | Halves flashlight drain (`BatteryX2` attribute) |
| Skip Night | Developer Product | Instantly completes the task phase — you still run the escape |

Create them on your game's Creator Hub page, paste the three ids at the top of the script, done. The revive and battery passes work with no extra UI; prompt Skip Night from your own shop button via `MarketplaceService:PromptProductPurchase`.
