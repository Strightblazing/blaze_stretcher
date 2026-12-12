Config = {}

-- 'auto' | 'qbx' | 'qb' | 'esx' | 'standalone' (standalone = everyone counts as EMS)
Config.Framework = 'auto'

-- Logs every load/unload/push/patient step to F8 and the server console. Turn off when done testing.
Config.Debug = false

-- Jobs allowed to use stretchers: [job name] = minimum grade
Config.Jobs = {
    ambulance = 0,
    firefighter = 0,
}
Config.RequireOnDuty = true

---------------------------------------------------------------------
-- Gurney model (ONX Animated Gurney Stretcher Brute EjectoLift NX)
---------------------------------------------------------------------
Config.GurneyModel = `onx_gurney`
Config.ControlSeat = -1 -- gurney "driver" node: the medic controlling it
Config.PatientSeat = 0  -- gurney "passenger" node: the patient

---------------------------------------------------------------------
-- How medics move the gurney
--  'drive'  = medic steps into the gurney's control node and walks it with W/S.
--             Uses ONX's own pose and keeps their "hold H" height control.
--  'attach' = medic plays a push animation and the gurney is attached in front.
-- Test both on Monday and keep whichever looks better with the ONX model.
---------------------------------------------------------------------
-- ONX's control seat plays a plain sitting pose (their push clipset is commented out),
-- so 'attach' is the default.
Config.PushMode = 'attach'
Config.MaxPushSpeed = 2.2 -- m/s while in 'drive' mode (about walking/jogging pace)

Config.Attach = {
    offset = vec3(0.0, 1.45, -0.45), -- gurney position relative to the medic
    rotation = vec3(0.0, 0.0, 0.0),
    anim = { dict = 'anim@heists@box_carry@', clip = 'idle', flag = 50 },
    allowSprint = false,
    releaseKey = 'X', -- players can rebind in GTA settings > Key Bindings > FiveM
}

---------------------------------------------------------------------
-- Patients
---------------------------------------------------------------------
Config.AllowConscious = true  -- medics can place players who aren't downed
Config.PatientCanLeave = true -- conscious patients can climb off with F
Config.AllowSelfBoard = true  -- players can sit or lie on an empty stretcher themselves

