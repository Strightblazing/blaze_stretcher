# blaze_stretcher

Stretcher handling for the **ONX Animated Gurney Stretcher (Brute EjectoLift NX)**. It works with **any ambulance**: you set the loaded position for each model in game with `/stretcherpos`. You don't need to edit any vehicle meta, liveries or YTDs.

Requires: `ox_lib`, `ox_target`, the ONX gurney (`onx-evp-d-gurney`) **and `onx-evp-a-shared`**, which holds the gurney's seat layout and poses. Without it the gurney has no usable seats. Frameworks: Qbox, QBCore, ESX or standalone. Works with any medical script (see below). The ONX gurney is **not included**. If you ever release this script, tell people to buy the gurney from ONX.

## Install
1. Drop `blaze_stretcher` into your resources folder.
2. Make sure it starts **after** `ox_lib`, `ox_target`, your framework and the ONX gurney resource.
3. In `server.cfg`, give admins the positioning tool:
   ```
   add_ace group.admin blaze_stretcher.admin allow
   ```
4. Set your EMS job names in `config.lua` (`Config.Jobs`).
5. If your server uses `sv_entityLockdown`, set `Config.SpawnOnServer = true` so the server creates the gurneys. If server-spawned gurneys behave oddly, try `Config.GurneyVehicleType = 'trailer'`.

## Set up each ambulance (once per model)
1. Spawn the ambulance and stand at the back.
2. Type `/stretcherpos`. A gurney appears inside with the rear doors open.
3. Move it into place:
   - Arrow keys: forward, back, left, right
   - PgUp/PgDn: up and down
   - Q/E: rotate
   - Hold Shift for fine movement
4. Press **Enter**. Name it, then pick which doors open, an optional patient seat inside, and how far behind the bumper it unloads.
5. It saves to `data/positions.json` and applies to every ambulance of that model right away.

Run `/stretcherpos` again on the same model to adjust it. It starts from the saved spot.

## How EMS use it
| Target | Options |
|---|---|
| Back of an ambulance | **Get stretcher**, **Load stretcher**, **Unload stretcher** |
| The gurney (EMS) | **Push**, **Release**, **Load stretcher** (at the back of an ambulance), **Raise/Lower gurney**, **Raise/Lower backrest**, **Extend/Retract handle**, **Lay patient down / Sit patient up**, **Take patient off**, **Put stretcher away** |
| The gurney (anyone) | **Sit on stretcher**, **Lie down on stretcher** |
| A player near a free gurney | **Place on stretcher** |

While pushing, press **F** (or X, or `/stretcherrelease`) to let go.

**Patients on the stretcher** get off with F. Only medics control the bed (set `Config.Bed.patientKeys = true` to give patients ↑/↓ backrest, PgUp/PgDn height and L sit/lie).

Commands: `/stretcher` spawns one in front of you, and `/delstretcher` removes the closest empty one.

If a bed control moves the wrong part (for example, Raise and Lower are swapped), fix it in `Config.Bed`: you don't need to change any code.

## Things to test first (Monday)
1. **`Config.PushMode`**: start with `'drive'`. You'll be using ONX's built-in control seat, so W/S walks it and hold H changes the height. If that pose looks wrong, switch to `'attach'` and tune `Config.Attach.offset`.
2. **Seats**: `Config.ControlSeat = -1` and `Config.PatientSeat = 0` match ONX's driver and passenger nodes. Swap them if the medic ends up lying down.
3. **Downed players**: place a downed player with your medical script running. If their death animation fights the gurney pose, see the next section.

## Medical script compatibility
The script works out who is downed by checking things in this order:
1. Your own `Config.Medical.custom` function, if you set one.
2. The player state bags most medical scripts set: `isDead`, `dead`, `inLastStand`, `lastStand`, `isDowned`. This covers wasabi_ambulance (v1 and v2), Quasar, p_ambulancejob and anything else that follows the same convention.
3. Framework metadata: `isdead` and `inlaststand` (qb-ambulancejob, qbx_medical, ESX).
4. Whether the player's character is actually dead or dying.

**Fully dead players** (ped health at 0, as with esx_ambulancejob) can't sit in a vehicle seat. They get laid on top of the gurney instead. You can tune where they sit with `Config.Medical.deadAttach`.

**Animation conflicts.** Many medical scripts replay a "dead in vehicle" sitting animation, and that fights the gurney's lying pose. `Config.Medical.poseGuard` stops those animations while the player is on a stretcher. If a script uses a different animation, add it to `poseGuardAnims`. If the patient flickers between poses, set `poseGuard = false`.

**Built-in stretchers.** Some medical scripts, including Wasabi, ship their own stretcher. Turn that off in their config so the two don't overlap.

**For other scripts to read:**
- `LocalPlayer.state.onStretcher` is set while a player is on a stretcher or riding in the ambulance.
- The client event `blaze_stretcher:onStretcher` fires with `(isOn, entity)`.
