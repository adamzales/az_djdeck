DJClient = DJClient or {}

DJClient.Zones = {}
DJClient.ZoneStates = {}
DJClient.ZoneTelemetry = {}
DJClient.CurrentBucket = 0
DJClient.IsAdmin = false
DJClient.UiOpen = false
DJClient.OpenZoneId = nil
DJClient.NuiReady = false

local LastSentSpatial = {}

local function clamp(val, minVal, maxVal)
    if val < minVal then return minVal end
    if val > maxVal then return maxVal end
    return val
end

local function round(num, decimals)
    local mult = 10 ^ (decimals or 2)
    return math.floor((tonumber(num) or 0) * mult + 0.5) / mult
end

local function safeGetRoomKey(ped)
    local ok, roomKey = pcall(GetRoomKeyFromEntity, ped)
    if ok and type(roomKey) == 'number' then
        return roomKey
    end
    return 0
end

local function safeGetInteriorId(ped)
    local ok, interiorId = pcall(GetInteriorFromEntity, ped)
    if ok and type(interiorId) == 'number' then
        return interiorId
    end
    return 0
end

function DJClient.GetPlayerSnapshot(fetchFreshBucket)
    local ped = PlayerPedId()
    local coords = GetEntityCoords(ped)
    local heading = GetEntityHeading(ped)
    local interiorId = safeGetInteriorId(ped)
    local roomKey = safeGetRoomKey(ped)

    if fetchFreshBucket then
        local freshBucket = lib.callback.await('az_djdeck:getBucket', false)
        if type(freshBucket) == 'number' then
            DJClient.CurrentBucket = math.floor(freshBucket)
        end
    end

    return {
        coords = {
            x = round(coords.x, 3),
            y = round(coords.y, 3),
            z = round(coords.z, 3),
        },
        heading = round(heading, 2),
        interiorId = interiorId,
        roomKey = roomKey,
        bucket = DJClient.CurrentBucket,
    }
end

local function getCameraRightVector()
    local rot = GetGameplayCamRot(2)
    local zRad = math.rad(rot.z)
    -- Dopředný vektor kamery v GTA XY rovině je (-sin(z), cos(z))
    -- Pravý vektor je (cos(z), sin(z))
    return vector2(math.cos(zRad), math.sin(zRad))
end

local function computeStereoPan(playerCoords, targetCoords, camRight)
    local dx = targetCoords.x - playerCoords.x
    local dy = targetCoords.y - playerCoords.y
    local dist2d = math.sqrt(dx * dx + dy * dy)
    if dist2d < 0.75 then
        return 0.0
    end
    local nx = dx / dist2d
    local ny = dy / dist2d
    local dot = nx * camRight.x + ny * camRight.y
    return round(clamp(dot * 0.75, -0.75, 0.75), 3)
end

local function computeInteriorRoomGain(dist, radius, maxGain)
    if radius <= 0.0 or dist >= radius then
        return 0.0
    end
    local innerRadius = radius * 0.85
    if dist <= innerRadius then
        return maxGain
    end
    -- Plynulý dojezd na okraji místnosti (posledních 15 % poloměru)
    local t = (radius - dist) / math.max(0.001, radius - innerRadius)
    local smooth = t * t * (3.0 - 2.0 * t)
    return maxGain * smooth
end

local function compute3DGain(dist, maxDist, maxGain)
    if maxDist <= 0.0 or dist >= maxDist then
        return 0.0
    end
    local norm = clamp(1.0 - (dist / maxDist), 0.0, 1.0)
    return maxGain * (norm ^ 1.6)
end

