DJServer = DJServer or {}

local ESX = DJServer.ESX or exports['es_extended']:getSharedObject()

local ZoneStates = {}
local PlayerBuckets = {}
local TrackSeq = 0

local function nowSec()
    return GetGameTimer() / 1000.0
end

local function clamp(val, minVal, maxVal)
    val = tonumber(val) or minVal
    if val < minVal then return minVal end
    if val > maxVal then return maxVal end
    return val
end

local function nextTrackId()
    TrackSeq = TrackSeq + 1
    return ('trk_%d_%d'):format(os.time(), TrackSeq)
end

local function createEmptyDeck()
    return {
        track = nil,
        playing = false,
        startedAt = 0.0,
        pausedAt = 0.0,
        volume = 1.0,
        eq = {
            low = 0.0,
            mid = 0.0,
            high = 0.0,
        },
    }
end

function DJServer.EnsureZoneState(zoneId)
    if not zoneId or not DJServer.Zones[zoneId] then return nil end
    if not ZoneStates[zoneId] then
        ZoneStates[zoneId] = {
            zoneId = zoneId,
            activeDeck = 'A',
            crossfader = 0.0, -- 0.0 = Deck A, 0.5 = Střed, 1.0 = Deck B
            autoCrossfadeSec = Config.DefaultAutoCrossfadeSec,
            masterVolume = Config.DefaultMasterVolume,
            decks = {
                A = createEmptyDeck(),
                B = createEmptyDeck(),
            },
            queue = {},
            autoFadeTriggeredFor = nil,
            crossfadeTransition = nil,
            updatedAt = nowSec(),
        }
    end
    return ZoneStates[zoneId]
end

function DJServer.RemoveZoneState(zoneId)
    ZoneStates[zoneId] = nil
end

-- Inicializace runtime stavů pro všechny načtené zóny
for zoneId in pairs(DJServer.Zones) do
    DJServer.EnsureZoneState(zoneId)
end

function DJServer.CanUseDJ(src, zoneId)
    if not src or src <= 0 then return false, Locale.T('server.invalid_player') end

    local zone = DJServer.Zones[zoneId]
    if not zone then return false, Locale.T('server.zone_not_found') end

    if Config.AllowAdminsAsDJ and DJServer.IsAdmin(src) then
        return true
    end

    local xPlayer = ESX.GetPlayerFromId(src)
    if not xPlayer or not xPlayer.job then
        return false, Locale.T('server.esx_job_error')
    end

    local allowedJobs = (type(zone.jobs) == 'table' and next(zone.jobs) ~= nil) and zone.jobs or Config.AllowedJobs
    local reqGrade = allowedJobs[xPlayer.job.name]
    if reqGrade == nil then
        return false, Locale.T('server.job_not_allowed')
    end

    if (tonumber(xPlayer.job.grade) or 0) < reqGrade then
        return false, Locale.T('server.grade_required', reqGrade)
    end

    return true
end

local function computeDeckPosition(deck, currentTime)
    if not deck or not deck.track then return 0.0 end
    local pos = deck.pausedAt or 0.0
    if deck.playing then
        pos = math.max(0.0, currentTime - (deck.startedAt or currentTime))
    end
    local dur = tonumber(deck.track.duration) or 0.0
    if dur > 0.0 and pos > dur then
        pos = dur
    end
    return pos
end

local function serializeDeck(deck, currentTime)
    return {
        track = deck.track,
        playing = deck.playing,
        position = computeDeckPosition(deck, currentTime),
        volume = deck.volume,
        eq = {
            low = deck.eq.low,
            mid = deck.eq.mid,
            high = deck.eq.high,
        },
    }
end

local function serializeZoneState(zoneId)
    local state = DJServer.EnsureZoneState(zoneId)
    if not state then return nil end

    local currentTime = nowSec()
    local transition = nil
    if state.crossfadeTransition then
        local elapsed = currentTime - state.crossfadeTransition.startedAt
        local remaining = state.crossfadeTransition.durationSec - elapsed
        if remaining > 0.05 then
            local progress = clamp(elapsed / state.crossfadeTransition.durationSec, 0.0, 1.0)
            local currentVal = state.crossfadeTransition.from + (state.crossfadeTransition.to - state.crossfadeTransition.from) * progress
            transition = {
                from = currentVal,
                to = state.crossfadeTransition.to,
                durationSec = remaining,
            }
        else
            state.crossfadeTransition = nil
        end
    end

    return {
        zoneId = state.zoneId,
        activeDeck = state.activeDeck,
        crossfader = state.crossfader,
        autoCrossfadeSec = state.autoCrossfadeSec,
        masterVolume = state.masterVolume,
        crossfadeTransition = transition,
        decks = {
            A = serializeDeck(state.decks.A, currentTime),
            B = serializeDeck(state.decks.B, currentTime),
        },
        queue = state.queue,
    }
