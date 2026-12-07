local function medic() return Bridge.IsMedic() and not Stretcher.editing end
local dist = Config.InteractDistance

-- Players: place on stretcher
exports.ox_target:addGlobalPlayer({
    {
        name = 'blaze_stretcher_place',
        icon = 'fas fa-bed-pulse',
        label = Text.place,
        distance = dist,
        canInteract = function(entity)
            if not medic() or IsPedInAnyVehicle(entity, false) then return false end
            if not Config.AllowConscious then
                local id = GetPlayerServerId(NetworkGetPlayerIndexFromPed(entity))
                if not Medical.IsDowned(id) then return false end
            end
            return Stretcher.FreeGurneyNear(GetEntityCoords(entity)) ~= nil
        end,
        onSelect = function(data)
            local g = Stretcher.FreeGurneyNear(GetEntityCoords(data.entity))
            if not g then return Notify(Text.no_gurney, 'error') end
            local target = GetPlayerServerId(NetworkGetPlayerIndexFromPed(data.entity))
            TriggerServerEvent('blaze_stretcher:server:place', target, VehToNet(g))
        end,
    },
})

local function canSelfBoard(entity)
    return Config.AllowSelfBoard and not Stretcher.editing and not Stretcher.pushing
        and not LocalPlayer.state.onStretcher
        and not Stretcher.IsLoaded(entity)
        and not Stretcher.HasPatient(entity)
end

-- Get on yourself, then tell the server whether you're lying or sitting
local function selfBoard(g, lie)
    SetPedIntoVehicle(PlayerPedId(), g, Config.PatientSeat)
    CreateThread(function()
        Wait(700) -- give the seat time to sync so the server sees us on it
        if GetVehiclePedIsIn(PlayerPedId(), false) == g then
            TriggerServerEvent('blaze_stretcher:server:setBed', VehToNet(g), 'lie', lie)
        end
    end)
end

-- The gurney itself
exports.ox_target:addModel(Config.GurneyModel, {
    {
        name = 'blaze_stretcher_push',
        icon = 'fas fa-hand',
        label = Text.push,
        distance = dist,
        canInteract = function(entity)
            if not medic() or Stretcher.pushing or Stretcher.IsLoaded(entity) then return false end
            if Config.PushMode == 'drive' then return IsVehicleSeatFree(entity, Config.ControlSeat) end
            return not IsEntityAttached(entity)
        end,
        onSelect = function(data) Stretcher.StartPush(data.entity) end,
    },
    {
        name = 'blaze_stretcher_release',
        icon = 'fas fa-hand-point-down',
        label = Text.release,
        distance = dist,
        canInteract = function(entity) return Stretcher.pushing == entity end,
        onSelect = function() Stretcher.StopPush() end,
    },
    {
        name = 'blaze_stretcher_remove',
        icon = 'fas fa-person-walking-arrow-right',
        label = Text.remove,
        distance = dist,
        canInteract = function(entity)
            return medic() and not Stretcher.IsLoaded(entity) and Stretcher.HasPatient(entity)
        end,
        onSelect = function(data)
            TriggerServerEvent('blaze_stretcher:server:remove', VehToNet(data.entity))
        end,
    },
    {
        name = 'blaze_stretcher_load_here',
        icon = 'fas fa-truck-medical',
        label = Text.load,
        distance = dist,
        canInteract = function(entity)
            return medic() and not Stretcher.IsLoaded(entity) and Stretcher.AmbulanceFor(entity) ~= nil
        end,
        onSelect = function(data)
            local amb = Stretcher.AmbulanceFor(data.entity)
            if not amb then return Notify(Text.no_ambulance, 'error') end
            if Stretcher.pushing == data.entity then Stretcher.StopPush() end
            TriggerServerEvent('blaze_stretcher:server:load', VehToNet(data.entity), VehToNet(amb))
        end,
    },
    {
        name = 'blaze_stretcher_sit_on',
        icon = 'fas fa-chair',
        label = Text.sit_on,
        distance = dist,
        canInteract = function(entity) return canSelfBoard(entity) end,
        onSelect = function(data) selfBoard(data.entity, false) end,
    },
    {
        name = 'blaze_stretcher_lie_on',
        icon = 'fas fa-bed',
        label = Text.lie_on,
        distance = dist,
        canInteract = function(entity) return canSelfBoard(entity) end,
        onSelect = function(data) selfBoard(data.entity, true) end,
    },
    {
        name = 'blaze_stretcher_patient_lie',
        icon = 'fas fa-bed',
        label = Text.patient_lie,
        distance = dist,
        canInteract = function(entity)
            return medic() and not IsVehicleSeatFree(entity, Config.PatientSeat) and not Stretcher.Bed(entity).lie
        end,
        onSelect = function(data) Stretcher.SetBed(data.entity, 'lie', true) end,
    },
    {
        name = 'blaze_stretcher_patient_sit',
        icon = 'fas fa-chair',
        label = Text.patient_sit,
        distance = dist,
        canInteract = function(entity)
            return medic() and not IsVehicleSeatFree(entity, Config.PatientSeat) and Stretcher.Bed(entity).lie == true
        end,
        onSelect = function(data) Stretcher.SetBed(data.entity, 'lie', false) end,
    },
    {
        name = 'blaze_stretcher_raise',
        icon = 'fas fa-arrow-up',
        label = Text.bed_raise,
        distance = dist,
        canInteract = function(entity)
            return Config.Bed.height.enabled and medic() and not Stretcher.IsLoaded(entity) and not Stretcher.IsHigh(entity)
        end,
        onSelect = function(data) Stretcher.SetBed(data.entity, 'high', true) end,
    },
    {
        name = 'blaze_stretcher_lower',
        icon = 'fas fa-arrow-down',
        label = Text.bed_lower,
        distance = dist,
        canInteract = function(entity)
            return Config.Bed.height.enabled and medic() and not Stretcher.IsLoaded(entity) and Stretcher.IsHigh(entity)
        end,
        onSelect = function(data) Stretcher.SetBed(data.entity, 'high', false) end,
    },
    {
        name = 'blaze_stretcher_back_up',
        icon = 'fas fa-couch',
        label = Text.back_up,
        distance = dist,
        canInteract = function(entity)
            return Config.Bed.backrest.enabled and medic() and not Stretcher.Bed(entity).backrest
        end,
        onSelect = function(data) Stretcher.SetBed(data.entity, 'backrest', true) end,
    },
    {
        name = 'blaze_stretcher_back_down',
        icon = 'fas fa-bed',
        label = Text.back_down,
        distance = dist,
        canInteract = function(entity)
            return Config.Bed.backrest.enabled and medic() and Stretcher.Bed(entity).backrest == true
        end,
        onSelect = function(data) Stretcher.SetBed(data.entity, 'backrest', false) end,
    },
    {
        name = 'blaze_stretcher_handle_out',
        icon = 'fas fa-grip-lines',
        label = Text.handle_out,
        distance = dist,
        canInteract = function(entity)
            return Config.Bed.handle.enabled and medic() and not Stretcher.HandleOut(entity)
                and Stretcher.HandleModType(entity) ~= nil
        end,
        onSelect = function(data) Stretcher.SetBed(data.entity, 'handle', true) end,
    },
    {
        name = 'blaze_stretcher_handle_in',
        icon = 'fas fa-grip-lines',
        label = Text.handle_in,
        distance = dist,
        canInteract = function(entity)
            return Config.Bed.handle.enabled and medic() and Stretcher.HandleOut(entity)
                and Stretcher.HandleModType(entity) ~= nil
        end,
        onSelect = function(data) Stretcher.SetBed(data.entity, 'handle', false) end,
    },
    {
        name = 'blaze_stretcher_store',
        icon = 'fas fa-box-archive',
        label = Text.store,
        distance = dist,
        canInteract = function(entity)
            return medic() and not Stretcher.IsLoaded(entity) and not IsEntityAttached(entity)
                and not Stretcher.HasPatient(entity)
                and IsVehicleSeatFree(entity, Config.ControlSeat)
        end,
        onSelect = function(data)
            TriggerServerEvent('blaze_stretcher:server:store', VehToNet(data.entity))
        end,
    },
})

