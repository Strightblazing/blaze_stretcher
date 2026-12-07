local RES = GetCurrentResourceName()
local positions = {}
local stretchers = {} -- [netId] = { owner, lastActive, amb }

local function Notify(src, msg, nType)
    TriggerClientEvent('ox_lib:notify', src, { title = Text.title, description = msg, type = nType or 'inform' })
end

---------------------------------------------------------------------
-- Positions
---------------------------------------------------------------------
local function loadPositions()
    local raw = LoadResourceFile(RES, 'data/positions.json')
    positions = (raw and json.decode(raw)) or {}
    GlobalState.stretcherPositions = positions
end

local function savePositions()
    SaveResourceFile(RES, 'data/positions.json', json.encode(positions, { indent = true }), -1)
    GlobalState.stretcherPositions = positions
end

CreateThread(loadPositions)

---------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------
local function getEntity(netId)
    if type(netId) ~= 'number' then return nil end
    local ent = NetworkGetEntityFromNetworkId(netId)
    if not ent or ent == 0 or not DoesEntityExist(ent) then return nil end
    return ent
end

local function getGurney(netId)
    local ent = getEntity(netId)
    if ent and ModelKey(GetEntityModel(ent)) == GurneyKey then return ent end
end

local function ambData(amb)
    return positions[ModelKey(GetEntityModel(amb))]
end

local function distTo(src, ent)
    return #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(ent))
end

local function playerFromPed(ped)
    if not ped or ped == 0 then return nil end
    for _, id in ipairs(GetPlayers()) do
        if GetPlayerPed(id) == ped then return tonumber(id) end
    end
end

-- Patient on a gurney: tracked in state (covers dead patients lying on top) or the seat
local function getPatient(g)
    local p = Entity(g).state.patient
    if p and GetPlayerName(p) then return p end
    return playerFromPed(GetPedInVehicleSeat(g, Config.PatientSeat))
end

local function occupied(g)
    return GetPedInVehicleSeat(g, Config.ControlSeat) ~= 0
        or GetPedInVehicleSeat(g, Config.PatientSeat) ~= 0
        or getPatient(g) ~= nil
end

local function touch(netId)
    if stretchers[netId] then stretchers[netId].lastActive = os.time() end
end

local function canUse(src)
    return Bridge.IsMedic(src) or Bridge.IsAdmin(src)
end

local function setDoors(amb, data, open)
    local doors = (data and data.doors) or Config.DefaultAmbulance.doors
    Entity(amb).state:set('stretcherDoors', { open = open, doors = doors, t = GetGameTimer() }, true)

    if open and Config.AutoCloseDoors then
        SetTimeout(Config.LoadDelay + Config.DoorCloseDelay, function()
            if DoesEntityExist(amb) then
                Entity(amb).state:set('stretcherDoors', { open = false, doors = doors, t = GetGameTimer() }, true)
            end
        end)
    end
end

---------------------------------------------------------------------
-- Spawning / storing
---------------------------------------------------------------------
lib.callback.register('blaze_stretcher:canSpawn', function(src, ambNet)
    if not canUse(src) then return false, Text.not_medic end

    local count = 0
    for netId, info in pairs(stretchers) do
        if info.owner == src and getGurney(netId) then count = count + 1 end
    end
    if count >= Config.MaxStretchersPerPlayer then return false, Text.limit end

    if ambNet then
        local amb = getEntity(ambNet)
        if not amb then return false, Text.no_vehicle end
        if distTo(src, amb) > 10.0 then return false, Text.too_far end
        local st = Entity(amb).state
        if (st.stretcherNet and getGurney(st.stretcherNet)) or (st.loadedStretcher and getGurney(st.loadedStretcher)) then
            return false, Text.has_stretcher
        end
    end
    return true
end)