end

function DJServer.BroadcastZoneState(zoneId, target)
    local payload = serializeZoneState(zoneId)
    if not payload then return end
    TriggerClientEvent('az_djdeck:syncDeckState', target or -1, zoneId, payload)
end

local function startDeck(deck, startPosition, currentTime)
    if not deck or not deck.track then return false end
    local dur = tonumber(deck.track.duration) or 0.0
    local pos = math.max(0.0, tonumber(startPosition) or 0.0)
    if dur > 0.0 and pos >= dur then
        pos = 0.0
    end
    deck.playing = true
    deck.pausedAt = pos
    deck.startedAt = currentTime - pos
    return true
end

local function pauseDeck(deck, currentTime)
    if not deck then return end
    if deck.playing then
        deck.pausedAt = computeDeckPosition(deck, currentTime)
        deck.playing = false
    end
end

local function stopDeck(deck)
    if not deck then return end
    deck.playing = false
    deck.pausedAt = 0.0
    deck.startedAt = 0.0
end

local function loadTrackToDeck(state, deckKey, track, autoplay, currentTime)
    local deck = state.decks[deckKey]
    if not deck then return false end
    deck.track = track
    deck.pausedAt = 0.0
    deck.playing = false
    deck.startedAt = 0.0

    if state.activeDeck == deckKey then
        state.autoFadeTriggeredFor = nil
    end

    if autoplay then
        startDeck(deck, 0.0, currentTime)
    end
    return true
end

local function triggerCrossfadeToNext(state, currentTime, overrideDurationSec)
    if #state.queue == 0 then return false end

    local nextTrack = table.remove(state.queue, 1)
    local fromDeckKey = state.activeDeck
    local toDeckKey = (fromDeckKey == 'A') and 'B' or 'A'
    local targetCrossfader = (toDeckKey == 'A') and 0.0 or 1.0
    local fadeSec = overrideDurationSec or state.autoCrossfadeSec

    loadTrackToDeck(state, toDeckKey, nextTrack, true, currentTime)

    if fadeSec and fadeSec >= 0.5 then
        state.crossfadeTransition = {
            from = state.crossfader,
            to = targetCrossfader,
            durationSec = fadeSec,
            startedAt = currentTime,
        }
    else
        state.crossfadeTransition = nil
        stopDeck(state.decks[fromDeckKey])
    end

    state.activeDeck = toDeckKey
    state.crossfader = targetCrossfader
    state.autoFadeTriggeredFor = nil
    state.updatedAt = currentTime
    return true
end

-- Počáteční data pro klienta při připojení nebo restartu resource
lib.callback.register('az_djdeck:getInitialData', function(source)
    local bucket = DJServer.GetPlayerBucket(source)
    PlayerBuckets[source] = bucket

    local states = {}
    for zoneId in pairs(DJServer.Zones) do
        states[zoneId] = serializeZoneState(zoneId)
    end

    return {
        zones = DJServer.Zones,
        states = states,
        bucket = bucket,
        isAdmin = DJServer.IsAdmin(source),
    }
end)

-- Ověření oprávnění otevřít DJ pult
lib.callback.register('az_djdeck:canUseDeck', function(source, zoneId)
    local allowed, reason = DJServer.CanUseDJ(source, zoneId)
    return {
        allowed = allowed,
        reason = reason,
        isAdmin = DJServer.IsAdmin(source),
    }
end)