-- Ambulances (any vehicle with a saved stretcher position)
exports.ox_target:addGlobalVehicle({
    {
        name = 'blaze_stretcher_load',
        icon = 'fas fa-truck-medical',
        label = Text.load,
        distance = 4.0,
        canInteract = function(entity)
            return medic() and Stretcher.GetAmbulanceData(entity) ~= nil
                and Stretcher.NearRear(entity)
                and not Stretcher.HasLoaded(entity)
                and Stretcher.LoadableGurney(entity) ~= nil
        end,
        onSelect = function(data)
            local g = Stretcher.LoadableGurney(data.entity)
            if not g then return Notify(Text.no_gurney, 'error') end
            if Stretcher.pushing == g then Stretcher.StopPush() end
            TriggerServerEvent('blaze_stretcher:server:load', VehToNet(g), VehToNet(data.entity))
        end,
    },
    {
        name = 'blaze_stretcher_unload',
        icon = 'fas fa-arrow-right-from-bracket',
        label = Text.unload,
        distance = 4.0,
        canInteract = function(entity)
            return medic() and Stretcher.GetAmbulanceData(entity) ~= nil
                and Stretcher.NearRear(entity)
                and Entity(entity).state.loadedStretcher ~= nil
        end,
        onSelect = function(data)
            TriggerServerEvent('blaze_stretcher:server:unload', VehToNet(data.entity))
        end,
    },
    {
        name = 'blaze_stretcher_get',
        icon = 'fas fa-plus',
        label = Text.get,
        distance = 4.0,
        canInteract = function(entity)
            if not Config.SpawnFromAmbulance or not medic() then return false end
            if not Stretcher.GetAmbulanceData(entity) or not Stretcher.NearRear(entity) then return false end
            if Stretcher.HasLoaded(entity) then return false end
            return not Stretcher.NetIsGurney(Entity(entity).state.stretcherNet)
        end,
        onSelect = function(data) Stretcher.GetFromAmbulance(data.entity) end,
    },
})
