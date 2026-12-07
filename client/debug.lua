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

    local text = table.concat(lines, '\n')
    print('[blaze_stretcher debug]\n' .. text)
    lib.notify({ title = 'Stretcher debug', description = text, type = 'inform', duration = 20000 })
end, false)