---------------------------------------------------------------------
-- Bed controls: height, backrest, handle and the patient's pose, for the medic
-- (ox_target) and the patient on it (keys). Everyone nearby sees the same thing.
-- If a test shows a part does something else, change it here.
---------------------------------------------------------------------
Config.Bed = {
    -- Height uses the ONX convertible-roof animation (their "hold H").
    -- true = roof up is the high position. Flip it if Raise and Lower are swapped.
    -- lowerOnLoad: fold down while being loaded (and in the /stretcherpos preview).
    -- raiseOnUnload: stand back up when it comes out of the ambulance.
    height = { enabled = true, roofUpIsHigh = true, lowerOnLoad = true, raiseOnUnload = true },

    -- Backrest: ONX mod part onx_gurney_seat1 (mod type 32 = seats).
    -- modIsFlat = true: the part being ON means the backrest is flat (tested 2026-12-07).
    -- Flip it if Raise and Lower backrest are swapped.
    backrest = { enabled = true, modType = 32, upIndex = 0, modIsFlat = true },

    -- Push handle: ONX mod part onx_gurney_handle1. 'auto' finds its mod type.
    -- modIsIn = true: the part being ON means the handle is retracted (tested 2026-12-07).
    -- Flip it if Extend and Retract handle are swapped.
    handle = { enabled = true, modType = 'auto', outIndex = 0, modIsIn = true },

    -- Lying pose played on the patient (ONX's seat pose only sits upright).
    -- Tried in order: the first one that exists is used. clip = nil means the
    -- clip name is looked up from clipCandidates.
    -- Tested 2026-12-07: ONX's 'raised' pose is the flat one, 'lower' has the head up.
    lying = {
        { dict = 'veh@gurney@raised@base', clip = 'sit_idle' },
        { dict = 'anim@gangops@morgue@table@', clip = 'body_search' },
    },
    lyingBackrestUp = {
        { dict = 'veh@gurney@lower@base', clip = 'sit_idle' },
    },
    clipCandidates = { 'sit_idle', 'sit', 'idle', 'base', 'idle_a', 'lie', 'lay', 'ps_idle', 'ds_idle' },

    placedLieDown = true, -- patients placed by a medic lie down (false = sit upright)

    -- Bed keys for the patient (backrest, height, sit/lie). Off: only medics control
    -- the stretcher. Patients can always get off with F (Config.PatientCanLeave).
    patientKeys = false,
    keys = {
        backrestUp = 172,   -- up arrow
        backrestDown = 173, -- down arrow
        heightUp = 10,      -- page up
        heightDown = 11,    -- page down
        togglePose = 182,   -- L: sit upright / lie down
    },
    cooldown = 800, -- ms between changes
}

---------------------------------------------------------------------
-- Medical script compatibility (works with any medical script)
---------------------------------------------------------------------
Config.Medical = {
    -- Player state bags medical scripts set when someone is down.
    -- Covers wasabi_ambulance (v1 'dead', v2 'isDead'), Quasar, p_ambulancejob,
    -- and any script that follows the same convention.
    stateBags = { 'isDead', 'dead', 'inLastStand', 'lastStand', 'laststand', 'isDowned' },

    -- Framework metadata checked server-side (qb-ambulancejob, qbx_medical, ESX meta)
    metadata = { 'isdead', 'inlaststand' },

    -- Optional: your own check. Return true/false, or nil to fall through.
    -- Runs on BOTH client and server, so only use state bags or shared exports.
    -- Example: custom = function(id) return Player(id).state.myDeathState == true end,
    custom = nil,

    -- Players who are fully dead (ped health 0, e.g. esx_ambulancejob) can't sit
    -- in a vehicle seat, so they get attached lying on the gurney instead.
    deadAttach = {
        offset = vec3(0.0, 0.0, 1.05),
        rotation = vec3(0.0, 0.0, 180.0),
    },

    -- Many medical scripts replay a "dead in vehicle" animation while a player
    -- is in any vehicle, which fights the gurney's lying pose. When true, those
    -- animations are stopped while the player is on a stretcher.
    -- Turn off if your medical script already handles stretchers.
    poseGuard = true,
    poseGuardAnims = {
        { 'veh@low@front_ps@idle_duck', 'sit' },
        { 'veh@bus@passenger@common@idle_duck', 'sit' },
        { 'dead', 'dead_a' },
        { 'dead', 'dead_b' },
        { 'dead', 'dead_c' },
        { 'dead', 'dead_d' },
        { 'combat@damage@writhe', 'writhe_loop' },
        { 'combat@damage@rb_writhe', 'rb_writhe_loop' },
        -- Blaze Medical's "passed out in a vehicle" slump (and other crash-victim poses)
        { 'random@crash_rescue@car_death@std_car', 'loop' },
        { 'random@crash_rescue@car_death@low_car', 'loop' },
    },
}

---------------------------------------------------------------------
-- Distances / timing
---------------------------------------------------------------------
Config.InteractDistance = 3.0     -- ox_target distance
Config.PlaceDistance = 4.0        -- free gurney must be this close to the patient
Config.RearInteractDistance = 2.5 -- how close to the back bumper to load/unload
Config.LoadDistance = 4.0         -- gurney must be this close to the back bumper to load
Config.LoadDelay = 600            -- ms between doors opening and the gurney moving
Config.AutoCloseDoors = true
Config.DoorCloseDelay = 2500

---------------------------------------------------------------------
-- Getting stretchers
---------------------------------------------------------------------
Config.SpawnFromAmbulance = true -- "Get stretcher" on any ambulance that has a saved position
Config.MaxStretchersPerPlayer = 1

-- true = the server creates the gurney (CreateVehicleServerSetter). Turn this on if your
-- server uses sv_entityLockdown, which stops clients creating networked entities.
Config.SpawnOnServer = false
-- Vehicle type the server spawns the gurney as: 'automobile', 'bike', 'trailer', etc.
-- If server spawns float or fall over, try 'trailer'.
Config.GurneyVehicleType = 'automobile'

Config.Commands = {
    spawn = 'stretcher',     -- set to false to disable
    delete = 'delstretcher', -- set to false to disable
}

-- Empty stretchers with nobody near them get removed after this long
Config.Cleanup = { enabled = true, minutes = 15 }

---------------------------------------------------------------------
-- Positioning tool (/stretcherpos)
-- server.cfg: add_ace group.admin blaze_stretcher.admin allow
---------------------------------------------------------------------
Config.Positioner = {
    command = 'stretcherpos',
    ace = 'blaze_stretcher.admin',
    move = 0.01,        -- metres per frame while a key is held
    fineMove = 0.001,   -- with Shift held
    rotate = 0.5,       -- degrees per frame
    fineRotate = 0.05,
}

-- Used for ambulances whose saved entry is missing a value
Config.DefaultAmbulance = {
    doors = { 2, 3 },     -- 2 = rear left, 3 = rear right, 5 = trunk/hatch
    patientSeat = false,  -- false = patient stays on the stretcher while loaded
    unloadDistance = 2.0, -- metres behind the back bumper
}

---------------------------------------------------------------------
-- Text
---------------------------------------------------------------------
Config.Text = {
    title = 'Stretcher',
    place = 'Place on stretcher',
    remove = 'Take patient off',
    push = 'Push stretcher',
    release = 'Release stretcher',
    store = 'Put stretcher away',
    lie_on = 'Lie down on stretcher',
    sit_on = 'Sit on stretcher',
    patient_lie = 'Lay patient down',
    patient_sit = 'Sit patient up',
    get_off = 'Get off stretcher',
    handle_out = 'Extend handle',
    handle_in = 'Retract handle',
    load = 'Load stretcher',
    unload = 'Unload stretcher',
    get = 'Get stretcher',
    bed_raise = 'Raise gurney',
    bed_lower = 'Lower gurney',
    back_up = 'Raise backrest',
    back_down = 'Lower backrest',
    patient_keys = '[↑/↓] Backrest  \n[PgUp/PgDn] Gurney height  \n[L] Sit up / lie down  \n[F] Get off',
    get_off_hint = '[F] Get off stretcher',
    push_hint = '[F] Release stretcher',
    drive_hint = '[F] Step off stretcher',
    no_ambulance ='Push it to the back of an ambulance first.',

    not_medic = 'Only EMS can use stretchers.',
    no_gurney = 'No free stretcher nearby.',
    loaded = 'Stretcher loaded.',
    unloaded = 'Stretcher unloaded.',
    placed = 'Patient placed on the stretcher.',
    seat_taken = 'The stretcher already has a patient.',
    not_downed = "That person isn't injured enough for a stretcher.",
    too_far = "You're too far away.",
    no_position = 'This vehicle has no stretcher position yet. Use /stretcherpos.',
    already_loaded = 'This ambulance already has a stretcher loaded.',
    has_stretcher = "This ambulance's stretcher is already out.",
    limit = 'You already have a stretcher out.',
    step_off = 'Someone is already handling that stretcher.',
    occupied = 'Take the patient off first.',
    model_missing = 'Gurney model not found. Is the ONX gurney resource started?',
    control_failed = "Couldn't take control of the stretcher, try again.",
    saved = 'Stretcher position saved for %s.',
    no_vehicle = 'Stand next to the ambulance first.',
    cancelled = 'Positioning cancelled.',
    no_permission = "You don't have permission to do that.",
}
