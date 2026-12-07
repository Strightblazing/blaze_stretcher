-- Other resources can read LocalPlayer.state.onStretcher or listen to
-- 'blaze_stretcher:onStretcher' (isOn, entity) to pause their own death animation.

local current -- entity the player is on: the gurney, or the ambulance if moved into a seat
local gurney  -- the gurney the player belongs to (kept while riding in an ambulance seat)
local busy = false -- a seat warp is in progress: the sync loop must not read half-done state
local loggedNoCollision = false -- debug: log the loaded no-collision once per ride
local dead = Config.Medical.deadAttach

local function setOnStretcher(gurneyNet, ent)
    local value = gurneyNet or false
    if (LocalPlayer.state.onStretcher or false) == value then return end
    LocalPlayer.state:set('onStretcher', value, true)
    TriggerEvent('blaze_stretcher:onStretcher', value and true or false, ent)
end

local function isAttachedToGurney()
    return current and DoesEntityExist(current) and IsEntityAttachedToEntity(cache.ped, current)
end

-- ONX's seat lets a knock ragdoll the patient off (CanDetachViaRagdoll). Hold them on
-- while they're on a stretcher, and put back whatever ragdoll setting they had.
local protectedRagdoll -- nil = not protecting; otherwise the ragdoll setting to restore
local function protect(ped)
    if protectedRagdoll == nil then protectedRagdoll = CanPedRagdoll(ped) end
    SetPedCanRagdoll(ped, false)
    SetPedCanBeKnockedOffVehicle(ped, 1) -- never
end

local function unprotect()
    if protectedRagdoll == nil then return end
    local ped = PlayerPedId()
    SetPedCanRagdoll(ped, protectedRagdoll)
    SetPedCanBeKnockedOffVehicle(ped, 0) -- default
    protectedRagdoll = nil
end

-- Tell the server we're off our gurney and forget it
local function clearPatient()
    unprotect()
    loggedNoCollision = false
    Dbg('patient: off the stretcher (was on gurney %s)', tostring(gurney))
    if gurney and DoesEntityExist(gurney) and Stretcher.IsGurney(gurney) then
        TriggerServerEvent('blaze_stretcher:server:patientState', VehToNet(gurney), false)
    end
    current, gurney = nil, nil
    setOnStretcher(false)
end

local function warpOut(ped)
    local veh = GetVehiclePedIsIn(ped, false)
    if veh == 0 then return end
    TaskLeaveVehicle(ped, veh, 16) -- 16 = warp out
    local untilTime = GetGameTimer() + 500
    while IsPedInAnyVehicle(ped, false) and GetGameTimer() < untilTime do Wait(0) end
    if IsPedInAnyVehicle(ped, false) then ClearPedTasksImmediately(ped) end
end

RegisterNetEvent('blaze_stretcher:client:enterGurney', function(gurneyNet)
    local g = Stretcher.NetToEntity(gurneyNet)
    if not g or not Stretcher.IsGurney(g) then return end
    busy = true
    local ped = PlayerPedId() -- live handle, not the cache

    if IsPedInAnyVehicle(ped, false) then warpOut(ped) end

    if IsEntityDead(ped) then
        -- Fully dead peds can't take a seat: lay them on top instead
        AttachEntityToEntity(ped, g, 0, dead.offset.x, dead.offset.y, dead.offset.z,
            dead.rotation.x, dead.rotation.y, dead.rotation.z, false, false, false, false, 2, true)
    else
        ClearPedTasksImmediately(ped)
        SetPedIntoVehicle(ped, g, Config.PatientSeat)
    end

    current, gurney = g, g
    setOnStretcher(gurneyNet, g)
    TriggerServerEvent('blaze_stretcher:server:patientState', gurneyNet, true)
    busy = false
end)

