DJServer = DJServer or {}

local ESX = exports['es_extended']:getSharedObject()
DJServer.ESX = ESX

local RESOURCE_NAME = GetCurrentResourceName()
local ZONES_FILE = 'data/zones.json'

DJServer.Zones = {}
DJServer.SavedOverrides = {}

local VALID_MODES = {
    interior = true,
    ['3d'] = true,
    hybrid = true,
}

local function debugPrint(msg, ...)
    if Config.Debug then
        print(('[az_djdeck] ' .. msg):format(...))
    end
end

local function clamp(val, minVal, maxVal)
    val = tonumber(val) or minVal
    if val < minVal then return minVal end
    if val > maxVal then return maxVal end
    return val
end

local function round(num, decimals)
    local mult = 10 ^ (decimals or 2)
    return math.floor((tonumber(num) or 0) * mult + 0.5) / mult
end

local function slugify(str)
    local s = tostring(str or ''):lower()
    s = s:gsub('[^a-z0-9_%-]+', '_')
    s = s:gsub('_+', '_')
    s = s:gsub('^_+', ''):gsub('_+$', '')
    if s == '' then
        s = 'zone_' .. tostring(os.time())
    end
    return s
end

local function normalizeCoords(c, fallback)
    if type(c) == 'vector3' or type(c) == 'vector4' then
        return { x = round(c.x, 3), y = round(c.y, 3), z = round(c.z, 3) }
    elseif type(c) == 'table' then
        local x = tonumber(c.x or c[1])
        local y = tonumber(c.y or c[2])
        local z = tonumber(c.z or c[3])
        if x and y and z then
            return { x = round(x, 3), y = round(y, 3), z = round(z, 3) }
        end
    end
    if fallback then
        return { x = fallback.x, y = fallback.y, z = fallback.z }
    end
    return { x = 0.0, y = 0.0, z = 0.0 }
end

local function deepCopy(tbl)
    if type(tbl) ~= 'table' then return tbl end
    local copy = {}
    for k, v in pairs(tbl) do
        copy[k] = deepCopy(v)
    end
    return copy
end

function DJServer.GetPlayerBucket(src)
    if not src or src <= 0 then return 0 end
    local ok, bucket = pcall(GetPlayerRoutingBucket, src)
    if ok and type(bucket) == 'number' then
        return math.floor(bucket)
    end
    return 0
end

function DJServer.IsAdmin(src)
    if not src or src <= 0 then return false end

    if Config.AdminAce and Config.AdminAce ~= '' then
        if IsPlayerAceAllowed(src, Config.AdminAce) then
            return true
        end
    end

    local xPlayer = ESX.GetPlayerFromId(src)
    if not xPlayer then return false end

    local group = xPlayer.getGroup and xPlayer.getGroup() or nil
    if group and Config.AdminGroups[group] then
        return true
    end

    return false
end

local function normalizeRoom(rawRoom, index, fallbackCoords)
    if type(rawRoom) ~= 'table' then return nil end

    local id = rawRoom.id and slugify(rawRoom.id) or ('room_' .. tostring(index))
    local label = tostring(rawRoom.label or ('Místnost ' .. tostring(index)))
    if label == '' then label = 'Místnost ' .. tostring(index) end

    local coords = normalizeCoords(rawRoom.coords, fallbackCoords)
    local radius = round(clamp(rawRoom.radius or 15.0, Config.Limits.minRoomRadius, Config.Limits.maxRoomRadius), 2)
    local gain = round(clamp(rawRoom.gain or 1.0, Config.Limits.volumeMin, Config.Limits.volumeMax), 3)

    local bucket = nil
    if rawRoom.bucket ~= nil and rawRoom.bucket ~= '' then
        local b = tonumber(rawRoom.bucket)
        if b and b >= 0 then
            bucket = math.floor(b)
        end
    end

    local interiorId = nil
    if rawRoom.interiorId ~= nil and rawRoom.interiorId ~= '' then
        local iid = tonumber(rawRoom.interiorId)
        if iid and iid > 0 then
            interiorId = math.floor(iid)
        end
    end

    return {
        id = id,
        label = label,
        coords = coords,
        radius = radius,
        gain = gain,
        bucket = bucket,
        interiorId = interiorId,
    }
end

local function normalizeOutdoor(rawOutdoor, fallbackCoords)
    if type(rawOutdoor) ~= 'table' then
        return {
            enabled = false,
            label = 'Před vchodem',
            coords = normalizeCoords(fallbackCoords),
            maxDistance = 25.0,
            maxGain = 0.4,
            bucket = 0,
        }
    end

    local bucket = nil
    if rawOutdoor.bucket ~= nil and rawOutdoor.bucket ~= '' then
        local b = tonumber(rawOutdoor.bucket)
        if b and b >= 0 then
            bucket = math.floor(b)
        end
    end

    return {
        enabled = rawOutdoor.enabled == true,
        label = (tostring(rawOutdoor.label or 'Před vchodem') ~= '' and tostring(rawOutdoor.label or 'Před vchodem')) or 'Před vchodem',
        coords = normalizeCoords(rawOutdoor.coords, fallbackCoords),
        maxDistance = round(clamp(rawOutdoor.maxDistance or 25.0, Config.Limits.minOutdoorDistance, Config.Limits.maxOutdoorDistance), 2),
        maxGain = round(clamp(rawOutdoor.maxGain or 0.4, Config.Limits.volumeMin, Config.Limits.volumeMax), 3),
        bucket = bucket,
    }
