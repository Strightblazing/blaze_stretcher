-- /stretcherpos : place the gurney inside an ambulance and save it for that model
local PC = Config.Positioner
local BLOCKED = { 10, 11, 21, 24, 25, 37, 38, 44, 74, 140, 141, 142, 172, 173, 174, 175, 177, 191, 194 }
local folded = true -- preview shown folded (how it rides when loaded)
local PREVIEW_DOORS = { 2, 3, 5 }

local function f3(v) return ('%.3f'):format(v) end

local function showUi(label, off, rot)
    lib.showTextUI(table.concat({
        ('**Stretcher position: %s**'):format(label),
        ('X %s · Y %s · Z %s · Rot %s°'):format(f3(off.x), f3(off.y), f3(off.z), ('%.1f'):format(rot.z)),
        '[↑/↓] forward/back · [←/→] left/right',
        '[PgUp/PgDn] up/down · [Q/E] rotate',
        ('[H] %s · [Shift] fine'):format(folded and 'Folded (as loaded)' or 'Standing'),
        '[Enter] save · [Backspace] cancel',
    }, '  \n'), { position = 'left-center' })
end

local function save(key, label, off, rot, existing)
    local doorDefaults = {}
    for _, d in ipairs(existing and existing.doors or Config.DefaultAmbulance.doors) do
        doorDefaults[#doorDefaults + 1] = tostring(d)
    end

    local input = lib.inputDialog('Save stretcher position', {
        { type = 'input', label = 'Name', description = 'For your reference, e.g. Medic 73', default = label, required = true },
        {
            type = 'multi-select', label = 'Doors to open when loading', required = true, default = doorDefaults,
            options = {
                { value = '2', label = 'Rear left door' },
                { value = '3', label = 'Rear right door' },
                { value = '5', label = 'Trunk / rear hatch' },
                { value = '0', label = 'Front left door' },
                { value = '1', label = 'Front right door' },
            },
        },
        {
            type = 'number', label = 'Patient seat inside (optional)',
            description = 'Leave empty to keep the patient on the stretcher. 1 = rear left, 2 = rear right, 3+ = extra seats',
            min = 0, max = 15, default = existing and existing.patientSeat or nil,
        },
        {
            type = 'number', label = 'Unload distance behind bumper (m)', min = 0.5, max = 6, step = 0.1, precision = 1,
            default = existing and existing.unloadDistance or Config.DefaultAmbulance.unloadDistance,
        },
    })
    if not input then return false end

    TriggerServerEvent('blaze_stretcher:server:savePosition', key, {
        label = input[1],
        offset = { x = off.x, y = off.y, z = off.z },
        rotation = { x = rot.x, y = rot.y, z = rot.z },
        doors = input[2],
        patientSeat = input[3],
        unloadDistance = input[4],
    })
    return true
end

RegisterNetEvent('blaze_stretcher:client:positioner', function()
    if Stretcher.editing then return end

    local coords = GetEntityCoords(cache.ped)
    local amb = lib.getClosestVehicle(coords, 6.0, false)
    if not amb or Stretcher.IsGurney(amb) then return Notify(Text.no_vehicle, 'error') end

    local model = Config.GurneyModel
    if not IsModelInCdimage(model) then return Notify(Text.model_missing, 'error') end
    lib.requestModel(model)

    local key = ModelKey(GetEntityModel(amb))
    local existing = Stretcher.GetPositions()[key]
    local off = existing and vec3(existing.offset.x, existing.offset.y, existing.offset.z) or vec3(0.0, -1.0, 0.2)
    local rot = existing and vec3(existing.rotation.x, existing.rotation.y, existing.rotation.z) or vec3(0.0, 0.0, 0.0)

    local label = existing and existing.label
    if not label then
        local display = GetDisplayNameFromVehicleModel(GetEntityModel(amb))
        local text = GetLabelText(display)
        label = (text ~= 'NULL' and text) or display:lower()
    end

    -- Local (non-networked) preview gurney
    local g = CreateVehicle(model, coords.x, coords.y, coords.z + 2.0, 0.0, false, false)
    SetModelAsNoLongerNeeded(model)
    SetEntityCollision(g, false, false)
    SetVehicleDoorsLocked(g, 2)

    -- Show it folded down, the way it rides when loaded. The fold is ONX's convertible-roof
    -- animation, which only plays once its dict is loaded, so load it and keep re-applying.
    local H = Config.Bed.height
    local canFold = H.enabled
    folded = canFold and H.lowerOnLoad ~= false
    if canFold then pcall(lib.requestAnimDict, 'va_onx_gurney', 3000) end

    local function applyFold()
        if not canFold then return end
        local roofDown = (folded == (H.roofUpIsHigh ~= false))
        local state = GetConvertibleRoofState(g)
        if roofDown and state ~= 2 then
            LowerConvertibleRoof(g, true)
        elseif not roofDown and state ~= 0 then
            RaiseConvertibleRoof(g, true)
        end
    end

    for _, d in ipairs(PREVIEW_DOORS) do SetVehicleDoorOpen(amb, d, false, true) end

    local function attach()
        AttachEntityToEntity(g, amb, 0, off.x, off.y, off.z, rot.x, rot.y, rot.z, false, false, false, false, 2, true)
    end

    Stretcher.editing = true
    attach()
    showUi(label, off, rot)

    CreateThread(function()
        local lastUi = 0
        while Stretcher.editing do
            for i = 1, #BLOCKED do DisableControlAction(0, BLOCKED[i], true) end
            applyFold()

            if canFold and IsDisabledControlJustPressed(0, 74) then -- H
                folded = not folded
                showUi(label, off, rot)
            end

            local fine = IsDisabledControlPressed(0, 21)
            local m = fine and PC.fineMove or PC.move
            local r = fine and PC.fineRotate or PC.rotate
            local dx, dy, dz, dr = 0.0, 0.0, 0.0, 0.0

            if IsDisabledControlPressed(0, 172) then dy = dy + m end -- up arrow
            if IsDisabledControlPressed(0, 173) then dy = dy - m end -- down arrow
            if IsDisabledControlPressed(0, 174) then dx = dx - m end -- left arrow
            if IsDisabledControlPressed(0, 175) then dx = dx + m end -- right arrow
            if IsDisabledControlPressed(0, 10) then dz = dz + m end  -- page up
            if IsDisabledControlPressed(0, 11) then dz = dz - m end  -- page down
            if IsDisabledControlPressed(0, 44) then dr = dr + r end  -- Q
            if IsDisabledControlPressed(0, 38) then dr = dr - r end  -- E

            if dx ~= 0.0 or dy ~= 0.0 or dz ~= 0.0 or dr ~= 0.0 then
                off = off + vec3(dx, dy, dz)
                rot = vec3(rot.x, rot.y, (rot.z + dr) % 360.0)
                attach()
                if GetGameTimer() - lastUi > 100 then
                    showUi(label, off, rot)
                    lastUi = GetGameTimer()
                end
            end

            if IsDisabledControlJustPressed(0, 191) then -- Enter
                lib.hideTextUI()
                if save(key, label, off, rot, existing) then break end
                showUi(label, off, rot)
            elseif IsDisabledControlJustPressed(0, 194) or IsDisabledControlJustPressed(0, 177) then -- Backspace
                Notify(Text.cancelled)
                break
            end

            if not DoesEntityExist(amb) or #(GetEntityCoords(cache.ped) - GetEntityCoords(amb)) > 15.0 then
                Notify(Text.cancelled)
                break
            end
            Wait(0)
        end

        Stretcher.editing = false
        lib.hideTextUI()
        if DoesEntityExist(g) then DeleteEntity(g) end
        if DoesEntityExist(amb) then
            for _, d in ipairs(PREVIEW_DOORS) do SetVehicleDoorShut(amb, d, false) end
        end
    end)
end)
