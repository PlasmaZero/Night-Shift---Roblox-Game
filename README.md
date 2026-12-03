# NIGHT SHIFT [HORROR]

You’re the night crew at HELIOS-7, a research facility where the SENTINEL only moves when nobody is watching. Restore the terminals, keep your crew alive, and get back to the elevator before its doors close.

For an existing Studio place, download [NightShift_CrewGuidance.rbxmx](builds/NightShift_CrewGuidance.rbxmx) and insert it into **ReplicatedStorage** in edit mode. A project connected to this revision through Rojo already includes the scripts.

## How a shift plays

- **Prep.** You have eight seconds to find the checkpoint, the route to the elevator, and the first hallway. Every player starts the night with a fresh flashlight battery, stamina bar, and one decoy.
- **Calibration.** Find the red terminals and lock the sweeping needle in the marked zone. A miss costs one stage and draws the SENTINEL. Leave the terminal to run or hide and a teammate can finish the remaining stages. Solo players start with three terminals and cap at five. Larger crews get more.
- **Work orders.** The HUD lists rooms with open repairs. When every remaining panel has a technician, it shows where the crew is working. A custom terminal can name its room with the string attribute `TaskRoom`.
- **Hiding and extraction.** Occupied pods offer the exit action to their occupant. During extraction, the elevator shows a steady **LIFT OPEN** sign when its door is in view and within 38 studs.
- **Emergency bypass.** From Night 2, a terminal with two or more stages left offers one bypass per attempt. It sounds the alarm immediately. Land one faster, narrower check to finish the terminal. If you miss, you lose a stage and can resume standard calibration.
- **The SENTINEL.** Keep it in view with an unobstructed sightline to freeze it. It hears sprinting through walls and remembers where it last saw you. Listen for servo clicks and watch for ceiling lights dimming as it approaches. Walk when you can. Save sprint for a chase.
- **Decoys.** Aim at a clear floor or corridor at least six studs away and deploy a decoy. Its signal can draw the SENTINEL away from your route or a teammate. If the machine already sees a target or is following a terminal fault alarm, that takes priority. An obstructed throw keeps your charge.
- **Extraction.** The last calibration cuts the main power and starts a 50-second elevator countdown. Every player must enter the elevator to earn an escape. If at least one person makes it, the crew advances. Deaths during calibration can respawn while the rest of the crew is still alive. During extraction, regular respawns stop.
- **Crew camera.** Downed, extracted, and waiting players can follow active teammates. The game returns you to first person when you rejoin the crew.
- **Overtime.** Get out on Night 5 to unlock the endless shift at Night 5 difficulty. A failed standard night retries. A failed Overtime night ends the run and takes the crew back to Night 1.

| Action | Keyboard and mouse | Gamepad | Touch |
|---|---|---|---|
| Sprint | Hold Shift | Hold left stick click | Hold RUN |
| Flashlight | F | Y / Triangle | LIGHT |
| Terminal or maintenance pod | E | X / Square | On-screen prompt |
| Start emergency bypass | Hold R | Hold LB / L1 | Bypass prompt |
| Lock calibration needle | E or click | X / Square | HIT |
| Leave calibration | Q or walk away | B / Circle | Leave |
| Deploy decoy | G | D-pad Up | DECOY |
| Switch spectator target | V | RB / R1 | Tap crew camera |

The SENTINEL’s cyan visor means patrol, amber means it heard something, violet means it is searching, red means it is hunting, and white means it is frozen. Roblox’s **Reduce Motion** setting disables camera compression and shake while keeping the target-lock warning readable.

## Run the prototype

1. Install [Rojo](https://rojo.space/docs/v7/getting-started/installation/) and its Roblox Studio plugin.
2. Run `rojo serve` from this repository. Connect to it from Studio in a new place and press **Play**. An empty place uses the existing procedural prototype.
3. Use Studio’s **Server & Clients** mode with at least two clients to verify co-op and extraction. Use the Device Emulator to check touch layouts. [Roblox Studio testing modes](https://create.roblox.com/docs/studio/testing-modes)

The gameplay scripts also support an authored place. The [Studio handoff and playtest checklist](docs/BuildGuide.md) lists the required marker names, tags, and rig parts so the facility, suits, and SENTINEL model can be built in Studio.

## Repository

| Path | Contents |
|---|---|
| `default.project.json` | Rojo mappings for scripts, shared rules, and network events |
| `src/ReplicatedStorage/GameRules.lua` | Shared difficulty, chase speeds, round timers, and calibration math |
| `src/ServerScriptService/` | Round lifecycle, SENTINEL, interactions, resources, lighting, and persistence |
| `src/StarterPlayerScripts/` | Input, HUD, flashlight rendering, and horror effects |
| `tests/gameplay.luau` | Regression checks for core rules, timing, and save retries |

Run `luau tests/gameplay.luau` from the repo root with the [Luau CLI](https://github.com/luau-lang/luau/releases). For a separate Studio stats test, use a published test experience, enable Studio access to API services there, and set the Workspace boolean attribute `EnableStudioStats` to `true`. The test uses separate DataStore names. [Roblox DataStore setup](https://create.roblox.com/docs/cloud-services/data-stores)

The revive and battery game-pass IDs are disabled by default in `Entitlements.lua`. The old paid Skip Night flow has been retired. The prototype and leaderboard are playable without purchases.
