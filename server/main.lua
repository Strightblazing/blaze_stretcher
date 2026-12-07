local RES = GetCurrentResourceName()
local positions = {}
local stretchers = {} -- [netId] = { owner, lastActive, amb }
local pendingMove = {} -- [gurneyNet] = { target, medic, ambNet, kind, at }
local bedCooldown = {} -- [gurneyNet] = time the next bed change is allowed
local misses = {}      -- [gurneyNet] = self-heal misses in a row

-- Debug line to the server console and to these players' F8
local function DbgTo(players, fmt, ...)
    local msg = Dbg(fmt, ...)
    if not msg then return end
    local sent = {}
    for _, id in pairs(players) do
        if id and id > 0 and not sent[id] then
            sent[id] = true
            TriggerClientEvent('blaze_stretcher:client:debug', id, msg)
        end
    end
end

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

local doorTokens = {} -- [ambulance entity] = latest door change, so an old auto-close can't shut the doors mid-load

local function setDoors(amb, data, open)
    local doors = (data and data.doors) or Config.DefaultAmbulance.doors
    local token = (doorTokens[amb] or 0) + 1
    doorTokens[amb] = token
    Entity(amb).state:set('stretcherDoors', { open = open, doors = doors, t = GetGameTimer() }, true)

    if open and Config.AutoCloseDoors then
        SetTimeout(Config.LoadDelay + Config.DoorCloseDelay, function()
            if doorTokens[amb] ~= token then return end
            doorTokens[amb] = nil
            if DoesEntityExist(amb) then
                Entity(amb).state:set('stretcherDoors', { open = false, doors = doors, t = GetGameTimer() }, true)
            end
        end)
    end
end

-- Clear an ambulance state bag that still points at this gurney (net ids get reused after a delete)
local function clearAmbRef(ambNet, key, gurneyNet)
    local amb = ambNet and getEntity(ambNet)
    if amb and Entity(amb).state[key] == gurneyNet then
        Entity(amb).state:set(key, nil, true)
    end
end

local function removeGurney(netId, g)
    local info = stretchers[netId]
    g = g or getGurney(netId)
    if g then
        clearAmbRef(Entity(g).state.loadedIn, 'loadedStretcher', netId)
        DeleteEntity(g)
    end
    if info then clearAmbRef(info.amb, 'stretcherNet', netId) end
    stretchers[netId] = nil
    pendingMove[netId], bedCooldown[netId], misses[netId] = nil, nil, nil
end

local function registerGurney(netId, ent, owner, ambNet)
    if SetEntityOrphanMode then SetEntityOrphanMode(ent, 2) end -- keep it if the spawner leaves
    Entity(ent).state:set('blazeStretcher', true, true)

    local amb = ambNet and getEntity(ambNet)
    if amb and #(GetEntityCoords(amb) - GetEntityCoords(ent)) > 15.0 then amb = nil end
    stretchers[netId] = { owner = owner, lastActive = os.time(), amb = amb and ambNet or nil }
    if amb then Entity(amb).state:set('stretcherNet', netId, true) end
end

-- Rebuild the list after a resource restart so old stretchers still get cleaned up
CreateThread(function()
    for _, veh in ipairs(GetAllVehicles()) do
        if ModelKey(GetEntityModel(veh)) == GurneyKey and Entity(veh).state.blazeStretcher then
            stretchers[NetworkGetNetworkIdFromEntity(veh)] = { lastActive = os.time() }
        end
    end
end)