function DJClient.EvaluateZoneAudio(zone, playerCoords, camRight, playerInteriorId, playerBucket)
    local mode = zone.mode or 'hybrid'
    local bestGain = 0.0
    local bestPan = 0.0
    local bestLabel = Locale.T('common.out_of_range')
    local bestSourceType = 'none'
    local bestDist = 9999.0
    local nearestDist = 9999.0

    -- 1. Vyhodnocení všech místností (rooms)
    if type(zone.rooms) == 'table' then
        for _, room in ipairs(zone.rooms) do
            if room.coords then
                local rVec = vector3(room.coords.x, room.coords.y, room.coords.z)
                local dist = #(playerCoords - rVec)
                if dist < nearestDist then
                    nearestDist = dist
                end

                local bucketOk = (room.bucket == nil) or (room.bucket == playerBucket)
                local interiorOk = (room.interiorId == nil or room.interiorId <= 0) or (room.interiorId == playerInteriorId)

                if bucketOk and interiorOk then
                    local radius = tonumber(room.radius) or 0.0
                    local roomMaxGain = tonumber(room.gain) or 1.0
                    local gain = 0.0
                    local pan = 0.0

                    if mode == '3d' then
                        gain = compute3DGain(dist, radius, roomMaxGain)
                        if gain > 0.0 then
                            pan = computeStereoPan(playerCoords, rVec, camRight)
                        end
                    else
                        -- 'interior' i 'hybrid' používají pro rooms interiérový model
                        gain = computeInteriorRoomGain(dist, radius, roomMaxGain)
                        pan = 0.0
                    end

                    if gain > bestGain then
                        bestGain = gain
                        bestPan = pan
                        bestLabel = room.label or room.id or 'Místnost'
                        bestSourceType = 'room'
                        bestDist = dist
                    end
                end
            end
        end
    end

    -- 2. Vyhodnocení volitelného outdoor 3D úniku zvuku (hybrid a 3d)
    if (mode == 'hybrid' or mode == '3d') and type(zone.outdoor) == 'table' and zone.outdoor.enabled == true and zone.outdoor.coords then
        local out = zone.outdoor
        local oVec = vector3(out.coords.x, out.coords.y, out.coords.z)
        local dist = #(playerCoords - oVec)
        if dist < nearestDist then
            nearestDist = dist
        end

        local bucketOk = (out.bucket == nil) or (out.bucket == playerBucket)
        if bucketOk then
            local gain = compute3DGain(dist, tonumber(out.maxDistance) or 0.0, tonumber(out.maxGain) or 0.0)
            if gain > bestGain then
                bestGain = gain
                bestPan = computeStereoPan(playerCoords, oVec, camRight)
                bestLabel = out.label or 'Outdoor'
                bestSourceType = 'outdoor'
                bestDist = dist
            end
        end
    end

    if bestGain <= 0.001 then
        bestGain = 0.0
        bestPan = 0.0
        bestDist = nearestDist
    end

    return {
        zoneId = zone.id,
        zoneLabel = zone.label,
        mode = mode,
        roomLabel = bestLabel,
        sourceType = bestSourceType,
        distance = round(bestDist < 9999.0 and bestDist or -1.0, 2),
        gain = round(clamp(bestGain, 0.0, 1.0), 4),
        pan = bestPan,
        bucket = playerBucket,
        interiorId = playerInteriorId,
    }
end

local function pushFullSyncToNui()
    if not DJClient.NuiReady then return end
    SendNUIMessage({
        type = 'initAll',
        locale = Locale.GetCode(),
        strings = Locale.GetAll(),
        zones = DJClient.Zones,
        states = DJClient.ZoneStates,
        telemetry = DJClient.ZoneTelemetry,
        limits = Config.Limits,
        rampSec = Config.GainRampSeconds,
        driftThreshold = Config.SyncDriftThresholdSec,
    })
end

function DJClient.OpenDeckUI(zoneId)
    local zone = DJClient.Zones[zoneId]
    if not zone then
        lib.notify({ title = Locale.T('notify.dj_title'), description = Locale.T('notify.zone_missing'), type = 'error' })
        return
    end

    local perm = lib.callback.await('az_djdeck:canUseDeck', false, zoneId)
    if not perm or not perm.allowed then
        lib.notify({
            title = Locale.T('notify.dj_title'),
            description = (perm and perm.reason) or Locale.T('notify.no_dj_permission'),
            type = 'error',
        })
        return
    end

    DJClient.UiOpen = true
    DJClient.OpenZoneId = zoneId
    SetNuiFocus(true, true)

    SendNUIMessage({
        type = 'openUI',
        locale = Locale.GetCode(),
        strings = Locale.GetAll(),
        zoneId = zoneId,
        zone = zone,
        state = DJClient.ZoneStates[zoneId],
        telemetry = DJClient.ZoneTelemetry[zoneId],
        limits = Config.Limits,
    })
end

function DJClient.CloseDeckUI()
    if not DJClient.UiOpen then return end
    DJClient.UiOpen = false
    DJClient.OpenZoneId = nil
    SetNuiFocus(false, false)
    SendNUIMessage({ type = 'closeUI' })
end

-- NUI Callbacks
RegisterNUICallback('nuiReady', function(_data, cb)
    DJClient.NuiReady = true
    pushFullSyncToNui()
    cb({ ok = true })
end)

RegisterNUICallback('close', function(_data, cb)
    DJClient.CloseDeckUI()
    cb({ ok = true })
end)

RegisterNUICallback('deckAction', function(data, cb)
    if type(data) == 'table' and data.zoneId then
        TriggerServerEvent('az_djdeck:deckAction', data)
    end
    cb({ ok = true })
end)

RegisterNUICallback('resolveAndAdd', function(data, cb)
    if type(data) ~= 'table' or not data.zoneId then
        cb({ ok = false, message = Locale.T('server.invalid_request') })
        return
    end
    local result = lib.callback.await('az_djdeck:resolveAndAdd', false, data)
    cb(result or { ok = false, message = Locale.T('server.no_server_response') })
end)

RegisterNUICallback('deckEnded', function(data, cb)
    if type(data) == 'table' and data.zoneId and data.deck and data.trackId then
        TriggerServerEvent('az_djdeck:deckEnded', data.zoneId, data.deck, data.trackId)
    end
    cb({ ok = true })
end)

