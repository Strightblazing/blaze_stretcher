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
local job

local function refresh()
    local ok, pd = pcall(function()
        if fw == 'qbx' then return exports.qbx_core:GetPlayerData() end
        if fw == 'qb' then return QBCore.Functions.GetPlayerData() end
        if fw == 'esx' then return ESX.GetPlayerData() end
    end)
    if ok and pd and pd.job then job = pd.job end
end

CreateThread(function()
    while true do
        refresh()
        Wait(2000)
    end
end)

RegisterNetEvent('QBCore:Client:OnPlayerLoaded', refresh)
RegisterNetEvent('QBCore:Client:OnJobUpdate', function(j) job = j end)
RegisterNetEvent('QBCore:Client:SetDuty', function(duty) if job then job.onduty = duty end end)
RegisterNetEvent('esx:playerLoaded', function(xPlayer) if xPlayer then job = xPlayer.job end end)
RegisterNetEvent('esx:setJob', function(j) job = j end)

function Bridge.GetJob() return job end

function Bridge.IsMedic()
    if fw == 'standalone' then return true end
    if not job then return false end

    local minGrade = Config.Jobs[job.name]
    if not minGrade then return false end

    local grade = type(job.grade) == 'table' and (job.grade.level or 0) or (tonumber(job.grade) or 0)
    if grade < minGrade then return false end

    -- Frameworks without a duty system leave this nil, which counts as on duty
    local duty = job.onduty
    if duty == nil then duty = job.onDuty end
    if Config.RequireOnDuty and duty == false then return false end
    return true
end