---------------------------------------------------------------------
-- Spawning / storing
---------------------------------------------------------------------
-- Shared by both spawn paths (client-created and server-created)
local function checkSpawn(src, ambNet)
    if not canUse(src) then return false, Text.not_medic end

    local count = 0
    for netId, info in pairs(stretchers) do
        if info.owner == src and getGurney(netId) then count = count + 1 end
    end
    if count >= Config.MaxStretchersPerPlayer then return false, Text.limit end

    if ambNet then
        if not Config.SpawnFromAmbulance then return false, Text.no_permission end
        local amb = getEntity(ambNet)
        if not amb then return false, Text.no_vehicle end
        if distTo(src, amb) > 10.0 then return false, Text.too_far end
        if not ambData(amb) then return false, Text.no_position end
        local st = Entity(amb).state
        if (st.stretcherNet and getGurney(st.stretcherNet)) or (st.loadedStretcher and getGurney(st.loadedStretcher)) then
            return false, Text.has_stretcher
        end
    end
    return true
end

-- Client-side spawn path
lib.callback.register('blaze_stretcher:canSpawn', function(src, ambNet)
    if Config.SpawnOnServer then return false end
    return checkSpawn(src, ambNet)
end)

RegisterNetEvent('blaze_stretcher:server:register', function(netId, ambNet)
    local src = source
    if Config.SpawnOnServer or not canUse(src) or type(netId) ~= 'number' or stretchers[netId] then return end

    CreateThread(function()
        local ent, untilTime = nil, GetGameTimer() + 3000
        repeat
            ent = getGurney(netId)
            if not ent then Wait(50) end
        until ent or GetGameTimer() > untilTime
        if not ent or distTo(src, ent) > 15.0 then return end
        registerGurney(netId, ent, src, ambNet)
    end)
end)

-- Server-side spawn path (Config.SpawnOnServer): still works when sv_entityLockdown blocks client entities
lib.callback.register('blaze_stretcher:spawn', function(src, coords, heading, ambNet)
    if not Config.SpawnOnServer then return false end
    local ok, err = checkSpawn(src, ambNet)
    if not ok then return false, err end

    local x, y, z = tonumber(coords and coords.x), tonumber(coords and coords.y), tonumber(coords and coords.z)
    if not (x and y and z) then return false end
    if #(GetEntityCoords(GetPlayerPed(src)) - vec3(x, y, z)) > 12.0 then return false, Text.too_far end

    local ent = CreateVehicleServerSetter(Config.GurneyModel, Config.GurneyVehicleType, x, y, z, tonumber(heading) or 0.0)
    local untilTime = GetGameTimer() + 3000
    while (not ent or ent == 0 or not DoesEntityExist(ent)) and GetGameTimer() < untilTime do Wait(0) end
    if not ent or ent == 0 or not DoesEntityExist(ent) then return false, Text.model_missing end

    local netId = NetworkGetNetworkIdFromEntity(ent)
    registerGurney(netId, ent, src, ambNet)
    return netId
end)

