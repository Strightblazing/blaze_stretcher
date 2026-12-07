-- /stretcherdebug : shows what the script sees about you and the nearest gurney (also printed in F8)
RegisterCommand('stretcherdebug', function()
    local lines = {}
    local function add(fmt, ...) lines[#lines + 1] = fmt:format(...) end

    local job = Bridge.GetJob and Bridge.GetJob()
    add('Framework: %s', Bridge.framework)
    if job then
        local grade = type(job.grade) == 'table' and job.grade.level or job.grade
        add('Job: %s, grade %s, onduty %s', tostring(job.name), tostring(grade), tostring(job.onduty))
        add('Job in Config.Jobs: %s', tostring(Config.Jobs[job.name] ~= nil))
    else
        add('Job: none read from the framework')
    end
    add('IsMedic: %s', tostring(Bridge.IsMedic()))

    local g = Stretcher.ClosestGurney(GetEntityCoords(PlayerPedId()), 10.0)
    if not g then
        local veh = lib.getClosestVehicle(GetEntityCoords(PlayerPedId()), 5.0, true)
        add('No gurney within 10 m (closest vehicle model %s, gurney model %s)',
            veh and ModelKey(GetEntityModel(veh)) or 'none', GurneyKey)
    else
        local st = Entity(g).state
        add('Gurney found, model %s', ModelKey(GetEntityModel(g)))
        add('Seat %d free: %s, seat %d free: %s, passengers max: %d', Config.ControlSeat,
            tostring(IsVehicleSeatFree(g, Config.ControlSeat)), Config.PatientSeat,
            tostring(IsVehicleSeatFree(g, Config.PatientSeat)), GetVehicleMaxNumberOfPassengers(g))
        add('loadedIn %s, patient %s, pusher %s, attached %s', tostring(st.loadedIn), tostring(st.patient),
            tostring(st.pusher), tostring(IsEntityAttached(g)))
        add('HasPatient %s, PushMode %s', tostring(Stretcher.HasPatient(g)), Config.PushMode)
    end

    if g then
        add('Roof (height) state: %d  (0 up, 1 lowering, 2 down, 3 raising)', GetConvertibleRoofState(g))
        SetVehicleModKit(g, 0)
        for t = 0, 49 do
            local n = GetNumVehicleMods(g, t)
            if n > 0 then add('Mod type %d: %d option(s), current %d', t, n, GetVehicleMod(g, t)) end
        end
    end

    local text = table.concat(lines, '\n')
    print('[blaze_stretcher debug]\n' .. text)
    lib.notify({ title = 'Stretcher debug', description = text, type = 'inform', duration = 20000 })
end, false)

-- /stretchertest : try the ONX gurney's moving parts on the nearest gurney
--   /stretchertest roof          toggle the height (convertible-roof animation)
--   /stretchertest mod 32 0      set mod type 32 to option 0 (-1 removes it)
--   /stretchertest pose raised   play a gurney lying pose on yourself (raised | lower), optional clip name
--   /stretchertest stop          stop the test pose
-- Only while Config.Debug is on: it lets the player change any nearby gurney.
if Config.Debug then
RegisterCommand('stretchertest', function(_, args)
    local ped = PlayerPedId()
    local what = args[1]

    if what == 'pose' or what == 'stop' then
        if what == 'stop' then return ClearPedTasks(ped) end
        local dict = ('veh@gurney@%s@base'):format(args[2] == 'lower' and 'lower' or 'raised')
        local clip = args[3] or 'sit'
        if not DoesAnimDictExist(dict) then return print(('[blaze_stretcher] %s does not exist'):format(dict)) end
        lib.requestAnimDict(dict)
        TaskPlayAnim(ped, dict, clip, 8.0, 8.0, -1, 1, 0, false, false, false)
        Wait(200)
        local playing = IsEntityPlayingAnim(ped, dict, clip, 3)
        print(('[blaze_stretcher] %s / %s playing: %s'):format(dict, clip, tostring(playing)))
        return Notify(('%s / %s: %s'):format(dict, clip, playing and 'playing' or 'not found'), playing and 'success' or 'error')
    end

    local g = Stretcher.ClosestGurney(GetEntityCoords(ped), 6.0)
    if not g then return Notify(Text.no_gurney, 'error') end
    if not Stretcher.TakeControl(g) then return Notify(Text.control_failed, 'error') end

    if what == 'roof' then
        local state = GetConvertibleRoofState(g)
        if state == 0 then LowerConvertibleRoof(g, false) else RaiseConvertibleRoof(g, false) end
        Notify(('Roof state was %d, toggled'):format(state))
    elseif what == 'mod' then
        local t, i = tonumber(args[2]), tonumber(args[3])
        if not t or not i then return Notify('Use: /stretchertest mod <type> <option>', 'error') end
        SetVehicleModKit(g, 0)
        if i < 0 then RemoveVehicleMod(g, t) else SetVehicleMod(g, t, i, false) end
        Notify(('Mod type %d set to %d'):format(t, i))
    else
        Notify('Use: /stretchertest roof | mod <type> <option> | pose raised|lower [clip] | stop', 'error')
    end
end, false)
end