-- Resolve YouTube / stream URL přes Config.ResolverEndpoint a zařazení do fronty / načtení na deck
lib.callback.register('az_djdeck:resolveAndAdd', function(source, payload)
    if type(payload) ~= 'table' then
        return { ok = false, message = Locale.T('server.invalid_request') }
    end

    local zoneId = payload.zoneId
    local allowed, reason = DJServer.CanUseDJ(source, zoneId)
    if not allowed then
        return { ok = false, message = reason or Locale.T('notify.no_dj_permission') }
    end

    local url = tostring(payload.url or ''):gsub('^%s+', ''):gsub('%s+$', '')
    if not url:match('^https?://') then
        return { ok = false, message = Locale.T('server.invalid_url') }
    end

    local state = DJServer.EnsureZoneState(zoneId)
    if not state then
        return { ok = false, message = Locale.T('server.zone_not_found') }
    end

    local targetDeck = payload.targetDeck
    if targetDeck ~= 'A' and targetDeck ~= 'B' then
        targetDeck = nil
        if #state.queue >= Config.Limits.maxQueueLength then
            return { ok = false, message = Locale.T('server.queue_full', Config.Limits.maxQueueLength) }
        end
    end

    local xPlayer = ESX.GetPlayerFromId(source)
    local requester = (xPlayer and xPlayer.getName and xPlayer.getName()) or GetPlayerName(source) or 'DJ'

    local p = promise.new()
    local settled = false

    SetTimeout(Config.ResolverTimeoutMs or 15000, function()
        if not settled then
            settled = true
            p:resolve({ ok = false, message = Locale.T('server.resolver_timeout') })
        end
    end)

    PerformHttpRequest(
        Config.ResolverEndpoint,
        function(statusCode, responseBody, _headers)
            if settled then return end
            settled = true

            if statusCode ~= 200 or not responseBody or responseBody == '' then
                local errMsg = Locale.T('server.resolver_http_error', tostring(statusCode))
                if responseBody and responseBody ~= '' then
                    local okJson, parsedErr = pcall(json.decode, responseBody)
                    if okJson and type(parsedErr) == 'table' and parsedErr.error then
                        errMsg = tostring(parsedErr.error)
                    end
                end
                p:resolve({ ok = false, message = errMsg })
                return
            end

            local okJson, data = pcall(json.decode, responseBody)
            if not okJson or type(data) ~= 'table' or not data.streamUrl then
                p:resolve({ ok = false, message = Locale.T('server.resolver_invalid_response') })
                return
            end

            local track = {
                id = nextTrackId(),
                title = tostring(data.title or Locale.T('common.unknown_track')),
                author = tostring(data.author or Locale.T('common.unknown_artist')),
                url = url,
                streamUrl = tostring(data.streamUrl),
                duration = math.max(0.0, tonumber(data.duration) or 0.0),
                thumbnail = data.thumbnail and tostring(data.thumbnail) or nil,
                requestedBy = requester,
            }

            local currentTime = nowSec()
            if targetDeck then
                local autoplay = payload.autoplay ~= false
                loadTrackToDeck(state, targetDeck, track, autoplay, currentTime)
                local otherDeck = (targetDeck == 'A') and 'B' or 'A'
                if not state.decks[otherDeck].playing then
                    state.activeDeck = targetDeck
                    state.crossfader = (targetDeck == 'A') and 0.0 or 1.0
                    state.crossfadeTransition = nil
                end
            else
                state.queue[#state.queue + 1] = track
            end

            state.updatedAt = currentTime
            DJServer.BroadcastZoneState(zoneId, -1)

            p:resolve({
                ok = true,
                message = targetDeck
                    and Locale.T('server.loaded_to_deck', targetDeck, track.title)
                    or Locale.T('server.added_to_queue', track.title),
                track = track,
            })
        end,
        'POST',
        json.encode({ url = url }),
        { ['Content-Type'] = 'application/json' }
    )

    return Citizen.Await(p)
end)

-- Ovládání mixážního pultu (Deck A/B, EQ, crossfader, fronta)
RegisterNetEvent('az_djdeck:deckAction', function(data)
    local src = source
    if type(data) ~= 'table' then return end

    local zoneId = data.zoneId
    local allowed = DJServer.CanUseDJ(src, zoneId)
    if not allowed then return end

    local state = DJServer.EnsureZoneState(zoneId)
    if not state then return end

    local action = tostring(data.action or '')
    local deckKey = (data.deck == 'B') and 'B' or 'A'
    local deck = state.decks[deckKey]
    local currentTime = nowSec()
    local changed = false

    if action == 'play' then
        if not deck.track and #state.queue > 0 then
            local nextTrack = table.remove(state.queue, 1)
            loadTrackToDeck(state, deckKey, nextTrack, true, currentTime)
            changed = true
        elseif deck.track and not deck.playing then
            startDeck(deck, deck.pausedAt, currentTime)
            changed = true
        end
    elseif action == 'pause' then
        if deck.playing then
            pauseDeck(deck, currentTime)
            changed = true
        end
    elseif action == 'togglePlay' then
        if deck.playing then
            pauseDeck(deck, currentTime)
            changed = true
        else
            if not deck.track and #state.queue > 0 then
                local nextTrack = table.remove(state.queue, 1)
                loadTrackToDeck(state, deckKey, nextTrack, true, currentTime)
                changed = true
            elseif deck.track then
                startDeck(deck, deck.pausedAt, currentTime)
                changed = true
            end
        end
    elseif action == 'stop' then
        stopDeck(deck)
        changed = true
    elseif action == 'cue' then
        if deck.track then
            deck.playing = false
            deck.pausedAt = 0.0
            deck.startedAt = 0.0
            changed = true
        end
    elseif action == 'seek' then
        if deck.track then
            local dur = tonumber(deck.track.duration) or 0.0
            local targetPos = math.max(0.0, tonumber(data.value) or 0.0)
            if dur > 0.0 then
                targetPos = math.min(targetPos, dur)
            end
            if deck.playing then
                startDeck(deck, targetPos, currentTime)
            else
                deck.pausedAt = targetPos
            end
            if state.activeDeck == deckKey then
                state.autoFadeTriggeredFor = nil
            end
            changed = true
        end
    elseif action == 'setDeckVolume' then
        deck.volume = clamp(data.value, Config.Limits.volumeMin, Config.Limits.volumeMax)
        changed = true
    elseif action == 'setEq' then
        if type(data.value) == 'table' then
            if data.value.band then
                local band = tostring(data.value.band)
                if band == 'low' or band == 'mid' or band == 'high' then
                    deck.eq[band] = clamp(data.value.db, Config.Limits.eqMinDb, Config.Limits.eqMaxDb)
                    changed = true
                end
            else
                if data.value.low ~= nil then
                    deck.eq.low = clamp(data.value.low, Config.Limits.eqMinDb, Config.Limits.eqMaxDb)
                end
                if data.value.mid ~= nil then
                    deck.eq.mid = clamp(data.value.mid, Config.Limits.eqMinDb, Config.Limits.eqMaxDb)
                end
                if data.value.high ~= nil then
                    deck.eq.high = clamp(data.value.high, Config.Limits.eqMinDb, Config.Limits.eqMaxDb)
                end
                changed = true
            end
        end
    elseif action == 'resetEq' then
        deck.eq.low = 0.0
        deck.eq.mid = 0.0
        deck.eq.high = 0.0
        changed = true
    elseif action == 'setMasterVolume' then
        state.masterVolume = clamp(data.value, Config.Limits.volumeMin, Config.Limits.volumeMax)
        changed = true
    elseif action == 'setCrossfader' then
        local cf = clamp(data.value, Config.Limits.crossfadeMin, Config.Limits.crossfadeMax)
        state.crossfader = cf
        state.crossfadeTransition = nil
        if cf <= 0.45 then
            state.activeDeck = 'A'
        elseif cf >= 0.55 then
            state.activeDeck = 'B'
        end
        changed = true
    elseif action == 'setActiveDeck' then
        state.activeDeck = deckKey
        state.crossfader = (deckKey == 'A') and 0.0 or 1.0
        state.crossfadeTransition = nil
        changed = true
    elseif action == 'setAutoCrossfade' then
        state.autoCrossfadeSec = clamp(data.value, Config.Limits.autoCrossfadeMinSec, Config.Limits.autoCrossfadeMaxSec)
        changed = true
    elseif action == 'loadFromQueue' then
        local idx = tonumber(data.index)
        if not idx and data.trackId then
            for i, item in ipairs(state.queue) do
                if item.id == data.trackId then
                    idx = i
                    break
                end
            end
        end
        if idx and state.queue[idx] then
            local track = table.remove(state.queue, idx)
            loadTrackToDeck(state, deckKey, track, data.autoplay ~= false, currentTime)
            changed = true
        end
    elseif action == 'removeQueueItem' then
        local idx = tonumber(data.index)
        if not idx and data.trackId then
            for i, item in ipairs(state.queue) do
                if item.id == data.trackId then
                    idx = i
                    break
                end
            end
        end
        if idx and state.queue[idx] then
            table.remove(state.queue, idx)
            changed = true
        end
    elseif action == 'moveQueueItem' then
        local idx = tonumber(data.index)
        local dir = tonumber(data.direction) or 0
        if idx and state.queue[idx] and (dir == -1 or dir == 1) then
            local targetIdx = idx + dir
            if targetIdx >= 1 and targetIdx <= #state.queue then
                state.queue[idx], state.queue[targetIdx] = state.queue[targetIdx], state.queue[idx]
                changed = true
            end
        end
    elseif action == 'clearQueue' then
        if #state.queue > 0 then
            state.queue = {}
            changed = true
        end
    elseif action == 'skipNext' then
        if #state.queue > 0 then
            if state.autoCrossfadeSec > 0 and state.decks[state.activeDeck].playing then
                triggerCrossfadeToNext(state, currentTime, math.min(state.autoCrossfadeSec, 4.0))
            else
                local nextTrack = table.remove(state.queue, 1)
                loadTrackToDeck(state, state.activeDeck, nextTrack, true, currentTime)
            end
            changed = true
        end
    end

    if changed then
        state.updatedAt = currentTime
        DJServer.BroadcastZoneState(zoneId, -1)
    end
end)

-- Hlášení konce skladby od klienta (pro streamy bez známé délky duration == 0)
RegisterNetEvent('az_djdeck:deckEnded', function(zoneId, deckKey, trackId)
    local state = ZoneStates[zoneId]
    if not state then return end
    if deckKey ~= 'A' and deckKey ~= 'B' then return end

    local deck = state.decks[deckKey]
    if not deck or not deck.playing or not deck.track then return end
    if deck.track.id ~= trackId then return end
    if (tonumber(deck.track.duration) or 0) > 0 then return end

    local currentTime = nowSec()
    stopDeck(deck)

    if state.activeDeck == deckKey and #state.queue > 0 then
        local nextTrack = table.remove(state.queue, 1)
        loadTrackToDeck(state, deckKey, nextTrack, true, currentTime)
    end

    state.updatedAt = currentTime
    DJServer.BroadcastZoneState(zoneId, -1)
end)

-- Auto-crossfade & auto-advance smyčka na serveru
CreateThread(function()
    while true do
        Wait(500)
        local currentTime = nowSec()

        for zoneId, state in pairs(ZoneStates) do
            local changed = false

            -- 1. Kontrola auto-crossfade před koncem skladby na aktivním decku
            local activeDeck = state.decks[state.activeDeck]
            if activeDeck and activeDeck.playing and activeDeck.track then
                local dur = tonumber(activeDeck.track.duration) or 0.0
                if dur > 0.0 and state.autoCrossfadeSec > 0.0 and #state.queue > 0 then
                    local elapsed = computeDeckPosition(activeDeck, currentTime)
                    local remaining = dur - elapsed
                    if remaining <= state.autoCrossfadeSec and remaining > 0.4 and state.autoFadeTriggeredFor ~= activeDeck.track.id then
                        state.autoFadeTriggeredFor = activeDeck.track.id
                        local fadeWindow = math.max(1.0, math.min(remaining, state.autoCrossfadeSec))
                        if triggerCrossfadeToNext(state, currentTime, fadeWindow) then
                            changed = true
                        end
                    end
                end
            end

            -- 2. Kontrola doběhnutí skladby na obou decích
            for _, key in ipairs({ 'A', 'B' }) do
                local deck = state.decks[key]
                if deck and deck.playing and deck.track then
                    local dur = tonumber(deck.track.duration) or 0.0
                    if dur > 0.0 then
                        local rawElapsed = currentTime - (deck.startedAt or currentTime)
                        if rawElapsed >= dur + 0.5 then
                            stopDeck(deck)
                            if state.activeDeck == key and #state.queue > 0 then
                                local nextTrack = table.remove(state.queue, 1)
                                loadTrackToDeck(state, key, nextTrack, true, currentTime)
                            end
                            changed = true
                        end
                    end
                end
            end

            if changed then
                state.updatedAt = currentTime
                DJServer.BroadcastZoneState(zoneId, -1)
            end
        end
    end
end)

-- Sledování změn routing bucketu hráčů pro multi-room filtrování na klientovi
CreateThread(function()
    while true do
        Wait(Config.BucketPollIntervalMs or 2000)
        for _, playerIdStr in ipairs(GetPlayers()) do
            local src = tonumber(playerIdStr)
            if src then
                local bucket = DJServer.GetPlayerBucket(src)
                if PlayerBuckets[src] ~= bucket then
                    PlayerBuckets[src] = bucket
                    TriggerClientEvent('az_djdeck:updateBucket', src, bucket)
                end
            end
        end
    end
end)

AddEventHandler('playerDropped', function()
    PlayerBuckets[source] = nil
end)
