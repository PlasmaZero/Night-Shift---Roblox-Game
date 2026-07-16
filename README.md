# NIGHT SHIFT [HORROR]

A Roblox survival horror game: complete janitor tasks during 5 escalating nights while an entity that **only moves when unobserved** hunts you.

## Core loop

1. Round starts → player spawns in facility lobby, lights on
2. "Night begins" → lights cut to emergency mode, tasks appear (mop spills, restore breakers, lock doors)
3. Entity spawns at far point, patrols. **It freezes when any player looks at it. It sprints when nobody is looking.**
4. Complete all tasks → make it to the exit elevator → next night
5. Each night: more tasks, faster entity, less flashlight battery, new mechanics
6. Death → jumpscare → spectate or retry
7. Beat Night 5 → win screen, badge, unlock "Endless Mode"

Target session: 15–25 min full run.

## Repository layout

```
default.project.json                      Rojo project (also builds the Remotes folder)
docs/BuildGuide.md                        Full design, map, monetization & launch guide
src/
  ServerScriptService/
    GameManager.server.lua                Round/night manager
    EntityAI.server.lua                   Freeze-when-seen hunter AI
    TaskStation.server.lua                Hold-to-complete task stations (tag: TaskStation)
    HidingSpot.server.lua                 Enter/exit lockers (tag: HidingSpot)
    LightFlicker.server.lua               Flickering lights (tag: FlickerLight)
  StarterPlayerScripts/
    Flashlight.client.lua                 F-toggle flashlight with battery drain
    Jumpscare.client.lua                  Full-screen jumpscare on death
    HUD.client.lua                        Night/task counter HUD
```

## Setup

### Option A — Rojo (recommended)

1. Install [Rojo](https://rojo.space) and the Rojo Studio plugin
2. `rojo serve` in this repo, connect from Studio
3. The project file creates `ReplicatedStorage/Remotes` with the RemoteEvents
   (`TaskUpdate`, `Jumpscare`, `NightChanged`, `FlashlightToggle`) and syncs all scripts

### Option B — manual copy/paste

1. Create `ReplicatedStorage/Remotes` with RemoteEvents named `TaskUpdate`, `Jumpscare`, `NightChanged`, `FlashlightToggle`
2. Copy each `src/ServerScriptService/*.server.lua` into a **Script** in ServerScriptService
3. Copy each `src/StarterPlayerScripts/*.client.lua` into a **LocalScript** in StarterPlayer/StarterPlayerScripts

### In-Studio setup (both options)

- `Workspace/Waypoints` — folder of Parts the entity patrols between
- `Workspace/Entity` — humanoid rig with a `Head` and `HumanoidRootPart` (Rig Builder → R15 block rig works to start)
- Tag parts with the built-in Tag Editor: `TaskStation`, `HidingSpot`, `FlickerLight` — the scripts find everything by tag, so place unlimited copies with zero extra code
- Replace the placeholder `SOUND_ID` / `IMAGE_ID` in `Jumpscare.client.lua` with assets you own
- The flashlight in this starter kit is fully client-side; a server-validated version (`Flashlight_Server`) is a planned upgrade

See **[docs/BuildGuide.md](docs/BuildGuide.md)** for the map blueprint, entity AI design, atmosphere checklist, monetization plan, launch strategy, and build order.
