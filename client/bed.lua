-- Bed controls: height (ONX roof animation), backrest and handle (ONX mod parts),
-- and the patient's sit/lie pose. State lives in the gurney's 'stretcherBed' bag:
-- { high = bool, backrest = bool, handle = bool, lie = bool } (nil = not changed yet)
local B = Config.Bed
local PERFORMANCE = { [11] = true, [12] = true, [13] = true, [14] = true, [15] = true, [16] = true, [17] = true, [18] = true }

function Stretcher.Bed(g)
    return Entity(g).state.stretcherBed or {}
end

-- Roof up = high unless roofUpIsHigh is false. Roof states: 0 up, 1 lowering, 2 down, 3 raising
function Stretcher.IsHigh(g)
    local b = Stretcher.Bed(g)
    if b.high ~= nil then return b.high end
    local up = GetConvertibleRoofState(g) == 0 or GetConvertibleRoofState(g) == 3
    return up == (B.height.roofUpIsHigh ~= false)
end

local handleType -- cached mod type of the handle part
local function getHandleType(g)
    if B.handle.modType ~= 'auto' then return B.handle.modType end
    if handleType then return handleType end
    SetVehicleModKit(g, 0)
    for t = 0, 49 do
        if t ~= B.backrest.modType and not PERFORMANCE[t] and GetNumVehicleMods(g, t) > 0 then
            handleType = t
            return t
        end
    end
end
Stretcher.HandleModType = getHandleType

-- Handle out <-> mod part on (modIsIn: the part being on means retracted)
local function handleModOn(out)
    if B.handle.modIsIn then return not out end
    return out
end

-- Is the handle out? The saved state, or what the gurney shows if it was never changed
function Stretcher.HandleOut(g)
    local b = Stretcher.Bed(g)
    if b.handle ~= nil then return b.handle end
    local t = getHandleType(g)
    if not t then return false end
    return handleModOn(GetVehicleMod(g, t) == B.handle.outIndex)
end

local function setMod(g, modType, on, index)
    if not modType then return end
    SetVehicleModKit(g, 0)
    if on then
        if GetVehicleMod(g, modType) ~= index then SetVehicleMod(g, modType, index, false) end
    elseif GetVehicleMod(g, modType) ~= -1 then
        RemoveVehicleMod(g, modType)
    end
end

local function apply(g, bed)
    if not DoesEntityExist(g) or type(bed) ~= 'table' then return end

    if B.height.enabled and bed.high ~= nil then
        local roofUp = (bed.high == (B.height.roofUpIsHigh ~= false))
        local state = GetConvertibleRoofState(g)
        if roofUp and state ~= 0 and state ~= 3 then
            RaiseConvertibleRoof(g, false)
        elseif not roofUp and state ~= 2 and state ~= 1 then
            LowerConvertibleRoof(g, false)
        end
    end
    if B.backrest.enabled and bed.backrest ~= nil then
        local modOn = bed.backrest
        if B.backrest.modIsFlat then modOn = not bed.backrest end
        setMod(g, B.backrest.modType, modOn, B.backrest.upIndex)
    end
    if B.handle.enabled and bed.handle ~= nil then
        setMod(g, getHandleType(g), handleModOn(bed.handle), B.handle.outIndex)
    end
end

AddStateBagChangeHandler('stretcherBed', nil, function(bagName, _, value)
    local ent = GetEntityFromStateBagName(bagName)
    if ent and ent ~= 0 then apply(ent, value) end
end)

-- Does the gurney already look like its saved state? (cheap native reads, no changes)
local function matches(g, bed)
    if B.height.enabled and bed.high ~= nil then
        local state = GetConvertibleRoofState(g)
        local roofUp = (bed.high == (B.height.roofUpIsHigh ~= false))
        if roofUp ~= (state == 0 or state == 3) then return false end
    end
    if B.backrest.enabled and bed.backrest ~= nil then
        local modOn = bed.backrest
        if B.backrest.modIsFlat then modOn = not bed.backrest end
        if (GetVehicleMod(g, B.backrest.modType) == B.backrest.upIndex) ~= modOn then return false end
    end
    if B.handle.enabled and bed.handle ~= nil then
        local t = getHandleType(g)
        if t and (GetVehicleMod(g, t) == B.handle.outIndex) ~= handleModOn(bed.handle) then return false end
    end
    return true
end

-- Gurneys that stream in later, or whose owner changed, get the saved state again.
-- Only touches a gurney when it doesn't already match.
CreateThread(function()
    while true do
        local gurneys = Stretcher.NearbyGurneys()
        for i = 1, #gurneys do
            local veh = gurneys[i]
            if DoesEntityExist(veh) then
                local bed = Entity(veh).state.stretcherBed
                if bed and not matches(veh, bed) then apply(veh, bed) end
            end
        end
        Wait(1500)
    end
end)

local lastSend = 0
function Stretcher.SetBed(g, key, value)
    local now = GetGameTimer()
    if now - lastSend < (B.cooldown or 800) then return end
    lastSend = now
    TriggerServerEvent('blaze_stretcher:server:setBed', VehToNet(g), key, value)
end

---------------------------------------------------------------------
-- Patient pose: sitting is ONX's own seat pose; lying is played on top
---------------------------------------------------------------------
local resolved = {} -- [list] = { dict, clip } or false

