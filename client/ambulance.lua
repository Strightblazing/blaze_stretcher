-- Doors are driven by a state bag so every client sees them open/close
AddStateBagChangeHandler('stretcherDoors', nil, function(bagName, _, value)
    if type(value) ~= 'table' then return end
    local ent = GetEntityFromStateBagName(bagName)
    if not ent or ent == 0 then return end

    for _, door in ipairs(value.doors or {}) do
        if value.open then
            SetVehicleDoorOpen(ent, door, false, false)
        else
            SetVehicleDoorShut(ent, door, false)
        end
    end
end)

RegisterNetEvent('blaze_stretcher:client:debug', function(msg) print(msg) end)

RegisterNetEvent('blaze_stretcher:client:attach', function(gurneyNet, ambNet)
    local g, amb = Stretcher.NetToEntity(gurneyNet), Stretcher.NetToEntity(ambNet)
    local data = amb and Stretcher.GetAmbulanceData(amb)
    Dbg('attach received: gurney %s (%s) amb %s (%s) data %s, have control %s, pushing it %s',
        gurneyNet, tostring(g), ambNet, tostring(amb), tostring(data ~= nil),
        tostring(g and NetworkHasControlOfEntity(g)), tostring(g ~= nil and Stretcher.pushing == g))
    if not g or not amb or not data then
        return TriggerServerEvent('blaze_stretcher:server:attachFailed', gurneyNet, ambNet)
    end

    if Stretcher.pushing == g then Stretcher.StopPush() end
    Wait(Config.LoadDelay)

    if not Stretcher.TakeControl(g) then
        Dbg('attach: could not take control of gurney %s', gurneyNet)
        return TriggerServerEvent('blaze_stretcher:server:attachFailed', gurneyNet, ambNet)
    end

    local o, r = data.offset, data.rotation
    AttachEntityToEntity(g, amb, 0, o.x + 0.0, o.y + 0.0, o.z + 0.0, r.x + 0.0, r.y + 0.0, r.z + 0.0,
        false, false, false, false, 2, true)
    Dbg('attach: attached to amb %s -> %s', ambNet, tostring(IsEntityAttachedToEntity(g, amb)))
    TriggerServerEvent('blaze_stretcher:server:moveDone', gurneyNet, 'attach')
end)

RegisterNetEvent('blaze_stretcher:client:detach', function(gurneyNet, ambNet)
    local g, amb = Stretcher.NetToEntity(gurneyNet), Stretcher.NetToEntity(ambNet)
    Dbg('detach received: gurney %s (%s) amb %s (%s), have control %s',
        gurneyNet, tostring(g), ambNet, tostring(amb), tostring(g and NetworkHasControlOfEntity(g)))
    if not g or not amb then
        return TriggerServerEvent('blaze_stretcher:server:detachFailed', gurneyNet, ambNet)
    end
    local data = Stretcher.GetAmbulanceData(amb) or {}

    Wait(Config.LoadDelay)
    if not Stretcher.TakeControl(g) then
        Dbg('detach: could not take control of gurney %s', gurneyNet)
        return TriggerServerEvent('blaze_stretcher:server:detachFailed', gurneyNet, ambNet)
    end

    DetachEntity(g, true, true)
    Dbg('detach: still attached after detach %s', tostring(IsEntityAttached(g)))
    local pos = Stretcher.RearPoint(amb, data.unloadDistance or Config.DefaultAmbulance.unloadDistance)
    SetEntityCoords(g, pos.x, pos.y, pos.z, false, false, false, false)
    SetEntityHeading(g, GetEntityHeading(amb) + (data.unloadHeading or 0.0))
    SetVehicleOnGroundProperly(g)
    TriggerServerEvent('blaze_stretcher:server:moveDone', gurneyNet, 'detach')
end)

local function settle(veh)
    if Stretcher.TakeControl(veh, 1500) then
        SetVehicleOnGroundProperly(veh)
        SetVehicleDirtLevel(veh, 0.0)
    end
end

function Stretcher.Spawn(coords, heading, ambNet)
    local model = Config.GurneyModel
    if not IsModelInCdimage(model) then return Notify(Text.model_missing, 'error') end

    -- Server-created gurney (works with sv_entityLockdown)
    if Config.SpawnOnServer then
        local net, err = lib.callback.await('blaze_stretcher:spawn', false,
            { x = coords.x, y = coords.y, z = coords.z }, heading, ambNet)
        if not net then return Notify(err or Text.not_medic, 'error') end
        local veh = Stretcher.NetToEntity(net)
        if veh then settle(veh) Stretcher.RefreshNearby() end
        return veh
    end

    local ok, err = lib.callback.await('blaze_stretcher:canSpawn', false, ambNet)
    if not ok then return Notify(err or Text.not_medic, 'error') end
    lib.requestModel(model)

    local veh = CreateVehicle(model, coords.x, coords.y, coords.z, heading, true, false)
    SetModelAsNoLongerNeeded(model)
    if veh == 0 then return end

    SetVehicleOnGroundProperly(veh)
    SetEntityAsMissionEntity(veh, true, true)
    SetVehicleHasBeenOwnedByPlayer(veh, true)
    SetVehicleDirtLevel(veh, 0.0)

    local net = VehToNet(veh)
    SetNetworkIdCanMigrate(net, true)
    TriggerServerEvent('blaze_stretcher:server:register', net, ambNet)
    Stretcher.RefreshNearby()
    return veh
end

function Stretcher.GetFromAmbulance(amb)
    local data = Stretcher.GetAmbulanceData(amb)
    if not data then return Notify(Text.no_position, 'error') end
    local pos = Stretcher.RearPoint(amb, data.unloadDistance or Config.DefaultAmbulance.unloadDistance)
    Stretcher.Spawn(pos, GetEntityHeading(amb) + (data.unloadHeading or 0.0), VehToNet(amb))
end

RegisterNetEvent('blaze_stretcher:client:spawnInFront', function()
    local pos = GetOffsetFromEntityInWorldCoords(cache.ped, 0.0, 1.8, 0.0)
    Stretcher.Spawn(pos, GetEntityHeading(cache.ped))
end)

RegisterNetEvent('blaze_stretcher:client:deleteNearest', function()
    local g = Stretcher.ClosestGurney(GetEntityCoords(cache.ped), 5.0)
    if not g then return Notify(Text.no_gurney, 'error') end
    TriggerServerEvent('blaze_stretcher:server:store', VehToNet(g))
end)
