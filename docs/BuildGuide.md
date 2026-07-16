# NIGHT SHIFT — Complete Roblox Horror Game Build Guide

A survival horror game where you complete janitor tasks during 5 escalating nights while an entity that only moves when unobserved hunts you.

---

## 1. Core Game Loop

1. Round starts → player spawns in facility lobby, lights on
2. "Night begins" → lights cut to emergency mode, tasks appear (mop spills, restore breakers, lock doors)
3. Entity spawns at far point, patrols. **It freezes when any player looks at it. It sprints when nobody is looking.**
4. Complete all tasks → make it to the exit elevator → next night
5. Each night: more tasks, faster entity, less flashlight battery, new mechanics (Night 3: lights flicker off entirely; Night 5: two entities)
6. Death → jumpscare → spectate or retry
7. Beat Night 5 → win screen, badge, unlock "Endless Mode"

Target session: 15–25 min full run. Rounds are individually short so death doesn't feel brutal.

## 2. Why This Design Works on Roblox

- **The "don't blink" mechanic is clip-bait.** TikTok/YouTube Shorts of players screaming while walking backwards = free marketing. Doors grew almost entirely on this.
- **Task-based objectives** give players a reason to move through dangerous space instead of camping.
- **Night structure** = natural difficulty curve + natural place to sell revives/skips.
- **Small map** = fast to build, easy to make dense and atmospheric.

## 3. Map Blueprint (build this in Studio)

Facility layout, roughly 200x200 studs:

- **Lobby/Elevator** — safe zone, round start/end
- **Main Hall** — central spine connecting everything, long sightlines (important: the monster mechanic needs sightlines to be fun)
- **4 Task Rooms** — Cafeteria, Storage, Boiler Room, Offices. Each has 1–2 task stations and 1–2 hiding lockers
- **Breaker Room** — the "risk room": restoring power is a mandatory task, farthest from the elevator
- **Vents/back corridors** — alternate routes so players aren't ever fully trapped

Atmosphere checklist:

- Lighting.Technology = Future, Lighting.Brightness ≈ 0.5, dark Ambient/OutdoorAmbient (e.g. RGB 15,15,20)
- Atmosphere object: Density 0.4+, dark Color — creates fog that limits view distance
- PointLights that flicker (script included), red emergency lights
- Ambient SoundService loop: low drone + random distant bangs (free on the Creator Store / Toolbox audio, filter by "horror ambience")
- ColorCorrection: slight desaturation, low contrast boost

## 4. Systems You Need (all scripted in `src/`)

| System | Script | Where it goes |
|---|---|---|
| Game/round manager | GameManager.server.lua | ServerScriptService |
| Entity AI (freeze-when-seen + pathfinding) | EntityAI.server.lua | ServerScriptService |
| Flashlight with battery | Flashlight.client.lua (server validation planned) | StarterPlayerScripts |
| Tasks (hold-to-complete stations) | TaskStation.server.lua | ServerScriptService |
| Hiding lockers | HidingSpot.server.lua | ServerScriptService |
| Jumpscare + death | Jumpscare.client.lua | StarterPlayerScripts |
| Flickering lights | LightFlicker.server.lua | ServerScriptService |

## 5. Studio Setup (exact steps)

1. Roblox Studio → New Baseplate → File > Publish to Roblox
2. Game Settings → "Allow Third Party Sales" off, set genre Horror, age guidelines questionnaire (your content: "mild fear" tier keeps you available to more players)
3. Create folder structure:
   - ReplicatedStorage/Remotes (RemoteEvents: `TaskUpdate`, `Jumpscare`, `NightChanged`, `FlashlightToggle`)
   - ReplicatedStorage/Assets (entity model, flashlight tool)
   - ServerScriptService (server scripts)
   - StarterPlayer/StarterPlayerScripts (client scripts)
4. Build the entity: any humanoid rig works to start (Rig Builder plugin → R15 block rig, color it black, PointLight with red color in head, Humanoid.WalkSpeed set by script). Upgrade the model later — gameplay first.
5. Tag things with CollectionService tags (via Tag Editor): `TaskStation`, `HidingSpot`, `FlickerLight`. The scripts find everything by tag so you can place unlimited copies with zero extra code.

## 6. The Entity AI Design (the heart of the game)

States: **Patrol → Hunt → Frozen → Attack**

- Patrol: walks between waypoints (Parts in a folder named "Waypoints")
- Detection: raycast + distance check to each player every 0.2s
- **Frozen: every frame, check if any living player's camera is facing the entity AND has line of sight. If yes → anchor, speed 0.** (Client reports "I see it" via RemoteEvent with server-side sanity validation, or pure server-side using character orientation — the included script uses server-side head direction, which is exploit-proof.)
- Hunt: when unobserved and a player is within detection range → pathfind to them at high speed
- Attack: within 4 studs → kill, fire Jumpscare remote to that client

Difficulty scaling per night: `WalkSpeed = 14 + night * 3`, `DetectionRange = 40 + night * 10`.

## 7. Monetization Plan

- **Revive pass** (Game Pass, ~99 R$): one free revive per night
- **Flashlight skins / trails** (cosmetic passes, 50–200 R$)
- **Skip Night** (Developer Product, ~75 R$, consumable)
- **2x Battery pass**
- **Endless Mode leaderboard** drives retention; sell cosmetic ranks
- Never sell "monster can't kill you" — kills the game's soul and reviews.

## 8. Launch & Growth

1. Playtest with friends → watch them, note where they get lost or bored
2. Icon + thumbnail: dark, single entity face, high contrast — A/B test two versions
3. Title format that works in the genre: short + brackets, e.g. **"NIGHT SHIFT [HORROR]"**
4. Post clips of the freeze mechanic on TikTok/Shorts (screen record a chase in Studio)
5. First update within 2 weeks of launch (new night, new entity skin) — the algorithm rewards updated games
6. Enable Roblox's paid ads only after organic retention (D1 > 15%) looks decent — otherwise you burn Robux on a leaky bucket

## 9. Build Order (realistic solo timeline)

- **Week 1:** Graybox map, lighting/atmosphere, flashlight
- **Week 2:** Entity AI + freeze mechanic (spend the most time here — tune until it's scary)
- **Week 3:** Tasks, lockers, round loop, nights 1–5 scaling
- **Week 4:** Jumpscare, sounds, UI, deaths/win screen, polish
- **Week 5–6:** Playtesting, monetization, icon/thumbnail, publish

## 10. Free Resources

- Kenney.nl + Roblox Creator Store for props/sounds (filter audio by "verified")
- Plugins: Rig Builder (built-in), Tag Editor (built-in), F3X for building, Atmos for lighting presets
- Creator docs: create.roblox.com/docs — especially PathfindingService, CollectionService, ProximityPrompt