end

local function normalizeJobs(rawJobs)
    if type(rawJobs) ~= 'table' then return nil end
    local out = {}
    local count = 0
    for jobName, minGrade in pairs(rawJobs) do
        if type(jobName) == 'string' and jobName ~= '' then
            out[jobName] = math.max(0, math.floor(tonumber(minGrade) or 0))
            count = count + 1
        end
    end
    if count == 0 then return nil end
    return out
end

function DJServer.NormalizeZone(raw, fallbackId, sourceTag)
    if type(raw) ~= 'table' then return nil, Locale.T('server.invalid_zone_data') end

    local id = slugify(raw.id or fallbackId)
    local label = tostring(raw.label or id)
    if label == '' then label = id end

    local mode = tostring(raw.mode or 'hybrid'):lower()
    if not VALID_MODES[mode] then
        mode = 'hybrid'
    end

    local rawTarget = type(raw.target) == 'table' and raw.target or {}
    local targetCoords = normalizeCoords(rawTarget.coords or raw.coords)
    local targetSize = normalizeCoords(rawTarget.size, Config.TargetDefaultSize)
    targetSize.x = clamp(targetSize.x, 0.4, 10.0)
    targetSize.y = clamp(targetSize.y, 0.4, 10.0)
    targetSize.z = clamp(targetSize.z, 0.4, 6.0)

    local target = {
        coords = targetCoords,
        size = targetSize,
        rotation = round((tonumber(rawTarget.rotation) or 0.0) % 360.0, 2),
        distance = round(clamp(rawTarget.distance or Config.TargetDefaultDistance, 1.0, 6.0), 2),
    }

    local rooms = {}
    if type(raw.rooms) == 'table' then
        local seenIds = {}
        for i, rawRoom in ipairs(raw.rooms) do
            if #rooms >= Config.Limits.maxRoomsPerZone then break end
            local norm = normalizeRoom(rawRoom, i, targetCoords)
            if norm then
                local baseId = norm.id
                local suffix = 2
                while seenIds[norm.id] do
                    norm.id = baseId .. '_' .. tostring(suffix)
                    suffix = suffix + 1
                end
                seenIds[norm.id] = true
                rooms[#rooms + 1] = norm
            end
        end
    end

    local outdoor = normalizeOutdoor(raw.outdoor, targetCoords)
    local jobs = normalizeJobs(raw.jobs)

    return {
        id = id,
        label = label,
        mode = mode,
        target = target,
        jobs = jobs,
        rooms = rooms,
        outdoor = outdoor,
        source = sourceTag or raw.source or 'saved',
    }
end

local function readSavedOverridesFromDisk()
    local raw = LoadResourceFile(RESOURCE_NAME, ZONES_FILE)
    if not raw or raw == '' then
        return {}
    end

    local ok, decoded = pcall(json.decode, raw)
    if not ok or type(decoded) ~= 'table' then
        print(('^1[az_djdeck] Chyba při parsování %s, používám prázdný objekt.^7'):format(ZONES_FILE))
        return {}
    end

    return decoded
end

function DJServer.SaveOverridesToDisk()
    local encoded = json.encode(DJServer.SavedOverrides, { indent = true })
    if not encoded then
        return false, Locale.T('server.json_encode_error')
    end
    local ok = SaveResourceFile(RESOURCE_NAME, ZONES_FILE, encoded, -1)
    if not ok then
        return false, Locale.T('server.json_save_error')
    end
    return true
end

function DJServer.RebuildZones()
    local merged = {}

    -- 1. Výchozí zóny z config.lua
    if type(Config.Zones) == 'table' then
        for key, cfgZone in pairs(Config.Zones) do
            local zoneId = slugify(cfgZone.id or key)
            local norm = DJServer.NormalizeZone(cfgZone, zoneId, 'config')
            if norm then
                merged[norm.id] = norm
            end
        end
    end

    -- 2. Sloučení s data/zones.json (přepisy, nové zóny, tombstony smazaných config zón)
    for key, savedZone in pairs(DJServer.SavedOverrides) do
        local zoneId = slugify((type(savedZone) == 'table' and savedZone.id) or key)
        if type(savedZone) == 'table' and savedZone.__deleted == true then
            merged[zoneId] = nil
        elseif type(savedZone) == 'table' then
            local sourceTag = (Config.Zones and Config.Zones[zoneId] ~= nil) and 'override' or 'saved'
            local norm = DJServer.NormalizeZone(savedZone, zoneId, sourceTag)
            if norm then
                merged[norm.id] = norm
            end
        end
    end

    DJServer.Zones = merged
    debugPrint('Načteno %d aktivních DJ zón.', (function()
        local n = 0
        for _ in pairs(merged) do n = n + 1 end
        return n
    end)())
end

function DJServer.LoadZones()
    DJServer.SavedOverrides = readSavedOverridesFromDisk()
    DJServer.RebuildZones()
end

function DJServer.BroadcastZones(target)
    TriggerClientEvent('az_djdeck:syncZones', target or -1, DJServer.Zones)
end

-- Počáteční načtení zón při startu server skriptu
DJServer.LoadZones()

-- Callback: vrátí aktuální routing bucket hráče
lib.callback.register('az_djdeck:getBucket', function(source)
    return DJServer.GetPlayerBucket(source)
end)

-- Callback: kontext pro otevření /djcreator (včetně aktuálního bucketu a všech zón)
lib.callback.register('az_djdeck:creator:getContext', function(source)
    if not DJServer.IsAdmin(source) then
        return {
            allowed = false,
            bucket = DJServer.GetPlayerBucket(source),
            zones = {},
        }
    end

    return {
        allowed = true,
        bucket = DJServer.GetPlayerBucket(source),
        zones = DJServer.Zones,
        hasConfigDefaults = Config.Zones ~= nil,
    }
end)

-- Callback: uložení nové nebo upravené zóny
lib.callback.register('az_djdeck:creator:saveZone', function(source, zonePayload)
    if not DJServer.IsAdmin(source) then
        return { ok = false, message = Locale.T('server.no_creator_permission') }
    end

    if type(zonePayload) ~= 'table' then
        return { ok = false, message = Locale.T('server.missing_zone_data') }
    end

    local zoneId = slugify(zonePayload.id or zonePayload.label)
    local sourceTag = (Config.Zones and Config.Zones[zoneId] ~= nil) and 'override' or 'saved'
    local normalized, err = DJServer.NormalizeZone(zonePayload, zoneId, sourceTag)
    if not normalized then
        return { ok = false, message = err or Locale.T('server.zone_validation_failed') }
    end

    local toStore = deepCopy(normalized)
    toStore.source = nil
    DJServer.SavedOverrides[normalized.id] = toStore

    local saved, saveErr = DJServer.SaveOverridesToDisk()
    if not saved then
        return { ok = false, message = saveErr }
    end

    DJServer.RebuildZones()

    if DJServer.EnsureZoneState then
        DJServer.EnsureZoneState(normalized.id)
    end

    DJServer.BroadcastZones(-1)

    if DJServer.BroadcastZoneState then
        DJServer.BroadcastZoneState(normalized.id, -1)
    end

    return {
        ok = true,
        message = Locale.T('server.zone_saved', normalized.label, normalized.id),
        zone = DJServer.Zones[normalized.id],
    }
end)

-- Callback: smazání zóny (u config zóny zapíše tombstone __deleted = true)
lib.callback.register('az_djdeck:creator:deleteZone', function(source, zoneId)
    if not DJServer.IsAdmin(source) then
        return { ok = false, message = Locale.T('server.no_creator_permission') }
    end

    zoneId = slugify(zoneId)
    if not DJServer.Zones[zoneId] then
        return { ok = false, message = Locale.T('server.zone_not_found') }
    end

    local isConfigZone = Config.Zones and Config.Zones[zoneId] ~= nil
    if isConfigZone then
        DJServer.SavedOverrides[zoneId] = { id = zoneId, __deleted = true }
    else
        DJServer.SavedOverrides[zoneId] = nil
    end

    local saved, saveErr = DJServer.SaveOverridesToDisk()
    if not saved then
        return { ok = false, message = saveErr }
    end

    DJServer.RebuildZones()

    if DJServer.RemoveZoneState then
        DJServer.RemoveZoneState(zoneId)
    end

    TriggerClientEvent('az_djdeck:zoneRemoved', -1, zoneId)
    DJServer.BroadcastZones(-1)

    return {
        ok = true,
        message = Locale.T('server.zone_deleted', zoneId),
    }
end)

-- Callback: obnovení výchozí config zóny (odstraní override / tombstone)
lib.callback.register('az_djdeck:creator:resetZone', function(source, zoneId)
    if not DJServer.IsAdmin(source) then
        return { ok = false, message = Locale.T('server.no_creator_permission') }
    end

    zoneId = slugify(zoneId)
    if not (Config.Zones and Config.Zones[zoneId]) then
        return { ok = false, message = Locale.T('server.zone_no_config_default') }
    end

    DJServer.SavedOverrides[zoneId] = nil
    local saved, saveErr = DJServer.SaveOverridesToDisk()
    if not saved then
        return { ok = false, message = saveErr }
    end

    DJServer.RebuildZones()
    if DJServer.EnsureZoneState then
        DJServer.EnsureZoneState(zoneId)
    end

    DJServer.BroadcastZones(-1)
    return {
        ok = true,
        message = Locale.T('server.zone_reset', zoneId),
    }
end)