RegisterNetEvent('blaze_stretcher:server:register', function(netId, ambNet)
    local src = source
    if not canUse(src) or type(netId) ~= 'number' then return end

    CreateThread(function()
        local ent, untilTime = nil, GetGameTimer() + 3000
        repeat
            ent = getGurney(netId)
            if not ent then Wait(50) end
        until ent or GetGameTimer() > untilTime
        if not ent then return end

        if SetEntityOrphanMode then SetEntityOrphanMode(ent, 2) end -- keep it if the spawner leaves
        stretchers[netId] = { owner = src, lastActive = os.time(), amb = ambNet }
        Entity(ent).state:set('blazeStretcher', true, true)

        local amb = ambNet and getEntity(ambNet)
        if amb then Entity(amb).state:set('stretcherNet', netId, true) end
    end)
end)

RegisterNetEvent('blaze_stretcher:server:store', function(gurneyNet)
    local src = source
    if not canUse(src) then return Notify(src, Text.not_medic, 'error') end
    local g = getGurney(gurneyNet)
    if not g then return end
    if distTo(src, g) > 6.0 then return Notify(src, Text.too_far, 'error') end
    if occupied(g) then return Notify(src, Text.occupied, 'error') end
    if Entity(g).state.loadedIn then return end

    DeleteEntity(g)
    stretchers[gurneyNet] = nil
end)

---------------------------------------------------------------------
-- Patients
---------------------------------------------------------------------
RegisterNetEvent('blaze_stretcher:server:place', function(target, gurneyNet)
    local src = source
    if not Bridge.IsMedic(src) then return Notify(src, Text.not_medic, 'error') end

    target = tonumber(target)
    if not target or target == src or not GetPlayerName(target) then return end

    local g = getGurney(gurneyNet)
    if not g or Entity(g).state.loadedIn then return end

    local tped = GetPlayerPed(target)
    if distTo(src, tped) > 5.0 or #(GetEntityCoords(tped) - GetEntityCoords(g)) > Config.PlaceDistance + 2.0 then
        return Notify(src, Text.too_far, 'error')
    end
    if getPatient(g) or GetPedInVehicleSeat(g, Config.PatientSeat) ~= 0 then return Notify(src, Text.seat_taken, 'error') end
    if not Config.AllowConscious and not Medical.IsDowned(target) then
        return Notify(src, Text.not_downed, 'error')
    end

    TriggerClientEvent('blaze_stretcher:client:enterGurney', target, gurneyNet)
    Notify(src, Text.placed, 'success')
    touch(gurneyNet)
end)

RegisterNetEvent('blaze_stretcher:server:remove', function(gurneyNet)
    local src = source
    if not Bridge.IsMedic(src) then return Notify(src, Text.not_medic, 'error') end
    local g = getGurney(gurneyNet)
    if not g or Entity(g).state.loadedIn then return end
    if distTo(src, g) > 5.0 then return Notify(src, Text.too_far, 'error') end

    local patient = getPatient(g)
    if patient then TriggerClientEvent('blaze_stretcher:client:leaveGurney', patient) end
    Entity(g).state:set('patient', nil, true)
    touch(gurneyNet)
end)

RegisterNetEvent('blaze_stretcher:server:setPusher', function(gurneyNet, pushing)
    local src = source
    local g = getGurney(gurneyNet)
    if not g then return end
    local st = Entity(g).state

    if pushing then
        if not Bridge.IsMedic(src) then return end
        st:set('pusher', src, true)
    elseif st.pusher == src then
        st:set('pusher', nil, true)
    end
    touch(gurneyNet)
end)

-- Sent by the patient's own client when they get on/off a gurney
RegisterNetEvent('blaze_stretcher:server:patientState', function(gurneyNet, on)
    local src = source
    local g = getGurney(gurneyNet)
    if not g then return end
    local st = Entity(g).state

    if on then
        if distTo(src, g) > 5.0 then return end
        if st.patient and st.patient ~= src and GetPlayerName(st.patient) then return end
        st:set('patient', src, true)
    elseif st.patient == src then
        st:set('patient', nil, true)
    end
    touch(gurneyNet)
end)

