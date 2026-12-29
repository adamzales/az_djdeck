DJClient = DJClient or {}

local TargetZoneIds = {}
local DebugOverlayEnabled = false
local CreatorUiOpen = false

local function deepCopy(tbl)
    if type(tbl) ~= 'table' then return tbl end
    local copy = {}
    for k, v in pairs(tbl) do
        copy[k] = deepCopy(v)
    end
    return copy
end

local function slugify(str)
    local s = tostring(str or ''):lower()
    s = s:gsub('[^a-z0-9_%-]+', '_')
    s = s:gsub('_+', '_')
    s = s:gsub('^_+', ''):gsub('_+$', '')
    return s
end

local function parseJobsString(str)
    if not str or str == '' then return nil end
    local out = {}
    local count = 0
    for entry in tostring(str):gmatch('[^,]+') do
        local name, grade = entry:match('^%s*([%w_%-]+)%s*:?%s*(%d*)%s*$')
        if name and name ~= '' then
            out[name] = tonumber(grade) or 0
            count = count + 1
        end
    end
    if count == 0 then return nil end
    return out
end

local function formatJobsString(jobsTbl)
    if type(jobsTbl) ~= 'table' then return '' end
    local parts = {}
    for k, v in pairs(jobsTbl) do
        parts[#parts + 1] = ('%s:%d'):format(k, tonumber(v) or 0)
    end
    table.sort(parts)
    return table.concat(parts, ', ')
end

-- ============================================================================
-- Dynamické ox_target zóny s bezpečným removeZone při přestavbě i stopu
-- ============================================================================

function DJClient.ClearTargets()
    for i = 1, #TargetZoneIds do
        local handle = TargetZoneIds[i]
        if handle then
            pcall(function()
                exports.ox_target:removeZone(handle)
            end)
        end
    end
    TargetZoneIds = {}
end

function DJClient.RebuildTargets()
    DJClient.ClearTargets()

    if type(DJClient.Zones) ~= 'table' then return end

    for zoneId, zone in pairs(DJClient.Zones) do
        if type(zone.target) == 'table' and type(zone.target.coords) == 'table' then
            local tc = zone.target.coords
            local ts = zone.target.size or Config.TargetDefaultSize
            local rot = tonumber(zone.target.rotation) or 0.0
            local dist = tonumber(zone.target.distance) or Config.TargetDefaultDistance

            local ok, handle = pcall(function()
                return exports.ox_target:addBoxZone({
                    name = 'az_djdeck_booth_' .. zoneId,
                    coords = vector3(tc.x, tc.y, tc.z),
                    size = vector3(ts.x or 1.8, ts.y or 1.0, ts.z or 1.4),
                    rotation = rot,
                    debug = Config.Debug or DebugOverlayEnabled,
                    options = {
                        {
                            name = 'az_djdeck_open_' .. zoneId,
                            icon = 'fa-solid fa-compact-disc',
                            label = Locale.T('target.open_booth', zone.label or zoneId),
                            distance = dist,
                            onSelect = function()
                                DJClient.OpenDeckUI(zoneId)
                            end,
                        },
                    },
                })
            end)

            if ok and handle then
                TargetZoneIds[#TargetZoneIds + 1] = handle
            end
        end
    end
end

-- ============================================================================
-- In-Game Creator (/djcreator) přes ox_lib
-- ============================================================================

local openMainCreatorMenu
local openZonesListMenu
local openManageZoneMenu
local openRoomsListMenu
local openEditRoomMenu

local function fetchAdminSnapshot()
    local ctx = lib.callback.await('az_djdeck:creator:getContext', false)
    if not ctx or not ctx.allowed then
        lib.notify({
            title = Locale.T('notify.creator_title'),
            description = Locale.T('notify.no_admin_permission'),
            type = 'error',
        })
        return nil
    end

    DJClient.CurrentBucket = tonumber(ctx.bucket) or 0
    DJClient.Zones = ctx.zones or DJClient.Zones
    DJClient.IsAdmin = true

    local snap = DJClient.GetPlayerSnapshot(false)
    snap.bucket = DJClient.CurrentBucket
    return ctx, snap
end

local function saveZoneAndNotify(zoneData, onSuccess)
    local res = lib.callback.await('az_djdeck:creator:saveZone', false, zoneData)
    if res and res.ok then
        if res.zone and res.zone.id then
            DJClient.Zones[res.zone.id] = res.zone
        end
        lib.notify({ title = 'DJ Creator', description = res.message or 'Uloženo.', type = 'success' })
        if onSuccess then onSuccess(res.zone or zoneData) end
    else
        lib.notify({ title = 'DJ Creator', description = (res and res.message) or 'Uložení selhalo.', type = 'error' })
    end
end

local function promptCreateZone()
    local ctx, snap = fetchAdminSnapshot()
    if not ctx then return end

    local input = lib.inputDialog(('Nová DJ zóna (Bucket: %d | Interior: %d)'):format(snap.bucket, snap.interiorId), {
        { type = 'input', label = 'Název zóny', description = 'Zobrazí se v ox_target a NUI', required = true, placeholder = 'Např. Club Galaxy' },
        { type = 'input', label = 'ID zóny (volitelné)', description = 'Nech prázdné pro automatický slug z názvu', required = false, placeholder = 'club_galaxy' },
        {
            type = 'select',
            label = 'Režim zvuku',
            default = 'hybrid',
            required = true,
            options = {
                { value = 'hybrid', label = 'Hybrid (interiér místnosti + 3D outdoor únik)' },
                { value = 'interior', label = 'Interior (pouze místnosti bez outdooru)' },
                { value = '3d', label = '3D (prostorový útlum vzdáleností + stereo pan)' },
            },
        },
        { type = 'number', label = 'Výchozí místnost - Radius (m)', default = 20.0, min = Config.Limits.minRoomRadius, max = Config.Limits.maxRoomRadius, step = 0.5, required = true },
        { type = 'number', label = 'Výchozí místnost - Gain (0.0 - 1.0)', default = 1.0, min = 0.0, max = 1.0, step = 0.05, required = true },
        { type = 'checkbox', label = ('Použít aktuální Bucket (%d)'):format(snap.bucket), checked = true },
        { type = 'number', label = 'Ruční přepis Bucketu (-1 = jakýkoliv)', default = snap.bucket, min = -1, max = 999999, required = false },
        { type = 'checkbox', label = ('Použít aktuální Interior ID (%d)'):format(snap.interiorId), checked = (snap.interiorId > 0) },
        { type = 'number', label = 'Ruční přepis Interior ID (0 = nekontrolovat)', default = snap.interiorId, min = 0, max = 99999999, required = false },
        { type = 'checkbox', label = 'Zapnout Outdoor 3D únik zvuku', checked = true },
    })

    if not input then
        openMainCreatorMenu()
        return
    end

    local label = tostring(input[1] or ''):gsub('^%s+', ''):gsub('%s+$', '')
    local customId = tostring(input[2] or ''):gsub('^%s+', ''):gsub('%s+$', '')
    local mode = input[3] or 'hybrid'
    local radius = tonumber(input[4]) or 20.0
    local gain = tonumber(input[5]) or 1.0
    local useCurrBucket = input[6] == true
    local manualBucket = tonumber(input[7])
    local useCurrInterior = input[8] == true
    local manualInterior = tonumber(input[9])
    local enableOutdoor = input[10] == true

    local finalBucket = nil
    if useCurrBucket then
        finalBucket = snap.bucket
    elseif manualBucket and manualBucket >= 0 then
        finalBucket = math.floor(manualBucket)
    end

    local finalInteriorId = nil
    if useCurrInterior then
        if snap.interiorId > 0 then
            finalInteriorId = snap.interiorId
        end
    elseif manualInterior and manualInterior > 0 then
        finalInteriorId = math.floor(manualInterior)
    end

    local zoneId = slugify(customId ~= '' and customId or label)
    if zoneId == '' then
        lib.notify({ title = 'DJ Creator', description = 'Neplatné ID/název zóny.', type = 'error' })
        return
    end

    local newZone = {
        id = zoneId,
        label = label,
        mode = mode,
        target = {
            coords = deepCopy(snap.coords),
            size = deepCopy(Config.TargetDefaultSize),
            rotation = snap.heading,
            distance = Config.TargetDefaultDistance,
        },
        jobs = nil,
        rooms = {
            {
                id = 'main_room',
                label = 'Hlavní místnost',
                coords = deepCopy(snap.coords),
                radius = radius,
                gain = gain,
                bucket = finalBucket,
                interiorId = finalInteriorId,
            },
        },
        outdoor = {
            enabled = (mode ~= 'interior') and enableOutdoor,
            label = 'Před vchodem',
            coords = deepCopy(snap.coords),
            maxDistance = 28.0,
            maxGain = 0.40,
            bucket = finalBucket,
        },
    }

    saveZoneAndNotify(newZone, function(saved)
        openManageZoneMenu(saved.id)
    end)
end

local function promptAddRoom(zoneId)
    local ctx, snap = fetchAdminSnapshot()
    if not ctx then return end

    local zone = DJClient.Zones[zoneId]
    if not zone then return end

    local input = lib.inputDialog(('Přidat místnost (Bucket: %d | IntID: %d | RoomKey: %d)'):format(snap.bucket, snap.interiorId, snap.roomKey), {
        { type = 'input', label = 'Název místnosti', required = true, placeholder = 'Např. VIP Lounge / Bar / Terasa' },
        { type = 'number', label = 'Radius místnosti (m)', default = 14.0, min = Config.Limits.minRoomRadius, max = Config.Limits.maxRoomRadius, step = 0.5, required = true },
        { type = 'number', label = 'Gain místnosti (0.0 - 1.0)', default = 0.85, min = 0.0, max = 1.0, step = 0.05, required = true },
        { type = 'checkbox', label = ('Použít aktuální Bucket (%d)'):format(snap.bucket), checked = true },
        { type = 'number', label = 'Ruční Bucket (-1 = jakýkoliv)', default = snap.bucket, min = -1, max = 999999, required = false },
        { type = 'checkbox', label = ('Použít aktuální Interior ID (%d)'):format(snap.interiorId), checked = (snap.interiorId > 0) },
        { type = 'number', label = 'Ruční Interior ID (0 = nekontrolovat)', default = snap.interiorId, min = 0, max = 99999999, required = false },
    })

    if not input then
        openManageZoneMenu(zoneId)
        return
    end

    local roomLabel = tostring(input[1] or 'Místnost')
    local radius = tonumber(input[2]) or 14.0
    local gain = tonumber(input[3]) or 0.85
    local useCurrBucket = input[4] == true
    local manualBucket = tonumber(input[5])
    local useCurrInterior = input[6] == true
    local manualInterior = tonumber(input[7])

    local finalBucket = nil
    if useCurrBucket then
        finalBucket = snap.bucket
    elseif manualBucket and manualBucket >= 0 then
        finalBucket = math.floor(manualBucket)
    end

    local finalInteriorId = nil
    if useCurrInterior then
        if snap.interiorId > 0 then
            finalInteriorId = snap.interiorId
        end
    elseif manualInterior and manualInterior > 0 then
        finalInteriorId = math.floor(manualInterior)
    end

    local updated = deepCopy(zone)
    updated.rooms = updated.rooms or {}
    updated.rooms[#updated.rooms + 1] = {
        id = slugify(roomLabel) ~= '' and slugify(roomLabel) or ('room_' .. tostring(#updated.rooms + 1)),
        label = roomLabel,
        coords = deepCopy(snap.coords),
        radius = radius,
        gain = gain,
        bucket = finalBucket,
        interiorId = finalInteriorId,
    }

    saveZoneAndNotify(updated, function()
        openRoomsListMenu(zoneId)
    end)
end

local function promptEditRoomParams(zoneId, roomIndex)
    local ctx, snap = fetchAdminSnapshot()
    if not ctx then return end

    local zone = DJClient.Zones[zoneId]
    if not zone or not zone.rooms or not zone.rooms[roomIndex] then return end
    local room = zone.rooms[roomIndex]

    local currBucketDefault = room.bucket ~= nil and room.bucket or -1
    local currIntDefault = room.interiorId ~= nil and room.interiorId or 0

    local input = lib.inputDialog(('Upravit místnost "%s" (Akt. Bucket: %d | IntID: %d)'):format(room.label, snap.bucket, snap.interiorId), {
        { type = 'input', label = 'Název místnosti', default = room.label, required = true },
        { type = 'number', label = 'Radius (m)', default = room.radius or 15.0, min = Config.Limits.minRoomRadius, max = Config.Limits.maxRoomRadius, step = 0.5, required = true },
        { type = 'number', label = 'Gain (0.0 - 1.0)', default = room.gain or 1.0, min = 0.0, max = 1.0, step = 0.05, required = true },
        { type = 'checkbox', label = 'Přesunout střed místnosti na aktuální pozici', checked = false },
        { type = 'checkbox', label = ('Přepsat Bucket na aktuální (%d)'):format(snap.bucket), checked = false },
        { type = 'number', label = 'Bucket (-1 = jakýkoliv)', default = currBucketDefault, min = -1, max = 999999, required = false },
        { type = 'checkbox', label = ('Přepsat Interior ID na aktuální (%d)'):format(snap.interiorId), checked = false },
        { type = 'number', label = 'Interior ID (0 = nekontrolovat)', default = currIntDefault, min = 0, max = 99999999, required = false },
    })

    if not input then
        openEditRoomMenu(zoneId, roomIndex)
        return
    end

    local updated = deepCopy(zone)
    local targetRoom = updated.rooms[roomIndex]
    targetRoom.label = tostring(input[1] or targetRoom.label)
    targetRoom.radius = tonumber(input[2]) or targetRoom.radius
    targetRoom.gain = tonumber(input[3]) or targetRoom.gain

    if input[4] == true then
        targetRoom.coords = deepCopy(snap.coords)
    end

    if input[5] == true then
        targetRoom.bucket = snap.bucket
    else
        local b = tonumber(input[6])
        targetRoom.bucket = (b and b >= 0) and math.floor(b) or nil
    end

    if input[7] == true then
        targetRoom.interiorId = (snap.interiorId > 0) and snap.interiorId or nil
    else
        local iid = tonumber(input[8])
        targetRoom.interiorId = (iid and iid > 0) and math.floor(iid) or nil
    end

    saveZoneAndNotify(updated, function()
        openEditRoomMenu(zoneId, roomIndex)
    end)
end

openEditRoomMenu = function(zoneId, roomIndex)
    local zone = DJClient.Zones[zoneId]
    if not zone or not zone.rooms or not zone.rooms[roomIndex] then
        openRoomsListMenu(zoneId)
        return
    end

    local room = zone.rooms[roomIndex]
    local menuId = 'az_djdeck_creator_room_edit'

    lib.registerContext({
        id = menuId,
        title = ('Místnost: %s'):format(room.label),
        menu = 'az_djdeck_creator_rooms',
        options = {
            {
                title = 'Aktuální parametry místnosti',
                icon = 'circle-info',
                readOnly = true,
                description = ('Radius: %.1fm | Gain: %d%% | Bucket: %s | IntID: %s'):format(
                    room.radius or 0,
                    math.floor((room.gain or 0) * 100 + 0.5),
                    room.bucket ~= nil and tostring(room.bucket) or 'jakýkoliv',
                    room.interiorId ~= nil and tostring(room.interiorId) or 'vypnuto'
                ),
            },
            {
                title = 'Upravit gain / radius / bucket / interiorId',
                icon = 'sliders',
                onSelect = function()
                    promptEditRoomParams(zoneId, roomIndex)
                end,
            },
            {
                title = 'Přesunout střed na aktuální pozici (+ akt. Bucket/IntID)',
                icon = 'location-crosshairs',
                description = 'Nastaví souřadnice, bucket a interiorId místnosti podle tvé aktuální polohy.',
                onSelect = function()
                    local ctx, snap = fetchAdminSnapshot()
                    if not ctx then return end
                    local updated = deepCopy(zone)
                    local r = updated.rooms[roomIndex]
                    r.coords = deepCopy(snap.coords)
                    r.bucket = snap.bucket
                    r.interiorId = (snap.interiorId > 0) and snap.interiorId or nil
                    saveZoneAndNotify(updated, function()
                        openEditRoomMenu(zoneId, roomIndex)
                    end)
                end,
            },
            {
                title = 'Smazat místnost',
                icon = 'trash',
                iconColor = '#ef4444',
                onSelect = function()
                    local confirm = lib.alertDialog({
                        header = 'Smazat místnost?',
                        content = ('Opravdu chceš smazat místnost **%s** ze zóny **%s**?'):format(room.label, zone.label),
                        centered = true,
                        cancel = true,
                    })
                    if confirm == 'confirm' then
                        local updated = deepCopy(zone)
                        table.remove(updated.rooms, roomIndex)
                        saveZoneAndNotify(updated, function()
                            openRoomsListMenu(zoneId)
                        end)
                    else
                        openEditRoomMenu(zoneId, roomIndex)
                    end
                end,
            },
        },
    })

    lib.showContext(menuId)
end

openRoomsListMenu = function(zoneId)
    local zone = DJClient.Zones[zoneId]
    if not zone then
        openZonesListMenu()
        return
    end

    local options = {
        {
            title = '+ Přidat novou místnost (Room)',
            icon = 'plus',
            iconColor = '#22c55e',
            description = 'Automaticky předvyplní aktuální pozici, Bucket i Interior ID.',
            onSelect = function()
                promptAddRoom(zoneId)
            end,
        },
    }

    for i, room in ipairs(zone.rooms or {}) do
        options[#options + 1] = {
            title = ('%d. %s'):format(i, room.label),
            icon = 'door-open',
            description = ('R: %.1fm | Gain: %d%% | Bucket: %s | IntID: %s'):format(
                room.radius or 0,
                math.floor((room.gain or 0) * 100 + 0.5),
                room.bucket ~= nil and tostring(room.bucket) or 'any',
                room.interiorId ~= nil and tostring(room.interiorId) or 'off'
            ),
            onSelect = function()
                openEditRoomMenu(zoneId, i)
            end,
        }
    end

    lib.registerContext({
        id = 'az_djdeck_creator_rooms',
        title = ('Místnosti: %s'):format(zone.label),
        menu = 'az_djdeck_creator_zone_manage',
        options = options,
    })

    lib.showContext('az_djdeck_creator_rooms')
end

local function promptConfigureOutdoor(zoneId)
    local ctx, snap = fetchAdminSnapshot()
    if not ctx then return end

    local zone = DJClient.Zones[zoneId]
    if not zone then return end
    local out = zone.outdoor or { enabled = false, label = 'Před vchodem', maxDistance = 28.0, maxGain = 0.4, bucket = snap.bucket }

    local input = lib.inputDialog(('Outdoor 3D bod (Akt. Bucket: %d | IntID: %d)'):format(snap.bucket, snap.interiorId), {
        { type = 'checkbox', label = 'Outdoor 3D únik zvuku zapnutý', checked = (out.enabled == true) },
        { type = 'input', label = 'Popisek outdoor zóny', default = out.label or 'Před vchodem', required = true },
        { type = 'checkbox', label = 'Přesunout outdoor bod na aktuální pozici', checked = true },
        { type = 'number', label = 'Max vzdálenost (m)', default = out.maxDistance or 28.0, min = Config.Limits.minOutdoorDistance, max = Config.Limits.maxOutdoorDistance, step = 1.0, required = true },
        { type = 'number', label = 'Max gain před vchodem (0.0 - 1.0)', default = out.maxGain or 0.4, min = 0.0, max = 1.0, step = 0.05, required = true },
        { type = 'checkbox', label = ('Použít aktuální Bucket (%d)'):format(snap.bucket), checked = true },
        { type = 'number', label = 'Ruční Bucket (-1 = jakýkoliv)', default = out.bucket ~= nil and out.bucket or snap.bucket, min = -1, max = 999999, required = false },
    })

    if not input then
        openManageZoneMenu(zoneId)
        return
    end

    local updated = deepCopy(zone)
    updated.outdoor = updated.outdoor or {}
    updated.outdoor.enabled = input[1] == true
    updated.outdoor.label = tostring(input[2] or 'Před vchodem')
    if input[3] == true or not updated.outdoor.coords then
        updated.outdoor.coords = deepCopy(snap.coords)
    end
    updated.outdoor.maxDistance = tonumber(input[4]) or 28.0
    updated.outdoor.maxGain = tonumber(input[5]) or 0.4

    if input[6] == true then
        updated.outdoor.bucket = snap.bucket
    else
        local b = tonumber(input[7])
        updated.outdoor.bucket = (b and b >= 0) and math.floor(b) or nil
    end

    saveZoneAndNotify(updated, function()
        openManageZoneMenu(zoneId)
    end)
end

local function promptMoveTarget(zoneId)
    local ctx, snap = fetchAdminSnapshot()
    if not ctx then return end

    local zone = DJClient.Zones[zoneId]
    if not zone then return end
    local t = zone.target or { size = Config.TargetDefaultSize, distance = Config.TargetDefaultDistance }
    local ts = t.size or Config.TargetDefaultSize

    local input = lib.inputDialog(('Přesunout ox_target pult (%s)'):format(zone.label), {
        { type = 'number', label = 'Šířka boxu X (m)', default = ts.x or 1.8, min = 0.4, max = 10.0, step = 0.1, required = true },
        { type = 'number', label = 'Hloubka boxu Y (m)', default = ts.y or 1.0, min = 0.4, max = 10.0, step = 0.1, required = true },
        { type = 'number', label = 'Výška boxu Z (m)', default = ts.z or 1.4, min = 0.4, max = 6.0, step = 0.1, required = true },
        { type = 'number', label = 'Interakční vzdálenost (m)', default = t.distance or 2.5, min = 1.0, max = 6.0, step = 0.1, required = true },
        { type = 'number', label = 'Rotace / Heading (předvyplněno aktuální)', default = snap.heading, min = 0.0, max = 360.0, step = 1.0, required = true },
    })

    if not input then
        openManageZoneMenu(zoneId)
        return
    end

    local updated = deepCopy(zone)
    updated.target = {
        coords = deepCopy(snap.coords),
        size = {
            x = tonumber(input[1]) or 1.8,
            y = tonumber(input[2]) or 1.0,
            z = tonumber(input[3]) or 1.4,
        },
        distance = tonumber(input[4]) or 2.5,
        rotation = tonumber(input[5]) or snap.heading,
    }

    saveZoneAndNotify(updated, function()
        openManageZoneMenu(zoneId)
    end)
end

local function promptEditZoneSettings(zoneId)
    local zone = DJClient.Zones[zoneId]
    if not zone then return end

    local input = lib.inputDialog(('Nastavení zóny: %s'):format(zone.label), {
        { type = 'input', label = 'Název zóny', default = zone.label, required = true },
        {
            type = 'select',
            label = 'Režim zvuku',
            default = zone.mode or 'hybrid',
            required = true,
            options = {
                { value = 'hybrid', label = 'Hybrid (místnosti + outdoor 3D)' },
                { value = 'interior', label = 'Interior (pouze místnosti)' },
                { value = '3d', label = '3D (prostorový útlum)' },
            },
        },
        {
            type = 'input',
            label = 'Povolené ESX joby (volitelné)',
            description = 'Formát: dj:0, bahama:1 (prázdné = výchozí Config.AllowedJobs)',
            default = formatJobsString(zone.jobs),
            required = false,
        },
    })

    if not input then
        openManageZoneMenu(zoneId)
        return
    end

    local updated = deepCopy(zone)
    updated.label = tostring(input[1] or zone.label)
    updated.mode = input[2] or zone.mode
    updated.jobs = parseJobsString(input[3])

    saveZoneAndNotify(updated, function()
        openManageZoneMenu(zoneId)
    end)
end

openManageZoneMenu = function(zoneId)
    local zone = DJClient.Zones[zoneId]
    if not zone then
        openZonesListMenu()
        return
    end

    local out = zone.outdoor or {}
    local outDesc = out.enabled
        and ('Zapnuto (%s | %.0fm | %d%% | Bucket: %s)'):format(out.label or 'Outdoor', out.maxDistance or 0, math.floor((out.maxGain or 0) * 100 + 0.5), out.bucket ~= nil and tostring(out.bucket) or 'any')
        or 'Vypnuto'

    local options = {
        {
            title = ('Info: %s (%s)'):format(zone.id, zone.source or 'saved'),
            icon = 'circle-info',
            readOnly = true,
            description = ('Režim: %s | Místnosti: %d | Outdoor: %s'):format(
                (zone.mode or 'hybrid'):upper(),
                #(zone.rooms or {}),
                out.enabled and 'ANO' or 'NE'
            ),
        },
        {
            title = 'Přidat místnost (Room)',
            icon = 'plus-circle',
            iconColor = '#22c55e',
            description = 'Přidá místnost na aktuální pozici s předvyplněným Bucketem a Interior ID.',
            onSelect = function()
                promptAddRoom(zoneId)
            end,
        },
        {
            title = ('Spravovat místnosti (%d)'):format(#(zone.rooms or {})),
            icon = 'layer-group',
            description = 'Upravit gain, radius, bucket, interiorId, pozici nebo smazat místnost.',
            onSelect = function()
                openRoomsListMenu(zoneId)
            end,
        },
        {
            title = 'Nastavit / přesunout Outdoor bod',
            icon = 'volume-high',
            description = outDesc,
            onSelect = function()
                promptConfigureOutdoor(zoneId)
            end,
        },
        {
            title = 'Přesunout ox_target pult na aktuální pozici',
            icon = 'location-dot',
            description = 'Přesune interakční box zónu pultu tam, kde právě stojíš.',
            onSelect = function()
                promptMoveTarget(zoneId)
            end,
        },
        {
            title = 'Upravit název, režim a joby',
            icon = 'pen-to-square',
            onSelect = function()
                promptEditZoneSettings(zoneId)
            end,
        },
        {
            title = 'Teleportovat k DJ pultu',
            icon = 'wand-magic-sparkles',
            onSelect = function()
                if zone.target and zone.target.coords then
                    local ped = PlayerPedId()
                    SetEntityCoords(ped, zone.target.coords.x, zone.target.coords.y, zone.target.coords.z, false, false, false, false)
                    lib.notify({ title = 'DJ Creator', description = ('Teleportováno k pultu "%s".'):format(zone.label), type = 'inform' })
                end
            end,
        },
    }

    if zone.source == 'override' then
        options[#options + 1] = {
            title = 'Obnovit výchozí z config.lua',
            icon = 'rotate-left',
            iconColor = '#f59e0b',
            onSelect = function()
                local res = lib.callback.await('az_djdeck:creator:resetZone', false, zoneId)
                if res and res.ok then
                    lib.notify({ title = 'DJ Creator', description = res.message, type = 'success' })
                    openManageZoneMenu(zoneId)
                else
                    lib.notify({ title = 'DJ Creator', description = (res and res.message) or 'Obnovení selhalo.', type = 'error' })
                end
            end,
        }
    end

    options[#options + 1] = {
        title = 'Smazat zónu',
        icon = 'trash',
        iconColor = '#ef4444',
        onSelect = function()
            local confirm = lib.alertDialog({
                header = 'Smazat DJ zónu?',
                content = ('Opravdu chceš trvale odstranit zónu **%s** (`%s`)?'):format(zone.label, zone.id),
                centered = true,
                cancel = true,
            })
            if confirm == 'confirm' then
                local res = lib.callback.await('az_djdeck:creator:deleteZone', false, zoneId)
                if res and res.ok then
                    lib.notify({ title = 'DJ Creator', description = res.message, type = 'success' })
                    openZonesListMenu()
                else
                    lib.notify({ title = 'DJ Creator', description = (res and res.message) or 'Smazání selhalo.', type = 'error' })
                end
            else
                openManageZoneMenu(zoneId)
            end
        end,
    }

    lib.registerContext({
        id = 'az_djdeck_creator_zone_manage',
        title = ('Správa zóny: %s'):format(zone.label),
        menu = 'az_djdeck_creator_zones',
        options = options,
    })

    lib.showContext('az_djdeck_creator_zone_manage')
end

openZonesListMenu = function()
    local sorted = {}
    for _, zone in pairs(DJClient.Zones) do
        sorted[#sorted + 1] = zone
    end
    table.sort(sorted, function(a, b)
        return (a.label or a.id) < (b.label or b.id)
    end)

    local options = {}
    if #sorted == 0 then
        options[#options + 1] = {
            title = 'Žádné DJ zóny nejsou definovány',
            icon = 'circle-exclamation',
            readOnly = true,
        }
    else
        for _, zone in ipairs(sorted) do
            local outState = (zone.outdoor and zone.outdoor.enabled) and 'Outdoor ON' or 'Outdoor OFF'
            options[#options + 1] = {
                title = zone.label or zone.id,
                icon = 'music',
                description = ('[%s] %s | Místnosti: %d | %s | Zdroj: %s'):format(
                    (zone.mode or 'hybrid'):upper(),
                    zone.id,
                    #(zone.rooms or {}),
                    outState,
                    zone.source or 'saved'
                ),
                onSelect = function()
                    openManageZoneMenu(zone.id)
                end,
            }
        end
    end

    lib.registerContext({
        id = 'az_djdeck_creator_zones',
        title = ('Existující DJ zóny (%d)'):format(#sorted),
        menu = 'az_djdeck_creator_main',
        options = options,
    })

    lib.showContext('az_djdeck_creator_zones')
end

openMainCreatorMenu = function()
    local ctx, snap = fetchAdminSnapshot()
    if not ctx then return end

    local zoneCount = 0
    for _ in pairs(DJClient.Zones) do
        zoneCount = zoneCount + 1
    end

    lib.registerContext({
        id = 'az_djdeck_creator_main',
        title = 'AZ DJ Deck Creator',
        options = {
            {
                title = 'Aktuální pozice & prostředí (auto-detekce)',
                icon = 'crosshairs',
                description = ('Bucket: %d | Interior ID: %d | RoomKey: %d'):format(snap.bucket, snap.interiorId, snap.roomKey),
                metadata = {
                    { label = 'Coords', value = ('%.2f, %.2f, %.2f'):format(snap.coords.x, snap.coords.y, snap.coords.z) },
                    { label = 'Heading', value = ('%.1f°'):format(snap.heading) },
                    { label = 'Routing Bucket', value = tostring(snap.bucket) },
                    { label = 'Interior ID', value = snap.interiorId > 0 and tostring(snap.interiorId) or '0 (Venku)' },
                    { label = 'Room Key', value = tostring(snap.roomKey) },
                },
                onSelect = function()
                    openMainCreatorMenu()
                end,
            },
            {
                title = '+ Vytvořit novou DJ zónu',
                icon = 'plus',
                iconColor = '#22c55e',
                description = 'Vytvoří pult + první místnost na aktuální pozici s předvyplněným Bucketem a Interior ID.',
                onSelect = function()
                    promptCreateZone()
                end,
            },
            {
                title = ('Spravovat existující zóny (%d)'):format(zoneCount),
                icon = 'sliders',
                description = 'Přidat místnost, upravit gain/radius, outdoor bod, přesunout pult nebo smazat zónu.',
                onSelect = function()
                    openZonesListMenu()
                end,
            },
            {
                title = DebugOverlayEnabled and 'Vypnout /djdebug overlay' or 'Zapnout /djdebug overlay',
                icon = 'bug',
                iconColor = DebugOverlayEnabled and '#22c55e' or '#94a3b8',
                description = 'Zobrazí živou telemetrii interiéru, bucketu, gainu a 3D markery místností.',
                onSelect = function()
                    ExecuteCommand(Config.DebugCommand or 'djdebug')
                    openMainCreatorMenu()
                end,
            },
        },
    })

    lib.showContext('az_djdeck_creator_main')
end

local function openVueCreatorUI()
    local ctx, snap = fetchAdminSnapshot()
    if not ctx then return end

    if DJClient.UiOpen and DJClient.CloseDeckUI then
        DJClient.CloseDeckUI()
    end

    CreatorUiOpen = true
    SetNuiFocus(true, true)
    SendNUIMessage({
        type = 'openCreator',
        locale = Locale.GetCode(),
        strings = Locale.GetAll(),
        zones = DJClient.Zones,
        snapshot = snap,
        debugEnabled = DebugOverlayEnabled,
    })
end

local function closeVueCreatorUI()
    if not CreatorUiOpen then return end
    CreatorUiOpen = false
    SetNuiFocus(false, false)
    SendNUIMessage({ type = 'closeCreator' })
end

RegisterNUICallback('creator:close', function(_data, cb)
    closeVueCreatorUI()
    cb({ ok = true })
end)

RegisterNUICallback('creator:refreshSnapshot', function(_data, cb)
    local ctx, snap = fetchAdminSnapshot()
    if not ctx then
        cb({ ok = false })
        return
    end
    cb({ ok = true, snapshot = snap })
end)

RegisterNUICallback('creator:saveZone', function(data, cb)
    local res = lib.callback.await('az_djdeck:creator:saveZone', false, data)
    if res and res.ok and res.zone and res.zone.id then
        DJClient.Zones[res.zone.id] = res.zone
    end
    cb(res or { ok = false, message = 'Server neodpověděl.' })
end)

RegisterNUICallback('creator:deleteZone', function(data, cb)
    local zoneId = type(data) == 'table' and data.zoneId or nil
    local res = lib.callback.await('az_djdeck:creator:deleteZone', false, zoneId)
    cb(res or { ok = false, message = 'Server neodpověděl.' })
end)

RegisterNUICallback('creator:resetZone', function(data, cb)
    local zoneId = type(data) == 'table' and data.zoneId or nil
    local res = lib.callback.await('az_djdeck:creator:resetZone', false, zoneId)
    cb(res or { ok = false, message = 'Server neodpověděl.' })
end)

RegisterNUICallback('creator:teleportToBooth', function(data, cb)
    local ctx = lib.callback.await('az_djdeck:creator:getContext', false)
    if not ctx or not ctx.allowed then
        cb({ ok = false })
        return
    end
    local c = type(data) == 'table' and data.coords or nil
    if type(c) == 'table' and c.x and c.y and c.z then
        SetEntityCoords(PlayerPedId(), tonumber(c.x), tonumber(c.y), tonumber(c.z), false, false, false, false)
        lib.notify({ title = Locale.T('notify.creator_title'), description = Locale.T('notify.teleported_to_booth'), type = 'inform' })
    end
    cb({ ok = true })
end)

RegisterNUICallback('creator:toggleDebug', function(_data, cb)
    ExecuteCommand(Config.DebugCommand or 'djdebug')
    cb({ ok = true, debugEnabled = DebugOverlayEnabled })
end)

RegisterCommand(Config.CreatorCommand or 'djcreator', function(_src, args)
    if args and args[1] == 'ox' then
        openMainCreatorMenu()
    else
        openVueCreatorUI()
    end
end, false)

-- ============================================================================
-- Přepínatelný /djdebug overlay + 3D vizualizace pro adminy
-- ============================================================================

local function draw3DText(coords, text)
    local onScreen, sx, sy = World3dToScreen2d(coords.x, coords.y, coords.z)
    if not onScreen then return end
    SetTextScale(0.30, 0.30)
    SetTextFont(4)
    SetTextProportional(true)
    SetTextCentre(true)
    SetTextColour(255, 255, 255, 235)
    SetTextOutline()
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayText(sx, sy)
end

local function startDebugOverlayThread()
    CreateThread(function()
        local lastBucketSync = 0
        local lastNuiPush = 0
        while DebugOverlayEnabled do
            Wait(0)

            local now = GetGameTimer()
            if now - lastBucketSync > 3000 then
                lastBucketSync = now
                CreateThread(function()
                    local b = lib.callback.await('az_djdeck:getBucket', false)
                    if type(b) == 'number' then
                        DJClient.CurrentBucket = math.floor(b)
                    end
                end)
            end

            local snap = DJClient.GetPlayerSnapshot(false)
            local playerCoords = vector3(snap.coords.x, snap.coords.y, snap.coords.z)

            -- Najít nejrelevantnější aktivní / nejbližší zónu pro Vue 3 HUD
            local bestZoneTele = nil
            for _, tele in pairs(DJClient.ZoneTelemetry) do
                if not bestZoneTele then
                    bestZoneTele = tele
                elseif (tele.gain or 0) > (bestZoneTele.gain or 0) then
                    bestZoneTele = tele
                elseif (tele.gain or 0) == (bestZoneTele.gain or 0) and (tele.distance or 9999) < (bestZoneTele.distance or 9999) and (tele.distance or -1) >= 0 then
                    bestZoneTele = tele
                end
            end

            if now - lastNuiPush >= 150 then
                lastNuiPush = now
                SendNUIMessage({
                    type = 'debugState',
                    enabled = true,
                    snapshot = snap,
                    telemetry = bestZoneTele,
                })
            end

            -- 3D markery pro okolní zóny (do 90m)
            for _, zone in pairs(DJClient.Zones) do
                if zone.target and zone.target.coords then
                    local tc = vector3(zone.target.coords.x, zone.target.coords.y, zone.target.coords.z)
                    if #(playerCoords - tc) < 90.0 then
                        DrawMarker(2, tc.x, tc.y, tc.z + 0.7, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.35, 0.35, 0.35, 56, 189, 248, 200, false, true, 2, false, nil, nil, false)
                        draw3DText(vector3(tc.x, tc.y, tc.z + 1.05), ('[DJ PULT] %s (%s)'):format(zone.label, zone.mode))
                    end
                end

                for _, room in ipairs(zone.rooms or {}) do
                    if room.coords then
                        local rc = vector3(room.coords.x, room.coords.y, room.coords.z)
                        if #(playerCoords - rc) < 90.0 then
                            local r = tonumber(room.radius) or 10.0
                            DrawMarker(1, rc.x, rc.y, rc.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, r * 2.0, r * 2.0, 1.2, 34, 197, 94, 40, false, false, 2, false, nil, nil, false)
                            draw3DText(vector3(rc.x, rc.y, rc.z + 0.5), ('[ROOM] %s | R:%.0fm | G:%d%% | B:%s | Int:%s'):format(
                                room.label,
                                r,
                                math.floor((room.gain or 0) * 100 + 0.5),
                                room.bucket ~= nil and tostring(room.bucket) or '*',
                                room.interiorId ~= nil and tostring(room.interiorId) or '*'
                            ))
                        end
                    end
                end

                if zone.outdoor and zone.outdoor.enabled and zone.outdoor.coords then
                    local oc = vector3(zone.outdoor.coords.x, zone.outdoor.coords.y, zone.outdoor.coords.z)
                    if #(playerCoords - oc) < 90.0 then
                        local d = tonumber(zone.outdoor.maxDistance) or 20.0
                        DrawMarker(1, oc.x, oc.y, oc.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, d * 2.0, d * 2.0, 1.0, 249, 115, 22, 35, false, false, 2, false, nil, nil, false)
                        draw3DText(vector3(oc.x, oc.y, oc.z + 0.5), ('[OUTDOOR] %s | D:%.0fm | G:%d%% | B:%s'):format(
                            zone.outdoor.label or 'Outdoor',
                            d,
                            math.floor((zone.outdoor.maxGain or 0) * 100 + 0.5),
                            zone.outdoor.bucket ~= nil and tostring(zone.outdoor.bucket) or '*'
                        ))
                    end
                end
            end
        end

        SendNUIMessage({ type = 'debugState', enabled = false })
    end)
end

RegisterCommand(Config.DebugCommand or 'djdebug', function()
    local ctx = lib.callback.await('az_djdeck:creator:getContext', false)
    if not ctx or not ctx.allowed then
        lib.notify({
            title = Locale.T('notify.debug_title'),
            description = Locale.T('notify.debug_admin_only'),
            type = 'error',
        })
        return
    end

    DebugOverlayEnabled = not DebugOverlayEnabled
    DJClient.RebuildTargets()

    lib.notify({
        title = Locale.T('notify.debug_title'),
        description = DebugOverlayEnabled and Locale.T('notify.debug_enabled') or Locale.T('notify.debug_disabled'),
        type = DebugOverlayEnabled and 'success' or 'inform',
    })

    if DebugOverlayEnabled then
        startDebugOverlayThread()
    end
end, false)

AddEventHandler('onResourceStop', function(resourceName)
    if resourceName ~= GetCurrentResourceName() then return end
    DebugOverlayEnabled = false
    if CreatorUiOpen then
        CreatorUiOpen = false
        SetNuiFocus(false, false)
    end
    DJClient.ClearTargets()
end)
