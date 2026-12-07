-- Works with any medical script that exposes a downed/dead state.
-- Checks (in order): your custom function, player state bags, framework
-- metadata (server), then the ped itself (client).
Medical = {}

local function truthy(v)
    if v == nil or v == false or v == 0 then return false end
    if type(v) == 'string' and (v == '' or v == 'none' or v == 'alive') then return false end
    return true
end

function Medical.IsDowned(serverId)
    serverId = tonumber(serverId)
    if not serverId then return false end

    if Config.Medical.custom then
        local ok, result = pcall(Config.Medical.custom, serverId)
        if ok and result ~= nil then return result and true or false end
    end

    local st = Player(serverId).state
    for _, key in ipairs(Config.Medical.stateBags) do
        if truthy(st[key]) then return true end
    end

    if IsDuplicityVersion() then
        for _, key in ipairs(Config.Medical.metadata) do
            if truthy(Bridge.GetMetadata(serverId, key)) then return true end
        end
    else
        local player = GetPlayerFromServerId(serverId)
        local ped = player ~= -1 and GetPlayerPed(player) or 0
        if ped ~= 0 and IsPedDeadOrDying(ped, true) then return true end
    end
    return false
end