---------------------------------------------------------------------
-- Loading / unloading
---------------------------------------------------------------------
RegisterNetEvent('blaze_stretcher:server:load', function(gurneyNet, ambNet)
    local src = source
    if not Bridge.IsMedic(src) then return Notify(src, Text.not_medic, 'error') end

    local g, amb = getGurney(gurneyNet), getEntity(ambNet)
    if not g or not amb then return end

    local data = ambData(amb)
    if not data then return Notify(src, Text.no_position, 'error') end
    if distTo(src, amb) > 10.0 or #(GetEntityCoords(g) - GetEntityCoords(amb)) > 10.0 then
        return Notify(src, Text.too_far, 'error')
    end

    local ast, gst = Entity(amb).state, Entity(g).state
    if ast.loadedStretcher and getGurney(ast.loadedStretcher) then return Notify(src, Text.already_loaded, 'error') end
    if gst.loadedIn then return end
    if GetPedInVehicleSeat(g, Config.ControlSeat) ~= 0 then return Notify(src, Text.step_off, 'error') end
    if gst.pusher and gst.pusher ~= src and GetPlayerName(gst.pusher) then return Notify(src, Text.step_off, 'error') end

    gst:set('pusher', nil, true)
    gst:set('loadedIn', ambNet, true)
    ast:set('loadedStretcher', gurneyNet, true)
    setDoors(amb, data, true)
    TriggerClientEvent('blaze_stretcher:client:attach', src, gurneyNet, ambNet)

    -- Optional: move the patient into a real seat for the ride
    if data.patientSeat then
        local patient = getPatient(g)
        if patient and GetPedInVehicleSeat(amb, data.patientSeat) == 0 then
            gst:set('transferred', patient, true)
            SetTimeout(Config.LoadDelay + 300, function()
                TriggerClientEvent('blaze_stretcher:client:moveToSeat', patient, ambNet, data.patientSeat)
            end)
        end
    end
    touch(gurneyNet)
end)

RegisterNetEvent('blaze_stretcher:server:attachFailed', function(gurneyNet, ambNet)
    local g, amb = getGurney(gurneyNet), getEntity(ambNet)
    if g and Entity(g).state.loadedIn == ambNet then
        Entity(g).state:set('loadedIn', nil, true)
        Entity(g).state:set('transferred', nil, true)
    end
    if amb and Entity(amb).state.loadedStretcher == gurneyNet then
        Entity(amb).state:set('loadedStretcher', nil, true)
    end
end)

RegisterNetEvent('blaze_stretcher:server:unload', function(ambNet)
    local src = source
    if not Bridge.IsMedic(src) then return Notify(src, Text.not_medic, 'error') end

    local amb = getEntity(ambNet)
    if not amb then return end
    if distTo(src, amb) > 10.0 then return Notify(src, Text.too_far, 'error') end

    local ast = Entity(amb).state
    local gurneyNet = ast.loadedStretcher
    ast:set('loadedStretcher', nil, true)

    local g = gurneyNet and getGurney(gurneyNet)
    if not g then return end

    local gst = Entity(g).state
    local transferred = gst.transferred
    gst:set('loadedIn', nil, true)
    gst:set('transferred', nil, true)

    setDoors(amb, ambData(amb), true)
    TriggerClientEvent('blaze_stretcher:client:detach', src, gurneyNet, ambNet)

    -- Patient who rode in a seat goes back onto the stretcher
    if transferred and GetPlayerName(transferred) and GetVehiclePedIsIn(GetPlayerPed(transferred), false) == amb then
        SetTimeout(Config.LoadDelay + 600, function()
            TriggerClientEvent('blaze_stretcher:client:enterGurney', transferred, gurneyNet)
        end)
    end
    touch(gurneyNet)
end)

---------------------------------------------------------------------
-- Positioning tool
---------------------------------------------------------------------
RegisterCommand(Config.Positioner.command, function(src)
    if src == 0 then return end
    if not Bridge.IsAdmin(src) then return Notify(src, Text.no_permission, 'error') end
    TriggerClientEvent('blaze_stretcher:client:positioner', src)
end, false)

