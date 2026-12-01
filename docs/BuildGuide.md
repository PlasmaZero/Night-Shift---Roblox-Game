# NIGHT SHIFT Studio handoff

The repository provides the playable prototype and the gameplay scripts for the Studio-built HELIOS-7 facility. Build the final layout, props, suits, SENTINEL figure, and audio in Studio. A new empty place runs the prototype immediately.

## Connect an authored place

1. Connect Rojo in edit mode. The project manages gameplay scripts, first-person settings, shared modules, and remote events. Build and save the world in the Studio place. [Roblox’s partially managed Rojo workflow](https://create.roblox.com/docs/projects/rojo)
2. Set the Workspace boolean attribute `UseStudioWorld` to `true` while assembling the facility. Any reserved root name in the table below also selects the authored place. A partial setup reports its missing gameplay objects in the server Output.
3. Place the required objects directly under Workspace using these exact names. Put the tagged interactions inside `Facility`. Press **Play** after wiring them.
4. Set the authored place’s lighting in Studio. The prototype configures its own ambient settings at runtime.

| Workspace object | Class and behavior |
|---|---|
| `Facility` | Folder or Model for the rooms and interaction anchors. Include at least one valid task terminal. The prototype uses ten. |
| `NightShiftSpawn` | Enabled, neutral `SpawnLocation` at the checkpoint. Set `Duration` to 0 for immediate vulnerability during late-join play. |
| `ExitZone` | Anchored `BasePart` volume inside the elevator, large enough to contain a standing avatar’s HumanoidRootPart. Disable `CanCollide` and `CanQuery`. |
| `EntitySpawn` | Anchored `BasePart` marker. Its CFrame is the SENTINEL HumanoidRootPart’s spawn transform. Disable `CanCollide` and `CanQuery`. |
| `Entity` | A `Model` with direct children `Humanoid`, unanchored `HumanoidRootPart`, and `Head`. Use a welded, navigable rig. Optional BaseParts named `Visor` and `Core`, and a `PointLight` under Head, pick up state colors. |
| `Waypoints` | Folder of anchored `BasePart` markers `WP1`, `WP2`, and so on. The SENTINEL sorts them numerically. Leave adequate clearance around each marker and disable `CanCollide` and `CanQuery`. |

| Optional Studio object | How gameplay uses it |
|---|---|
| BasePart with tag `TaskStation` | Adds calibration and emergency bypass prompts. Anchor it where the player can see and reach it. Set string `TaskName` and number `Checks` (1–8, default 3). For custom art, listen to `StationState` (`IDLE`, `ACTIVE`, `IN_USE`, `COMPLETE`) or add a Light named `StatusLight` under the anchor. |
| BasePart with tag `HidingSpot` | Use an anchored invisible, non-colliding interior marker at avatar-root height. Its LookVector faces out. An optional `Entry` Attachment marks the entry/exit position. The default is four studs forward. Leave clear floor at the exit and room for a first-person view from the inside. |
| `Facility/Lights` and `Facility/EmergencyLights` | Put normal and backup Light instances under the appropriate folder, including via Parts or Attachments. Normal lights start at their authored settings. Emergency lights turn on during power cuts. Tag an individual normal Light `FlickerLight` for an occasional slow dim. |
| BasePart `ElevatorLight` under `Facility` | Optional red/green exit indicator. A Light under it changes color too. |
| BasePart `LeaderboardBoard` under `Facility` | Optional board surface. Its Front face carries the longest-shifts leaderboard. |

The prototype suit is applied only in the generated place. The authored place uses Studio’s character setup. Keep walls and closed doors queryable so they block the SENTINEL’s vision. Use the Navigation Mesh overlay to verify routes through each doorway with a 2-stud agent radius and a 6-stud height. [Roblox pathfinding and navigation visualization](https://create.roblox.com/docs/characters/pathfinding)

## Layout reference

The prototype gives the crew three long views between short, risky crossovers. Use the Main Hall and Central Corridor to let one player hold the SENTINEL in view while a teammate works. Keep two useful routes out of the four work rooms. The Power Nexus has one entrance and should feel like a deliberate commitment.

```mermaid
flowchart TD
    A["Atrium & elevator"] --- H["Main Hall"]
    H --- B["Bio Lab"]
    H --- C["Central Corridor"]
    H --- O["Control Room"]
    B --- R["Reactor Core"]
    B --- C
    O --- C
    O --- S["Server Farm"]
    R --- C
    S --- C
    R --- N["Back Corridor"]
    C --- N
    S --- N
    N --- P["Power Nexus"]
```

Keep the exit route readable after a power cut. Use stable floor markings or low emergency lights, then put the jumpscare outside the route-reading moments. Give the SENTINEL’s servo clicks room to breathe. Silence after a sound is more useful than continuous ambient noise for teaching players to listen.

| Task | Room | Position (X, Z) | Checks |
|---|---|---|---|
| Reroute Main Power | Power Nexus | -25, 113 | 5 |
| Contain the Leak | Bio Lab | -54, 16 | 3 |
| Seal the Specimen Vault | Bio Lab | -94, 18 | 3 |
| Purge the Coolant Loop | Reactor Core | -44, 60 | 4 |
| Restart the Reactor | Reactor Core | -94, 45 | 4 |
| Swap the Drive Arrays | Server Farm | 66, 56 | 3 |
| Trace the Data Fault | Server Farm | 57, 45 | 3 |
| Reboot the Mainframe | Control Room | 55, 31 | 4 |
| Sync the Archives | Control Room | 96, 10 | 3 |
| Reset the Security Grid | Main Hall | -40, -29 | 3 |

## Playtest checklist

| Scenario | Expected result |
|---|---|
| First solo night | Find the checkpoint and elevator during prep. Three stations activate. A task miss loses one locked stage and draws the SENTINEL. |
| Co-op at one terminal | Only one player calibrates at a time. Leave, die, or move beyond reach and another player can continue from the saved stages. Walk behind a wall and confirm the session cancels. |
| Emergency bypass | On Night 2 or later, choose Bypass at a terminal with at least two stages left. The alarm goes off at the start. Test a hit, a miss, and walking away. A hit completes the terminal. A miss costs a stage. Each attempt uses the bypass for that terminal. Check that both prompts are readable on touch. |
| First-person viewing | In **Server & Clients**, look directly at the SENTINEL, aim above it, break sight behind a wall, and hide in a pod. One unobstructed living crew member can hold it. A hidden player cannot. |
| Audio and decoys | Walk and then sprint behind a nearby wall with the SENTINEL out of sight. It investigates the sprint. Watch for lights dimming before it arrives. Use a decoy down a clear alternative route. Confirm that an obstructed throw retains the charge and a fault alarm outranks the decoy. |
| Blackout | Finish the last task during a random blackout. Main lights stay out for all of extraction and reset on the next prep. |
| Elevator | Send one player in while the other stays outside. The countdown continues. Only the player inside gets escape credit. Try a late join, a disconnect, a simultaneous wipe, and a full timeout. |
| Crew camera | With three clients, extract or go down on one client. Switch between the two living teammates. Kill or disconnect the viewed teammate, then confirm the camera follows the remaining player and returns to first person on respawn. |
| Persistence | In a published test place with Studio DataStore access and `EnableStudioStats` enabled, finish a terminal and extract, then rejoin. Verify that totals and Best Night are retained. |
| Device and motion settings | Check the calibration controls on keyboard, gamepad, and touch. Enable Roblox Reduce Motion and confirm the jumpscare, target warning, and calibration feedback remain readable. [Roblox accessibility guidance](https://create.roblox.com/docs/production/publishing/accessibility) |

## Tuning

Start by watching people run Night 1 without coaching. Record whether they recognize the target-lock cue, find the elevator with the lights out, and understand that a decoy competes with sprint noise. Revise room readability before changing the chase speeds. Test Night 5 separately with a two-player crew and time the longest route from a terminal to the elevator.

The first night starts with three terminals for one or two players. Campaign nights ramp up through Night 5. Overtime caps task burden, chase speed, calibration difficulty, and blackout frequency at that level. The SENTINEL walks at 19–23 studs per second before temporary increases, capped at 23.5. Crew members walk at 16 and sprint at 24. A full stamina bar allows about five seconds of movement at sprint speed.

The optional revive and battery passes are off in source. The original Skip Night product flow is retired because it could consume a purchase after the task phase ended. Co-op progression and the leaderboard work without a purchase. [Roblox’s purchase receipt guidance](https://create.roblox.com/docs/cloud-services/data-stores/player-data-purchasing)