-- Síťové eventy ze serveru
RegisterNetEvent('az_djdeck:syncZones', function(zones)
    DJClient.Zones = type(zones) == 'table' and zones or {}
    LastSentSpatial = {}

    -- Vyčistit telemetrii smazaných zón
    for zId in pairs(DJClient.ZoneTelemetry) do
        if not DJClient.Zones[zId] then
            DJClient.ZoneTelemetry[zId] = nil
        end
    end

    if DJClient.OpenZoneId and not DJClient.Zones[DJClient.OpenZoneId] then
        DJClient.CloseDeckUI()
    end

    if DJClient.RebuildTargets then
        DJClient.RebuildTargets()
    end

    if DJClient.NuiReady then
        SendNUIMessage({
            type = 'syncZones',
            zones = DJClient.Zones,
        })
    end
end)

RegisterNetEvent('az_djdeck:syncDeckState', function(zoneId, state)
    if not zoneId or type(state) ~= 'table' then return end
    DJClient.ZoneStates[zoneId] = state

    if DJClient.NuiReady then
        SendNUIMessage({
            type = 'syncDeckState',
            zoneId = zoneId,
            state = state,
        })
    end
end)

RegisterNetEvent('az_djdeck:zoneRemoved', function(zoneId)
    if not zoneId then return end
    DJClient.ZoneStates[zoneId] = nil
    DJClient.ZoneTelemetry[zoneId] = nil
    LastSentSpatial[zoneId] = nil

    if DJClient.OpenZoneId == zoneId then
        DJClient.CloseDeckUI()
    end

    if DJClient.NuiReady then
        SendNUIMessage({
            type = 'removeZone',
            zoneId = zoneId,
        })
    end
end)

RegisterNetEvent('az_djdeck:updateBucket', function(newBucket)
    if type(newBucket) == 'number' then
        DJClient.CurrentBucket = math.floor(newBucket)
    end
end)

-- Hlavní prostorová smyčka (výpočet interior / 3d / hybrid gainu a plynulé odesílání do NUI)
CreateThread(function()
    while true do
        Wait(Config.AudioUpdateIntervalMs or 150)

        if next(DJClient.Zones) ~= nil then
            local ped = PlayerPedId()
            local playerCoords = GetEntityCoords(ped)
            local playerInteriorId = safeGetInteriorId(ped)
            local playerBucket = DJClient.CurrentBucket
            local camRight = getCameraRightVector()

            local batch = {}
            local hasChanges = false

            for zoneId, zone in pairs(DJClient.Zones) do
                local telemetry = DJClient.EvaluateZoneAudio(zone, playerCoords, camRight, playerInteriorId, playerBucket)
                DJClient.ZoneTelemetry[zoneId] = telemetry

                local prev = LastSentSpatial[zoneId]
                local isOpenZone = (DJClient.UiOpen and DJClient.OpenZoneId == zoneId)
                local changed = (not prev)
                    or isOpenZone
                    or math.abs((prev.gain or 0.0) - telemetry.gain) > 0.005
                    or math.abs((prev.pan or 0.0) - telemetry.pan) > 0.02
                    or prev.roomLabel ~= telemetry.roomLabel
                    or prev.sourceType ~= telemetry.sourceType
                    or prev.mode ~= telemetry.mode
                    or prev.bucket ~= telemetry.bucket

                if changed then
                    LastSentSpatial[zoneId] = telemetry
                    batch[zoneId] = telemetry
                    hasChanges = true
                end
            end

            if hasChanges and DJClient.NuiReady then
                SendNUIMessage({
                    type = 'spatialBatch',
                    rampSec = Config.GainRampSeconds,
                    zones = batch,
                })
            end
        end
    end
end)

-- Inicializace po připojení hráče nebo restartu resource
CreateThread(function()
    while not NetworkIsPlayerActive(PlayerId()) do
        Wait(250)
    end
    Wait(500)

    local initData = lib.callback.await('az_djdeck:getInitialData', false)
    if type(initData) == 'table' then
        DJClient.Zones = initData.zones or {}
        DJClient.ZoneStates = initData.states or {}
        DJClient.CurrentBucket = tonumber(initData.bucket) or 0
        DJClient.IsAdmin = initData.isAdmin == true

        if DJClient.RebuildTargets then
            DJClient.RebuildTargets()
        end

        pushFullSyncToNui()
    end
end)

-- Cleanup při zastavení resource
AddEventHandler('onResourceStop', function(resourceName)
    if resourceName ~= GetCurrentResourceName() then return end

    if DJClient.UiOpen then
        SetNuiFocus(false, false)
        DJClient.UiOpen = false
        DJClient.OpenZoneId = nil
    end

    SendNUIMessage({ type = 'shutdown' })

    if DJClient.ClearTargets then
        DJClient.ClearTargets()
    end
end)