RegisterNetEvent('blaze_stretcher:server:savePosition', function(key, data)
    local src = source
    if not Bridge.IsAdmin(src) then return end
    if type(key) ~= 'string' or not key:match('^%d+$') or type(data) ~= 'table' then return end

    local function num(v, limit)
        v = tonumber(v)
        if not v or v ~= v or math.abs(v) > limit then return nil end
        return v
    end

    local off = type(data.offset) == 'table' and data.offset or {}
    local rot = type(data.rotation) == 'table' and data.rotation or {}
    local entry = {
        label = type(data.label) == 'string' and data.label:sub(1, 48) or key,
        offset = { x = num(off.x, 15), y = num(off.y, 15), z = num(off.z, 15) },
        rotation = { x = num(rot.x, 360) or 0.0, y = num(rot.y, 360) or 0.0, z = num(rot.z, 360) or 0.0 },
        doors = {},
        unloadDistance = num(data.unloadDistance, 6) or Config.DefaultAmbulance.unloadDistance,
    }
    if not (entry.offset.x and entry.offset.y and entry.offset.z) then return end

    local seat = num(data.patientSeat, 15)
    entry.patientSeat = seat and math.floor(seat) or false

    if type(data.doors) == 'table' then
        for _, d in ipairs(data.doors) do
            d = tonumber(d)
            if d and d >= 0 and d <= 7 then entry.doors[#entry.doors + 1] = math.floor(d) end
        end
    end
    if #entry.doors == 0 then entry.doors = Config.DefaultAmbulance.doors end

    positions[key] = entry
    savePositions()
    Notify(src, Text.saved:format(entry.label), 'success')
end)

---------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------
if Config.Commands.spawn then
    RegisterCommand(Config.Commands.spawn, function(src)
        if src == 0 then return end
        if not canUse(src) then return Notify(src, Text.not_medic, 'error') end
        TriggerClientEvent('blaze_stretcher:client:spawnInFront', src)
    end, false)
end

if Config.Commands.delete then
    RegisterCommand(Config.Commands.delete, function(src)
        if src == 0 then return end
        if not canUse(src) then return Notify(src, Text.not_medic, 'error') end
        TriggerClientEvent('blaze_stretcher:client:deleteNearest', src)
    end, false)
end

---------------------------------------------------------------------
-- Cleanup
---------------------------------------------------------------------
AddEventHandler('playerDropped', function()
    local src = source
    for netId in pairs(stretchers) do
        local g = getGurney(netId)
        if g then
            local st = Entity(g).state
            if st.pusher == src then st:set('pusher', nil, true) end
            if st.patient == src then st:set('patient', nil, true) end
        end
    end
end)

local function playerNear(ent, radius)
    local coords = GetEntityCoords(ent)
    for _, id in ipairs(GetPlayers()) do
        if #(GetEntityCoords(GetPlayerPed(id)) - coords) <= radius then return true end
    end
    return false
end

CreateThread(function()
    while true do
        Wait(30000)
        local now = os.time()

        for netId, info in pairs(stretchers) do
            local g = getGurney(netId)
            if not g then
                stretchers[netId] = nil
            else
                local st = Entity(g).state
                if st.loadedIn then
                    if getEntity(st.loadedIn) then
                        info.lastActive = now
                    else
                        -- Ambulance was stored/deleted with the stretcher inside
                        st:set('loadedIn', nil, true)
                        st:set('transferred', nil, true)
                        if not occupied(g) then
                            DeleteEntity(g)
                            stretchers[netId] = nil
                        end
                    end
                elseif occupied(g) or st.pusher or playerNear(g, 30.0) then
                    info.lastActive = now
                elseif Config.Cleanup.enabled and now - info.lastActive > Config.Cleanup.minutes * 60 then
                    DeleteEntity(g)
                    stretchers[netId] = nil
                end
            end
        end
    end
end)
