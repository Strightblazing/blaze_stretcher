-- Other resources can read LocalPlayer.state.onStretcher or listen to
-- 'blaze_stretcher:onStretcher' (isOn, entity) to pause their own death animation.

local current -- gurney (or ambulance, if moved into a seat) the player is on
local dead = Config.Medical.deadAttach

local function setOnStretcher(gurney, ent)
    local value = gurney or false
    if (LocalPlayer.state.onStretcher or false) == value then return end
    LocalPlayer.state:set('onStretcher', value, true)
    TriggerEvent('blaze_stretcher:onStretcher', value and true or false, ent)
end

local function isAttachedToGurney()
    return current and DoesEntityExist(current) and IsEntityAttachedToEntity(cache.ped, current)
end

RegisterNetEvent('blaze_stretcher:client:enterGurney', function(gurneyNet)
    local g = Stretcher.NetToEntity(gurneyNet)
    if not g then return end
    local ped = cache.ped

    if IsPedInAnyVehicle(ped, false) then
        TaskLeaveVehicle(ped, GetVehiclePedIsIn(ped, false), 16)
        Wait(100)
    end

    if IsEntityDead(ped) then
        -- Fully dead peds can't take a seat: lay them on top instead
        AttachEntityToEntity(ped, g, 0, dead.offset.x, dead.offset.y, dead.offset.z,
            dead.rotation.x, dead.rotation.y, dead.rotation.z, false, false, false, false, 2, true)
    else
        ClearPedTasksImmediately(ped)
        SetPedIntoVehicle(ped, g, Config.PatientSeat)
    end

    current = g
    setOnStretcher(gurneyNet, g)
    TriggerServerEvent('blaze_stretcher:server:patientState', gurneyNet, true)
end)

RegisterNetEvent('blaze_stretcher:client:leaveGurney', function()
    local ped = cache.ped
    local g = current

    if g and DoesEntityExist(g) and IsEntityAttachedToEntity(ped, g) then
        DetachEntity(ped, true, false)
    elseif IsPedInAnyVehicle(ped, false) then
        g = GetVehiclePedIsIn(ped, false)
        TaskLeaveVehicle(ped, g, 16)
        Wait(150)
    end

    if g and DoesEntityExist(g) then
        local pos = GetOffsetFromEntityInWorldCoords(g, 1.2, 0.0, 0.0)
        SetEntityCoords(ped, pos.x, pos.y, pos.z, false, false, false, false)
        if Stretcher.IsGurney(g) then
            TriggerServerEvent('blaze_stretcher:server:patientState', VehToNet(g), false)
        end
    end

    current = nil
    setOnStretcher(false)
end)

RegisterNetEvent('blaze_stretcher:client:moveToSeat', function(ambNet, seat)
    if isAttachedToGurney() then return end -- dead patients ride on the stretcher
    local amb = Stretcher.NetToEntity(ambNet)
    if not amb or not IsVehicleSeatFree(amb, seat) then return end
    SetPedIntoVehicle(cache.ped, amb, seat)
    current = amb
    setOnStretcher(ambNet, amb)
end)

-- Keep state in sync (self-boarding, being pulled off, revived, etc.)
CreateThread(function()
    local guard = Config.Medical.poseGuardAnims
    while true do
        local sleep = 500
        local ped = cache.ped
        -- Read the live vehicle, not ox_lib's cache: the cache can lag right after a seat warp
        local veh = GetVehiclePedIsIn(ped, false)
        if veh == 0 then veh = nil end

        if veh and Stretcher.IsGurney(veh) and GetPedInVehicleSeat(veh, Config.PatientSeat) == ped and not LocalPlayer.state.onStretcher then
            current = veh
            setOnStretcher(VehToNet(veh), veh)
            TriggerServerEvent('blaze_stretcher:server:patientState', VehToNet(veh), true)
        end

        if LocalPlayer.state.onStretcher then
            local stillOn = (veh and veh == current) or isAttachedToGurney()
            if not stillOn then
                if current and DoesEntityExist(current) and Stretcher.IsGurney(current) then
                    TriggerServerEvent('blaze_stretcher:server:patientState', VehToNet(current), false)
                end
                current = nil
                setOnStretcher(false)
            else
                sleep = 0
                if not Config.PatientCanLeave then DisableControlAction(0, 75, true) end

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

        Wait(sleep)
    end
end)
