# blaze_stretcher: handoff for Claude Code

## What this is
A FiveM stretcher resource built around the ONX Animated Gurney (`onx_gurney`). The gurney is a **vehicle**, not a prop:
- Seat -1 is the medic's control node.
- Seat 0 is the patient node.
- ONX's own "hold H" height control works when someone is in seat -1.

It works with **any ambulance**. The loaded position for each ambulance model is set in game with `/stretcherpos` and saved to `data/positions.json`, then shared with clients through `GlobalState.stretcherPositions` (keyed by `ModelKey(hash)`). The ONX `misc_s` bone is **not** used, and the ONX gurney assets must never be bundled with this resource.

## Rules to keep
- **Frameworks:** Qbox, QBCore, ESX or standalone. They're handled in `client/bridge.lua` and `server/bridge.lua`.
- **Medical scripts:** it must work with any of them (Wasabi, qbx_medical, qb-ambulancejob, esx_ambulancejob, Quasar, p_ambulancejob, Blaze Medical). Downed detection lives in `shared/medical.lua`, driven by `Config.Medical`. Never hard-depend on one medical script.
- **Notifications:** all of them go through ox_lib notify (`lib.notify` or the `ox_lib:notify` event). No custom sounds.
- **Interactions:** ox_target only. ox_lib for keybinds, text UI and input dialogs.
- **UI:** show the user a preview before adding any new UI.
- **Server authority:** the server validates every action (job, distance, entity state). Clients only do the entity work they must own, like attaching and seat warps.

## File map
- `config.lua`: all settings and text.
- `shared/utils.lua`: `ModelKey` (normalises signed and unsigned model hashes) and `GurneyKey`.
- `shared/medical.lua`: `Medical.IsDowned(serverId)`, which runs on both client and server.
- `client/main.lua`: the `Stretcher` helper table (gurney lookups, rear point of a vehicle, taking control of an entity).
- `client/push.lua`: pushing. `Config.PushMode` is `'drive'` (stand in seat -1) or `'attach'` (gurney attached in front of the ped with a push animation).
- `client/patient.lua`: getting patients on and off. Fully dead peds are attached on top using `Config.Medical.deadAttach`. It also contains the pose guard.
- `client/ambulance.lua`: load/unload attach and detach, spawning, and door syncing through the `stretcherDoors` state bag.
- `client/positioner.lua`: the `/stretcherpos` tool. Arrows, PgUp/PgDn and Q/E move the gurney, Enter saves, Backspace cancels.
- `client/targets.lua`: every ox_target option.
- `server/main.lua`: validation, the state bags, saving positions, commands and cleanup.

## State bags
- **Gurney:** `loadedIn` (ambulance net id), `pusher`, `patient` (server id), `transferred`, `blazeStretcher`.
- **Ambulance:** `loadedStretcher` (gurney net id), `stretcherNet` (the stretcher that came out of this ambulance), `stretcherDoors`.
- **Player:** `onStretcher`, plus the client event `blaze_stretcher:onStretcher(isOn, entity)`.

## Status
The code is written but has **not been run in game yet**. The user now has the ONX gurney.

## Done (2026-12-07)
1. **Bug review.** Deleting a gurney now clears the ambulance's `stretcherNet` and `loadedStretcher` (`removeGurney`), and clients check that a net id really is a gurney (`Stretcher.NetIsGurney`), because net ids get reused. A patient who rode in an ambulance seat frees the gurney when they get out. The patient sync loop pauses during seat warps and uses live natives. A door-close token stops an old auto-close from shutting the doors on the next load. Stretchers are rebuilt from `blazeStretcher` state after a resource restart. `place` refuses players already on a stretcher. `setPusher` checks distance, `attachFailed` checks the job, and the non-EMS notification in the control seat no longer spams.
2. **Server-side spawn.** `Config.SpawnOnServer` / `Config.GurneyVehicleType` use the `blaze_stretcher:spawn` callback (`CreateVehicleServerSetter`). Both paths share `checkSpawn`.

## Next tasks
1. **Test in game with the user and tune:**
   - `PushMode`: try drive mode versus attach mode.
   - Seat numbers: confirm -1 is the medic and 0 is the patient.
   - `deadAttach` offset: where fully dead players sit on the gurney.
   - `poseGuardAnims`: add any animations the user's medical script plays.
2. **Set up positions** with `/stretcherpos` for each of the user's SAMS ambulance models.
