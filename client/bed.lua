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
        setMod(g, B.backrest.modType, bed.backrest, B.backrest.upIndex)
    end
    if B.handle.enabled and bed.handle ~= nil then
        setMod(g, getHandleType(g), bed.handle, B.handle.outIndex)
    end
end

AddStateBagChangeHandler('stretcherBed', nil, function(bagName, _, value)
    local ent = GetEntityFromStateBagName(bagName)
    if ent and ent ~= 0 then apply(ent, value) end
end)

-- Gurneys that stream in later, or whose owner changed, get the saved state again
CreateThread(function()
    while true do
        local coords = GetEntityCoords(PlayerPedId())
        for _, veh in ipairs(GetGamePool('CVehicle')) do
            if Stretcher.IsGurney(veh) and #(GetEntityCoords(veh) - coords) < 60.0 then
                local bed = Entity(veh).state.stretcherBed
                if bed then apply(veh, bed) end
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
                    print(('[blaze_stretcher] lying pose: %s / %s'):format(a.dict, clip))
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

local hintShown = false
local function hint(show)
    if show == hintShown then return end
    hintShown = show
    if show then lib.showTextUI(Text.patient_keys, { position = 'left-center' }) else lib.hideTextUI() end
end

CreateThread(function()
    local k = B.keys
    while true do
        local sleep = 500
        local ped = PlayerPedId()
        local veh = GetVehiclePedIsIn(ped, false)

        if veh ~= 0 and Stretcher.IsGurney(veh) and GetPedInVehicleSeat(veh, Config.PatientSeat) == ped then
            sleep = 0
            local bed = Stretcher.Bed(veh)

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

            -- Keys
            if B.patientKeys and not IsEntityDead(ped) then
                hint(true)
                for _, c in pairs(k) do DisableControlAction(0, c, true) end
                if B.backrest.enabled and IsDisabledControlJustPressed(0, k.backrestUp) then
                    Stretcher.SetBed(veh, 'backrest', true)
                elseif B.backrest.enabled and IsDisabledControlJustPressed(0, k.backrestDown) then
                    Stretcher.SetBed(veh, 'backrest', false)
                elseif B.height.enabled and IsDisabledControlJustPressed(0, k.heightUp) then
                    Stretcher.SetBed(veh, 'high', true)
                elseif B.height.enabled and IsDisabledControlJustPressed(0, k.heightDown) then
                    Stretcher.SetBed(veh, 'high', false)
                elseif IsDisabledControlJustPressed(0, k.togglePose) then
                    Stretcher.SetBed(veh, 'lie', not bed.lie)
                end
            else
                hint(false)
            end
        else
            if playing then stopPose(ped) end
            hint(false)
        end
        Wait(sleep)
    end
end)