RegisterNetEvent('blaze_stretcher:server:store', function(gurneyNet)
    local src = source
    if not canUse(src) then return Notify(src, Text.not_medic, 'error') end
    local g = getGurney(gurneyNet)
    if not g then return end
    if distTo(src, g) > 6.0 then return Notify(src, Text.too_far, 'error') end
    if occupied(g) then return Notify(src, Text.occupied, 'error') end
    if Entity(g).state.loadedIn then return end

    removeGurney(gurneyNet, g)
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
    if Player(target).state.onStretcher then return Notify(src, Text.seat_taken, 'error') end
    if not Config.AllowConscious and not Medical.IsDowned(target) then
        return Notify(src, Text.not_downed, 'error')
    end

    TriggerClientEvent('blaze_stretcher:client:enterGurney', target, gurneyNet)
    Entity(g).state:set('stretcherBed', (function()
        local bed = {}
        for k, v in pairs(Entity(g).state.stretcherBed or {}) do bed[k] = v end
        bed.lie = Config.Bed.placedLieDown and true or false
        return bed
    end)(), true)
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
        if not Bridge.IsMedic(src) or distTo(src, g) > 6.0 then return end
        if st.pusher and st.pusher ~= src and GetPlayerName(st.pusher) then return end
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

    Dbg('patientState from %s: gurney %s on %s (was patient %s)', src, gurneyNet, tostring(on), tostring(st.patient))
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
-- Bed controls (height, backrest, handle, patient pose)
---------------------------------------------------------------------
local BED_KEYS = { high = true, backrest = true, handle = true, lie = true }

local function setBed(g, key, value)
    local st = Entity(g).state
    local bed = {}
    for k, v in pairs(st.stretcherBed or {}) do bed[k] = v end
    bed[key] = value
    st:set('stretcherBed', bed, true)
end

RegisterNetEvent('blaze_stretcher:server:setBed', function(gurneyNet, key, value)
    local src = source
    if not BED_KEYS[key] or type(value) ~= 'boolean' then return end
    local g = getGurney(gurneyNet)
    if not g then return end
    local st = Entity(g).state

    local onIt = st.patient == src or GetPedInVehicleSeat(g, Config.PatientSeat) == GetPlayerPed(src)
    local medic = Bridge.IsMedic(src) and distTo(src, g) <= 5.0
    if not onIt and not medic then return end
    if key == 'handle' and not medic then return end
    if key == 'high' and st.loadedIn then return end -- would clip through the ambulance

    local now = GetGameTimer()
    if (bedCooldown[gurneyNet] or 0) > now then return end
    bedCooldown[gurneyNet] = now + math.max(0, (Config.Bed.cooldown or 800) - 150)

    setBed(g, key, value)
    Dbg('setBed by %s: gurney %s %s = %s', src, gurneyNet, key, tostring(value))
    touch(gurneyNet)
end)

---------------------------------------------------------------------
-- Loading / unloading
---------------------------------------------------------------------
-- Only the player whose game owns the gurney can move it, and GTA won't hand over
-- control of a vehicle another player sits in (the patient). So the owner does it.
local function moverFor(g, fallback)
    local owner = NetworkGetEntityOwner(g)
    if owner and owner > 0 and GetPlayerName(owner) then return owner end
    return fallback
end

local function startMove(kind, g, gurneyNet, ambNet, medic)
    local target = moverFor(g, medic)
    DbgTo({ medic, target }, '%s: gurney %s amb %s | asked by %s, owner %s -> sent to %s | patient %s, pusher %s, attached %s',
        kind, gurneyNet, ambNet, medic, NetworkGetEntityOwner(g), target, tostring(Entity(g).state.patient),
        tostring(Entity(g).state.pusher), tostring(GetEntityAttachedTo and GetEntityAttachedTo(g) or '?'))
    pendingMove[gurneyNet] = { target = target, medic = medic, ambNet = ambNet, kind = kind, at = GetGameTimer() }
    TriggerClientEvent('blaze_stretcher:client:' .. kind, target, gurneyNet, ambNet)
end

RegisterNetEvent('blaze_stretcher:server:moveDone', function(gurneyNet, kind)
    local p = pendingMove[gurneyNet]
    if not p or p.target ~= source or p.kind ~= kind then
        return Dbg('moveDone ignored: gurney %s kind %s from %s (pending %s)', gurneyNet, kind, source, p and p.target or 'none')
    end
    pendingMove[gurneyNet] = nil
    DbgTo({ p.medic, source }, '%s done by %s (gurney %s)', kind, source, gurneyNet)
    Notify(p.medic, kind == 'attach' and Text.loaded or Text.unloaded, 'success')
end)
RegisterNetEvent('blaze_stretcher:server:load', function(gurneyNet, ambNet)
    local src = source
    DbgTo({ src }, 'load request from %s: gurney %s amb %s', src, tostring(gurneyNet), tostring(ambNet))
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
    -- Fold it down first: it lowers while the doors open (Config.LoadDelay), then goes in
    if Config.Bed.height.enabled and Config.Bed.height.lowerOnLoad then setBed(g, 'high', false) end
    gst:set('loadedIn', ambNet, true)
    ast:set('loadedStretcher', gurneyNet, true)
    setDoors(amb, data, true)
    startMove('attach', g, gurneyNet, ambNet, src)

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

-- The load didn't happen: it isn't in the ambulance, so clear the loaded state
local function rollbackAttach(gurneyNet, ambNet)
    local g, amb = getGurney(gurneyNet), getEntity(ambNet)
    if g and Entity(g).state.loadedIn == ambNet then
        Entity(g).state:set('loadedIn', nil, true)
        Entity(g).state:set('transferred', nil, true)
    end
    if amb and Entity(amb).state.loadedStretcher == gurneyNet then
        Entity(amb).state:set('loadedStretcher', nil, true)
    end
end

-- The unload didn't happen: it's still inside, so put the loaded state back
local function rollbackDetach(gurneyNet, ambNet)
    local g, amb = getGurney(gurneyNet), getEntity(ambNet)
    if g and amb and not Entity(g).state.loadedIn then
        Entity(g).state:set('loadedIn', ambNet, true)
        Entity(amb).state:set('loadedStretcher', gurneyNet, true)
    end
end

RegisterNetEvent('blaze_stretcher:server:attachFailed', function(gurneyNet, ambNet)
    local p = pendingMove[gurneyNet]
    if not p or p.target ~= source or p.kind ~= 'attach' then return end
    pendingMove[gurneyNet] = nil
    DbgTo({ p.medic, source }, 'attach FAILED on %s (gurney %s): state rolled back', source, gurneyNet)
    Notify(p.medic, Text.control_failed, 'error')
    rollbackAttach(gurneyNet, p.ambNet)
end)

RegisterNetEvent('blaze_stretcher:server:detachFailed', function(gurneyNet, ambNet)
    local p = pendingMove[gurneyNet]
    if not p or p.target ~= source or p.kind ~= 'detach' then return end
    pendingMove[gurneyNet] = nil
    DbgTo({ p.medic, source }, 'detach FAILED on %s (gurney %s): marked loaded again', source, gurneyNet)
    Notify(p.medic, Text.control_failed, 'error')
    rollbackDetach(gurneyNet, p.ambNet)
end)

-- A move nobody answered (the mover left, or the message was lost): look at where the
-- gurney really is. Attached to the ambulance = loaded; anything else = not loaded.
local function settleMove(gurneyNet, why)
    local p = pendingMove[gurneyNet]
    if not p then return end
    pendingMove[gurneyNet] = nil
    local g, amb = getGurney(gurneyNet), getEntity(p.ambNet)
    local inside = g and amb and GetEntityAttachedTo and GetEntityAttachedTo(g) == amb
    if p.kind == 'attach' then
        if inside then
            Notify(p.medic, Text.loaded, 'success')
        else
            rollbackAttach(gurneyNet, p.ambNet)
            Notify(p.medic, Text.control_failed, 'error')
        end
    else
        if inside then
            rollbackDetach(gurneyNet, p.ambNet)
            Notify(p.medic, Text.control_failed, 'error')
        else
            Notify(p.medic, Text.unloaded, 'success')
        end
    end
    DbgTo({ p.medic }, '%s by %s not confirmed (%s): gurney %s inside amb %s -> %s', p.kind, p.target, why,
        gurneyNet, tostring(inside), (p.kind == 'attach') == (inside and true or false) and 'kept' or 'rolled back')
end

CreateThread(function()
    local limit = 5000 + (Config.LoadDelay or 600)
    while true do
        Wait(1000)
        local now = GetGameTimer()
        for gurneyNet, p in pairs(pendingMove) do
            if now - p.at > limit then settleMove(gurneyNet, 'timed out') end
        end
    end
end)

RegisterNetEvent('blaze_stretcher:server:unload', function(ambNet)
    local src = source
    DbgTo({ src }, 'unload request from %s: amb %s (loadedStretcher %s)', src, tostring(ambNet),
        tostring(ambNet and getEntity(ambNet) and Entity(getEntity(ambNet)).state.loadedStretcher))
    if not Bridge.IsMedic(src) then return Notify(src, Text.not_medic, 'error') end

    local amb = getEntity(ambNet)
    if not amb then return end
    if distTo(src, amb) > 10.0 then return Notify(src, Text.too_far, 'error') end

    local ast = Entity(amb).state
    local gurneyNet = ast.loadedStretcher
    if not gurneyNet then return end
    ast:set('loadedStretcher', nil, true)

    local g = getGurney(gurneyNet)
    if not g or Entity(g).state.loadedIn ~= ambNet then return end

    local gst = Entity(g).state
    local transferred = gst.transferred
    gst:set('loadedIn', nil, true)
    gst:set('transferred', nil, true)

    setDoors(amb, ambData(amb), true)
    startMove('detach', g, gurneyNet, ambNet, src)

    -- Stand it back up once it's out
    if Config.Bed.height.enabled and Config.Bed.height.raiseOnUnload then
        SetTimeout(Config.LoadDelay + 400, function()
            local gg = getGurney(gurneyNet)
            if gg and not Entity(gg).state.loadedIn then setBed(gg, 'high', true) end
        end)
    end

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
    for gurneyNet, p in pairs(pendingMove) do
        if p.target == src then settleMove(gurneyNet, 'mover left') end
    end
    for netId, info in pairs(stretchers) do
        if info.owner == src then info.owner = nil end -- a new player could get this id
        local g = getGurney(netId)
        if g then
            local st = Entity(g).state
            if st.pusher == src then st:set('pusher', nil, true) end
            if st.patient == src then st:set('patient', nil, true) end
        end
    end
end)

-- Self-heal: any medical script (Wasabi, Blaze Medical, qb, ...) may pull a patient off or out
-- without telling us, or a "got off" message may be lost. Every few seconds, check that the
-- patient each stretcher has on record is really on it (seated, lying on top, or riding in the
-- ambulance seat). Two misses in a row clear it, so a seat warp in progress isn't cut short.
CreateThread(function()
    while true do
        Wait(3000)
        for netId in pairs(stretchers) do
            local g = getGurney(netId)
            local st = g and Entity(g).state
            local p = st and st.patient
            if p then
                local ped = GetPlayerName(p) and GetPlayerPed(p) or 0
                local onIt = ped ~= 0 and (
                    GetPedInVehicleSeat(g, Config.PatientSeat) == ped
                    or GetEntityAttachedTo(ped) == g
                    or (st.transferred == p and st.loadedIn and GetVehiclePedIsIn(ped, false) == getEntity(st.loadedIn)))
                if onIt then
                    misses[netId] = nil
                else
                    misses[netId] = (misses[netId] or 0) + 1
                    if misses[netId] >= 2 then
                        misses[netId] = nil
                        st:set('patient', nil, true)
                        if st.transferred == p then st:set('transferred', nil, true) end
                        if GetPlayerName(p) then Player(p).state:set('onStretcher', false, true) end
                        Dbg('self-heal: patient %s is no longer on gurney %s, cleared', p, netId)
                    end
                end
            else
                misses[netId] = nil
            end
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
                removeGurney(netId) -- deleted by something else: drop stale ambulance refs too
            else
                local st = Entity(g).state
                if st.loadedIn then
                    if getEntity(st.loadedIn) then
                        info.lastActive = now
                    else
                        -- Ambulance was stored/deleted with the stretcher inside
                        st:set('loadedIn', nil, true)
                        st:set('transferred', nil, true)
                        if not occupied(g) then removeGurney(netId, g) end
                    end
                elseif occupied(g) or st.pusher or playerNear(g, 30.0) then
                    info.lastActive = now
                elseif Config.Cleanup.enabled and now - info.lastActive > Config.Cleanup.minutes * 60 then
                    removeGurney(netId, g)
                end
            end
        end
    end
end)
