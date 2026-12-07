Bridge = {}

local fw = Config.Framework
if fw == 'auto' then
    if GetResourceState('qbx_core') ~= 'missing' then
        fw = 'qbx'
    elseif GetResourceState('qb-core') ~= 'missing' then
        fw = 'qb'
    elseif GetResourceState('es_extended') ~= 'missing' then
        fw = 'esx'
    else
        fw = 'standalone'
    end
end
Bridge.framework = fw

local QBCore = fw == 'qb' and exports['qb-core']:GetCoreObject() or nil
local ESX = fw == 'esx' and exports.es_extended:getSharedObject() or nil

local function getPlayer(src)
    if fw == 'qbx' then return exports.qbx_core:GetPlayer(src) end
    if fw == 'qb' then return QBCore.Functions.GetPlayer(src) end
    if fw == 'esx' then return ESX.GetPlayerFromId(src) end
end

local function getJob(src)
    local p = getPlayer(src)
    if not p then return nil end
    if fw == 'esx' then return p.job end
    return p.PlayerData.job
end

function Bridge.GetMetadata(src, key)
    local p = getPlayer(src)
    if not p then return nil end
    if fw == 'esx' then
        local ok, v = pcall(function() return p.getMeta and p.getMeta(key) end)
        return ok and v or nil
    end
    return p.PlayerData.metadata and p.PlayerData.metadata[key]
end

function Bridge.IsMedic(src)
    if fw == 'standalone' then return true end

    local job = getJob(src)
    if not job then return false end

    local minGrade = Config.Jobs[job.name]
    if not minGrade then return false end

    local grade = type(job.grade) == 'table' and (job.grade.level or 0) or (tonumber(job.grade) or 0)
    if grade < minGrade then return false end

    local duty = job.onduty
    if duty == nil then duty = job.onDuty end
    if Config.RequireOnDuty and duty == false then return false end
    return true
end

function Bridge.IsAdmin(src)
    return IsPlayerAceAllowed(src, Config.Positioner.ace)
end
