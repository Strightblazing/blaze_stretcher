local anim = Config.Attach.anim
local BLOCKED = { 22, 23, 24, 25, 37, 44, 140, 141, 142, 257, 263 }

-- Side help box for the medic. hint(text) shows it, hint(false) hides it.
local hintShown = false
local function hint(text)
    if text == hintShown then return end
    hintShown = text
    if text then lib.showTextUI(text, { position = 'left-center', icon = 'hand' }) else lib.hideTextUI() end
end

function Stretcher.StopPush()
    local g = Stretcher.pushing
    if not g then return end
    Stretcher.pushing = nil
    hint(false)
    Dbg('push stop: gurney %s, have control %s', tostring(g), tostring(DoesEntityExist(g) and NetworkHasControlOfEntity(g)))

    if DoesEntityExist(g) then
        if IsEntityAttachedToEntity(g, cache.ped) then
            DetachEntity(g, true, true)
            SetVehicleOnGroundProperly(g)
        end
        TriggerServerEvent('blaze_stretcher:server:setPusher', VehToNet(g), false)
    end

    StopAnimTask(cache.ped, anim.dict, anim.clip, 2.0)
    RemoveAnimDict(anim.dict)
end

function Stretcher.StartPush(gurney)
    if Stretcher.pushing or Stretcher.IsLoaded(gurney) then return end

    -- Drive mode: step into the gurney's control node
    if Config.PushMode == 'drive' then
        if not IsVehicleSeatFree(gurney, Config.ControlSeat) then
            return Notify(Text.step_off, 'error')
        end
        SetPedIntoVehicle(cache.ped, gurney, Config.ControlSeat)
        return
    end

    -- Attach mode: walk with the gurney in front
    if IsEntityAttached(gurney) then return Notify(Text.step_off, 'error') end
    if not Stretcher.TakeControl(gurney) then return Notify(Text.control_failed, 'error') end

    lib.requestAnimDict(anim.dict)
    local o, r = Config.Attach.offset, Config.Attach.rotation
    AttachEntityToEntity(gurney, cache.ped, GetPedBoneIndex(cache.ped, 0),
        o.x, o.y, o.z, r.x, r.y, r.z, false, false, false, false, 2, true)

    Stretcher.pushing = gurney
    hint(Text.push_hint)
    Dbg('push start: gurney %s, attached to me %s', VehToNet(gurney), tostring(IsEntityAttachedToEntity(gurney, cache.ped)))
    TriggerServerEvent('blaze_stretcher:server:setPusher', VehToNet(gurney), true)

    CreateThread(function()
        while Stretcher.pushing == gurney do
            local ped = cache.ped
            if not DoesEntityExist(gurney)
                or IsEntityDead(ped) or IsPedRagdoll(ped)
                or IsPedInAnyVehicle(ped, false)
                or LocalPlayer.state.isDead
                or Stretcher.IsLoaded(gurney)
                or not IsEntityAttachedToEntity(gurney, ped) then
                Stretcher.StopPush()
                break
            end

            if not IsEntityPlayingAnim(ped, anim.dict, anim.clip, 3) then
                TaskPlayAnim(ped, anim.dict, anim.clip, 8.0, 8.0, -1, anim.flag, 0, false, false, false)
            end

            for i = 1, #BLOCKED do DisableControlAction(0, BLOCKED[i], true) end
            if not Config.Attach.allowSprint then DisableControlAction(0, 21, true) end

            -- F always lets go, read straight from the control (doesn't depend on a key mapping)
            if IsDisabledControlJustPressed(0, 23) then
                Stretcher.StopPush()
                break
            end
            Wait(0)
        end
    end)
end

RegisterCommand('stretcherrelease', function()
    if Stretcher.pushing then return Stretcher.StopPush() end
    -- Fallback: something is still attached to us or we're stuck in the push anim
    local ped = PlayerPedId()
    local g = Stretcher.ClosestGurney(GetEntityCoords(ped), 5.0, function(v) return IsEntityAttachedToEntity(v, ped) end)
    if g and Stretcher.TakeControl(g) then
        DetachEntity(g, true, true)
        SetVehicleOnGroundProperly(g)
        TriggerServerEvent('blaze_stretcher:server:setPusher', VehToNet(g), false)
    end
    StopAnimTask(ped, anim.dict, anim.clip, 2.0)
end, false)

lib.addKeybind({
    name = 'blaze_stretcher_release',
    description = 'Release stretcher',
    defaultKey = Config.Attach.releaseKey,
    onPressed = function()
        if Stretcher.pushing then Stretcher.StopPush() end
    end,
})

-- Drive mode: speed limit, EMS-only control node, pusher state
CreateThread(function()
    local driving, warned = nil, 0
    while true do
        local sleep = 1000
        local veh = cache.vehicle

        if veh and Stretcher.IsGurney(veh) and cache.seat == Config.ControlSeat then
            sleep = 250
            hint(Text.drive_hint)
            if not Bridge.IsMedic() then
                TaskLeaveVehicle(cache.ped, veh, 16)
                if GetGameTimer() - warned > 3000 then
                    warned = GetGameTimer()
                    Notify(Text.not_medic, 'error')
                end
            else
                SetVehicleMaxSpeed(veh, Config.MaxPushSpeed)
                if driving ~= veh then
                    driving = veh
                    TriggerServerEvent('blaze_stretcher:server:setPusher', VehToNet(veh), true)
                end
            end
        else
            if hintShown == Text.drive_hint then hint(false) end -- leave the push hint alone
        end
        if driving and not (veh and Stretcher.IsGurney(veh) and cache.seat == Config.ControlSeat) then
            if DoesEntityExist(driving) then
                TriggerServerEvent('blaze_stretcher:server:setPusher', VehToNet(driving), false)
            end
            driving = nil
        end

        Wait(sleep)
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and hintShown then lib.hideTextUI() end
end)
