# NIGHT SHIFT [HORROR]

A Roblox survival horror game: complete janitor tasks during 5 escalating nights while an entity that **only moves when unobserved** hunts you. First person is forced, the map is pitch dark, and your flashlight, stamina, and nerve are all limited.

**The whole facility is built by code** — map, rooms, lockers, task stations, patrol waypoints, lighting, even the entity rig. Sync the scripts and press Play; there is nothing to build by hand.

## Core loop

1. Round starts → players spawn in the facility lobby (PREP)
2. Night begins → 2 + night random task stations light up red across the facility (TASKS)
3. The entity patrols. **It freezes while any player looks at it. It moves when nobody does.** It chases what it *sees* — and it hears sprinting through walls. Completing a task makes noise it comes to investigate.
4. Finish every task → **the power dies** → find the hidden service elevator off the far end of the back corridor, guided by its green glow (ESCAPE)
5. Each night: more tasks, a faster entity, more blackouts
6. Death → jumpscare → respawn (if everyone is down at once, the night restarts)
7. Beat Night 5 → survive screen → the shift loops

## Controls

| Input | Action |
|---|---|
| WASD | Move |
| **Shift** (hold) / RUN button | Sprint (drains the stamina bar) |
| **F** / LIGHT button | Flashlight (battery drains on, recharges off) |
| **E** (hold) | Complete task stations, enter/exit lockers |

## The chase math (why running feels fair)

| Who | Speed |
|---|---|
| Player walking | 16 |
| **Entity (night 1 → 5)** | **19 → 23** (+1 during the escape, capped at 23.5) |
| Player sprinting | 24 (+50%) |

The entity is always faster than a walking player and always slower than a sprinting one — but a full stamina bar only lasts ~5 seconds, regens ~7, and hitting zero winds you until it recovers to 25. Sprint too early and it runs you down; that's the game.

It only chases players it can actually **see** (range + field of view + line of sight), remembers your last seen position for a few seconds after you break contact — and **sprinting is loud**: within ~26 studs it hears you through walls. Walk when it's near.

Hiding in a locker removes you from its targeting — and the lockers are hollow with a vent slit, so in first person you genuinely watch it stalk past. It won't let you climb in if it's within 9 studs, though. It already saw you.

## Repository layout

```
default.project.json                      Rojo project (Remotes folder, forced first person, Future lighting)
docs/BuildGuide.md                        Full design, map legend, monetization & launch guide
src/
  ServerScriptService/
    MapBuilder.server.lua                 Builds the ENTIRE facility + entity rig in code
    GameManager.server.lua                Night/phase state machine (PREP/TASKS/ESCAPE/FAILED/WON)
    EntityAI.server.lua                   Freeze-when-seen hunter (patrol/investigate/hunt/attack)
    SprintService.server.lua              Server-authoritative sprint + stamina
    FlashlightServer.server.lua           Replicates your beam to other players
    TaskStation.server.lua                Per-night random task activation (tag: TaskStation)
    HidingSpot.server.lua                 Enter/exit lockers (tag: HidingSpot)
    NightEvents.server.lua                Random blackouts + the escape-phase power cut
    LightFlicker.server.lua               Flickering lights (tag: FlickerLight)
  StarterPlayerScripts/
    Sprint.client.lua                     Shift/mobile sprint intent
    Flashlight.client.lua                 First-person beam with sway + battery
    HUD.client.lua                        Banner, objective, stamina/battery bars, win/fail screens
    EntitySense.client.lua                Proximity heartbeat vignette + desaturation
    Jumpscare.client.lua                  Asset-free jumpscare on death
```

## Setup

### Option A — Rojo (recommended)

1. Install [Rojo](https://rojo.space) and the Rojo Studio plugin
2. `rojo serve` in this repo, connect from Studio, press Play
3. The project file creates the RemoteEvents, forces first person, and sets `Lighting.Technology = Future`; `MapBuilder` builds everything else at runtime

### Option B — manual copy/paste

1. Create `ReplicatedStorage/Remotes` with RemoteEvents named `TaskUpdate`, `Jumpscare`, `NightChanged`, `FlashlightToggle`, `SprintRequest`
2. Copy each `src/ServerScriptService/*.server.lua` into a **Script** in ServerScriptService
3. Copy each `src/StarterPlayerScripts/*.client.lua` into a **LocalScript** in StarterPlayer/StarterPlayerScripts
4. Set `StarterPlayer.CameraMode = LockFirstPerson` and `Lighting.Technology = Future` in Properties
5. Press Play — the map, tags, entity, and spawn are created by `MapBuilder` at runtime

### Optional asset slots (everything works without them)

- `Jumpscare.client.lua` → `SOUND_ID` (scream/sting)
- `EntitySense.client.lua` → `HEARTBEAT_SOUND_ID` (looped heartbeat)
- `MapBuilder.server.lua` → `AMBIENT_LOOP_ID` (facility drone)

## Editing the map

Everything is data-driven at the top sections of `MapBuilder.server.lua`: `ROOMS`, `wall(...)` calls, `STATIONS` (task name/position/hold time), `LOCKERS`, `WAYPOINTS`, `EMERGENCY_LIGHTS`, and the props section. Move an entry, press Play, and the facility rebuilds. The full floor plan and placement legend are in **[docs/BuildGuide.md](docs/BuildGuide.md)**.