local function resolve(list)
    if resolved[list] ~= nil then return resolved[list] end
    for _, a in ipairs(list or {}) do
        if DoesAnimDictExist(a.dict) and pcall(lib.requestAnimDict, a.dict, 2000) then
            local clips = a.clip and { a.clip } or B.clipCandidates
            for _, clip in ipairs(clips) do
                if GetAnimDuration(a.dict, clip) > 0.0 then
                    resolved[list] = { dict = a.dict, clip = clip }
                    Dbg('lying pose: %s / %s', a.dict, clip)
                    return resolved[list]
                end
            end
        end
    end
    resolved[list] = false
    return false
end

local playing -- anim we started, so we can stop it

local function stopPose(ped)
    if playing then
        StopAnimTask(ped, playing.dict, playing.clip, 2.0)
        playing = nil
    end
end

-- Side help box for the patient. hint(text) shows it, hint(false) hides it.
local hintShown = false
local function hint(text)
    if text == hintShown then return end
    hintShown = text
    if text then lib.showTextUI(text, { position = 'left-center', icon = 'bed' }) else lib.hideTextUI() end
end

-- The gurney this player is on as the patient (live natives, not the cache)
local function myGurney()
    local ped = PlayerPedId()
    local veh = GetVehiclePedIsIn(ped, false)
    if veh ~= 0 and Stretcher.IsGurney(veh) and GetPedInVehicleSeat(veh, Config.PatientSeat) == ped then
        return veh, ped
    end
end

-- Get off by ourselves: ONX's exit point is broken and the lying anim blocks GTA's own exit
function Stretcher.GetOff()
    local g, ped = myGurney()
    if not g then return end
    stopPose(ped)
    ClearPedTasksImmediately(ped) -- warps the ped out of the seat
    local pos = GetOffsetFromEntityInWorldCoords(g, 1.2, 0.0, 0.0)
    SetEntityCoords(ped, pos.x, pos.y, pos.z, false, false, false, false)
    Dbg('patient got off')
    -- patient.lua sees we left and tells the server
end

local ACTIONS = {
    backrestUp = function(g) if B.backrest.enabled then Stretcher.SetBed(g, 'backrest', true) end end,
    backrestDown = function(g) if B.backrest.enabled then Stretcher.SetBed(g, 'backrest', false) end end,
    heightUp = function(g) if B.height.enabled then Stretcher.SetBed(g, 'high', true) end end,
    heightDown = function(g) if B.height.enabled then Stretcher.SetBed(g, 'high', false) end end,
    togglePose = function(g) Stretcher.SetBed(g, 'lie', not Stretcher.Bed(g).lie) end,
}

local lastAction = {}
local function run(name, source)
    local g, ped = myGurney()
    if not g or IsEntityDead(ped) then return end
    local now = GetGameTimer()
    if now - (lastAction[name] or 0) < 300 then return end -- both input paths fire for one press
    lastAction[name] = now
    Dbg('patient key: %s (%s)', name, source)
    if name == 'getOff' then
        if Config.PatientCanLeave then Stretcher.GetOff() end
    else
        ACTIONS[name](g)
    end
end

-- Path 1: FiveM key bindings (players can rebind these in Settings > Key Bindings > FiveM)
local KEYBIND_DEFAULTS = {
    backrestUp = 'UP', backrestDown = 'DOWN', heightUp = 'PAGEUP', heightDown = 'PAGEDOWN', togglePose = 'L',
}
if B.patientKeys then
    for name, key in pairs(KEYBIND_DEFAULTS) do
        lib.addKeybind({
            name = 'blaze_stretcher_' .. name,
            description = 'Stretcher (patient): ' .. name,
            defaultKey = key,
            onPressed = function() run(name, 'keybind') end,
        })
    end
end

RegisterCommand('stretcheroff', function()
    if myGurney() then Stretcher.GetOff() end
end, false)

-- Path 2: read the controls directly every frame
local EXIT_CONTROLS = { 23, 75 } -- F (on foot / in vehicle)

CreateThread(function()
    local k = B.keys
    local active = false
    while true do
        local sleep = 500
        local g, ped = myGurney()

        if g then
            sleep = 0
            local bed = Stretcher.Bed(g)

            -- Pose
            if bed.lie then
                local anim = (bed.backrest and resolve(B.lyingBackrestUp)) or resolve(B.lying)
                if anim then
                    if playing and (playing.dict ~= anim.dict or playing.clip ~= anim.clip) then stopPose(ped) end
                    if not IsEntityPlayingAnim(ped, anim.dict, anim.clip, 3) then
                        TaskPlayAnim(ped, anim.dict, anim.clip, 8.0, 8.0, -1, 1, 0, false, false, false)
                        playing = anim
                    end
                end
            else
                stopPose(ped)
            end

            local alive = not IsEntityDead(ped)
            if not active then
                active = true
                Dbg('patient controls on (alive %s)', tostring(alive))
            end

            -- Get off with F
            for i = 1, #EXIT_CONTROLS do DisableControlAction(0, EXIT_CONTROLS[i], true) end
            if alive and Config.PatientCanLeave then
                for i = 1, #EXIT_CONTROLS do
                    if IsDisabledControlJustPressed(0, EXIT_CONTROLS[i]) then run('getOff', 'control') break end
                end
            end

            -- Bed keys, and the side help box
            if B.patientKeys and alive then
                hint(Text.patient_keys)
                for name, c in pairs(k) do
                    DisableControlAction(0, c, true)
                    if IsDisabledControlJustPressed(0, c) then run(name, 'control') end
                end
            elseif alive and Config.PatientCanLeave then
                hint(Text.get_off_hint)
            else
                hint(false)
            end
        else
            if active then
                active = false
                Dbg('patient controls off')
            end
            if playing then stopPose(ped or PlayerPedId()) end
            hint(false)
        end
        Wait(sleep)
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and hintShown then lib.hideTextUI() end
end)