RegisterNetEvent('blaze_stretcher:client:leaveGurney', function()
    if not gurney and not LocalPlayer.state.onStretcher then return end
    busy = true
    local ped = PlayerPedId()
    local from = current

    if from and DoesEntityExist(from) and IsEntityAttachedToEntity(ped, from) then
        DetachEntity(ped, true, false)
    elseif from and GetVehiclePedIsIn(ped, false) == from then
        if Stretcher.IsGurney(from) then
            -- ONX's exit point is broken and the lying pose blocks GTA's exit: warp out at once
            ClearPedTasksImmediately(ped)
        else
            warpOut(ped) -- riding in a real ambulance seat
        end
    end
    Dbg('patient: taken off by a medic (seated %s)', tostring(GetVehiclePedIsIn(ped, false) ~= 0))

    if from and DoesEntityExist(from) then
        local pos = GetOffsetFromEntityInWorldCoords(from, 1.2, 0.0, 0.0)
        SetEntityCoords(ped, pos.x, pos.y, pos.z, false, false, false, false)
    end

    clearPatient()
    busy = false
end)

RegisterNetEvent('blaze_stretcher:client:moveToSeat', function(ambNet, seat)
    if isAttachedToGurney() then return end -- dead patients ride on the stretcher
    local amb = Stretcher.NetToEntity(ambNet)
    if not amb or not IsVehicleSeatFree(amb, seat) then return end
    busy = true
    SetPedIntoVehicle(PlayerPedId(), amb, seat)
    current = amb -- gurney stays set, so getting out later still frees it
    setOnStretcher(ambNet, amb)
    busy = false
end)

-- Keep state in sync (self-boarding, being pulled off, revived, etc.)
CreateThread(function()
    local guard = Config.Medical.poseGuardAnims
    while true do
        local sleep = 500
        if not busy then
            -- Read the live ped and vehicle, not ox_lib's cache: it can lag right after a seat warp
            local ped = PlayerPedId()
            local veh = GetVehiclePedIsIn(ped, false)
            if veh == 0 then veh = nil end

            if veh and Stretcher.IsGurney(veh) and GetPedInVehicleSeat(veh, Config.PatientSeat) == ped and not LocalPlayer.state.onStretcher then
                current, gurney = veh, veh
                setOnStretcher(VehToNet(veh), veh)
                TriggerServerEvent('blaze_stretcher:server:patientState', VehToNet(veh), true)
            end

            if LocalPlayer.state.onStretcher then
                local stillOn = (veh and veh == current) or isAttachedToGurney()
                if not stillOn then
                    clearPatient()
                else
                    sleep = 0
                    if not Config.PatientCanLeave then DisableControlAction(0, 75, true) end
                    protect(ped) -- bumps (pushing into an ambulance, etc.) can't knock them off

                    -- Loaded in an ambulance: ONX's seat keeps the patient's collision on, which
                    -- would push them out through the ambulance roof. Ignore that ambulance only.
                    local loadedIn = gurney and DoesEntityExist(gurney) and Entity(gurney).state.loadedIn
                    if loadedIn and NetworkDoesNetworkIdExist(loadedIn) then
                        local amb = NetworkGetEntityFromNetworkId(loadedIn)
                        if amb ~= 0 then
                            if Config.Debug and not loggedNoCollision then
                                loggedNoCollision = true
                                Dbg('patient: loaded in amb %s, ignoring its collision (in seat %s, attached %s)',
                                    loadedIn, tostring(GetVehiclePedIsIn(ped, false) ~= 0), tostring(IsEntityAttached(ped)))
                            end
                            SetEntityNoCollisionEntity(ped, amb, true)
                            SetEntityNoCollisionEntity(amb, ped, true)
                        end
                    end

                    -- Stop medical scripts' "dead in vehicle" anims fighting the gurney pose
                    if Config.Medical.poseGuard and veh and Stretcher.IsGurney(veh) then
                        for i = 1, #guard do
                            if IsEntityPlayingAnim(ped, guard[i][1], guard[i][2], 3) then
                                StopAnimTask(ped, guard[i][1], guard[i][2], 8.0)
                            end
                        end
                    end
                end
            end
        end
        Wait(sleep)
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    local ped = PlayerPedId()
    unprotect()
    if isAttachedToGurney() then DetachEntity(ped, true, false) end
    if LocalPlayer.state.onStretcher then LocalPlayer.state:set('onStretcher', false, true) end
end)
