Stretcher = {
    pushing = nil,  -- gurney entity this player is pushing (attach mode)
    editing = false -- positioning tool open
}

function Notify(msg, nType)
    lib.notify({ title = Text.title, description = msg, type = nType or 'inform' })
end

function Stretcher.IsGurney(veh)
    return veh and veh ~= 0 and DoesEntityExist(veh) and ModelKey(GetEntityModel(veh)) == GurneyKey
end

-- Local copy of the saved ambulance positions: reading GlobalState unpacks the whole
-- table every time, and ox_target checks this every frame while aiming at a vehicle
local positions = GlobalState.stretcherPositions or {}
AddStateBagChangeHandler('stretcherPositions', 'global', function(_, _, value)
    positions = value or {}
end)

function Stretcher.GetPositions()
    return positions
end

function Stretcher.GetAmbulanceData(veh)
    if not veh or veh == 0 or Stretcher.IsGurney(veh) then return nil end
    return Stretcher.GetPositions()[ModelKey(GetEntityModel(veh))]
end

-- Point behind the back bumper of a vehicle
function Stretcher.RearPoint(veh, extra)
    local min = GetModelDimensions(GetEntityModel(veh))
    return GetOffsetFromEntityInWorldCoords(veh, 0.0, min.y - (extra or 0.5), 0.0)
end

function Stretcher.NetToEntity(netId, timeout)
    if not netId then return nil end
    local untilTime = GetGameTimer() + (timeout or 3000)
    while not NetworkDoesNetworkIdExist(netId) and GetGameTimer() < untilTime do Wait(0) end
    if not NetworkDoesNetworkIdExist(netId) then return nil end
    local ent = NetworkGetEntityFromNetworkId(netId)
    return (ent ~= 0 and DoesEntityExist(ent)) and ent or nil
end

function Stretcher.TakeControl(ent, timeout)
    if NetworkHasControlOfEntity(ent) then return true end
    local untilTime = GetGameTimer() + (timeout or 2000)
    NetworkRequestControlOfEntity(ent)
    while not NetworkHasControlOfEntity(ent) and GetGameTimer() < untilTime do
        Wait(0)
        NetworkRequestControlOfEntity(ent)
    end
    return NetworkHasControlOfEntity(ent)
end

-- One shared scan of the vehicle pool: nearby gurneys and ambulances with a saved
-- position. Target checks, the bed sync and lookups read these short lists instead.
local NEARBY_RANGE = 80.0
local nearGurneys, nearAmbulances = {}, {}

function Stretcher.RefreshNearby()
    local coords = GetEntityCoords(PlayerPedId())
    local g, a = {}, {}
    for _, veh in ipairs(GetGamePool('CVehicle')) do
        if #(GetEntityCoords(veh) - coords) <= NEARBY_RANGE then
            local key = ModelKey(GetEntityModel(veh))
            if key == GurneyKey then
                g[#g + 1] = veh
            elseif positions[key] then
                a[#a + 1] = veh
            end
        end
    end
    nearGurneys, nearAmbulances = g, a
end

function Stretcher.NearbyGurneys() return nearGurneys end

CreateThread(function()
    while true do
        Stretcher.RefreshNearby()
        Wait(1000)
    end
end)

function Stretcher.ClosestGurney(coords, radius, filter)
    local best, bestDist = nil, radius
    for _, veh in ipairs(nearGurneys) do
        if DoesEntityExist(veh) and Stretcher.IsGurney(veh) then
            local d = #(GetEntityCoords(veh) - coords)
            if d <= bestDist and (not filter or filter(veh)) then
                best, bestDist = veh, d
            end
        end
    end
    return best
end

function Stretcher.IsLoaded(gurney)
    return Entity(gurney).state.loadedIn ~= nil
end

-- Net id still points at a gurney (net ids get reused after an entity is deleted)
function Stretcher.NetIsGurney(n)
    if type(n) ~= 'number' or not NetworkDoesNetworkIdExist(n) then return false end
    return Stretcher.IsGurney(NetworkGetEntityFromNetworkId(n))
end

-- Ambulance has a stretcher loaded (ignores stale state if that gurney was deleted)
function Stretcher.HasLoaded(amb)
    return Stretcher.NetIsGurney(Entity(amb).state.loadedStretcher)
end

function Stretcher.HasPatient(gurney)
    return not IsVehicleSeatFree(gurney, Config.PatientSeat) or Entity(gurney).state.patient ~= nil
end

-- A gurney that a patient can be placed on
function Stretcher.FreeGurneyNear(coords)
    return Stretcher.ClosestGurney(coords, Config.PlaceDistance, function(g)
        return not Stretcher.IsLoaded(g) and not Stretcher.HasPatient(g)
    end)
end

-- A gurney that can be loaded into this ambulance
function Stretcher.LoadableGurney(amb)
    return Stretcher.ClosestGurney(Stretcher.RearPoint(amb), Config.LoadDistance, function(g)
        if Stretcher.IsLoaded(g) then return false end
        if not IsVehicleSeatFree(g, Config.ControlSeat) then return false end
        if IsEntityAttached(g) and Stretcher.pushing ~= g then return false end
        return true
    end)
end

-- An ambulance (with a saved position and nothing loaded) whose back is near this gurney
function Stretcher.AmbulanceFor(gurney)
    local coords = GetEntityCoords(gurney)
    local best, bestDist = nil, Config.LoadDistance
    for _, veh in ipairs(nearAmbulances) do
        if veh ~= gurney and DoesEntityExist(veh) and Stretcher.GetAmbulanceData(veh) and not Stretcher.HasLoaded(veh) then
            local d = #(Stretcher.RearPoint(veh) - coords)
            if d <= bestDist then best, bestDist = veh, d end
        end
    end
    return best
end

function Stretcher.NearRear(veh)
    return #(GetEntityCoords(cache.ped) - Stretcher.RearPoint(veh)) <= Config.RearInteractDistance
end

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    if Stretcher.pushing and DoesEntityExist(Stretcher.pushing) then
        DetachEntity(Stretcher.pushing, true, true)
        ClearPedTasks(cache.ped)
    end
    if Stretcher.editing then lib.hideTextUI() end -- only our own box (bed.lua hides the patient hint)
end)
