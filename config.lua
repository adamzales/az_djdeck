Config = {}

-- Aktivní jazyk překladu (odpovídá souboru locales/<jazyk>.json, např. 'cs' nebo 'en')
Config.Locale = 'cs'

-- Zapne dodatečné logování do konzole
Config.Debug = false

-- Endpoint pro převod YouTube / stream URL na přehrávatelný audio stream + metadata
-- V produkci nastavte veřejnou URL resolveru (pokud klienti přehrávají přes proxy /stream)
Config.ResolverEndpoint = 'http://127.0.0.1:3010/resolve'

-- Timeout HTTP požadavku na resolver (ms)
Config.ResolverTimeoutMs = 15000

-- Výchozí nastavení přehrávání a synchronizace
Config.DefaultMasterVolume = 0.80
Config.DefaultAutoCrossfadeSec = 8.0
Config.AudioUpdateIntervalMs = 150     -- Interval výpočtu prostorového gainu na klientovi (ms)
Config.GainRampSeconds = 0.25          -- Plynulá rampa hlasitosti/panningu v Web Audio (s)
Config.SyncDriftThresholdSec = 2.0     -- Maximální povolený drift před jemným dosynchronizováním (s)
Config.BucketPollIntervalMs = 2000     -- Interval kontroly změny routing bucketu na serveru (ms)

-- Limity pro mixážní pult, EQ, frontu a Creator
Config.Limits = {
    eqMinDb = -12.0,
    eqMaxDb = 12.0,
    crossfadeMin = 0.0,                -- 0.0 = Deck A, 0.5 = Střed, 1.0 = Deck B
    crossfadeMax = 1.0,
    autoCrossfadeMinSec = 0.0,
    autoCrossfadeMaxSec = 20.0,
    volumeMin = 0.0,
    volumeMax = 1.0,
    maxQueueLength = 30,
    maxRoomsPerZone = 16,
    minRoomRadius = 1.5,
    maxRoomRadius = 150.0,
    minOutdoorDistance = 2.0,
    maxOutdoorDistance = 120.0,
}

-- Výchozí povolené ESX joby a minimální grade pro ovládání DJ pultu
-- Lze přepsat individuálně u každé zóny v poli `jobs`
Config.AllowedJobs = {
    ['dj'] = 0,
    ['bahama'] = 1,
    ['unicorn'] = 1,
    ['tequilala'] = 1,
    ['galaxy'] = 1,
}

-- Pokud je true, admini mohou ovládat DJ pulty i bez DJ jobu
Config.AllowAdminsAsDJ = true

-- Oprávnění pro /djcreator a /djdebug (oddělené od DJ jobu)
Config.AdminGroups = {
    ['admin'] = true,
    ['superadmin'] = true,
    ['owner'] = true,
}

-- Volitelné FiveM ACE oprávnění (např. `add_ace group.admin az_djdeck.admin allow`)
Config.AdminAce = 'az_djdeck.admin'

-- Příkazy pro administrátory
Config.CreatorCommand = 'djcreator'
Config.DebugCommand = 'djdebug'

-- Výchozí rozměry ox_target box zóny pro pult
Config.TargetDefaultSize = { x = 1.8, y = 1.0, z = 1.4 }
Config.TargetDefaultDistance = 2.5

-- Výchozí zóny (slučují se s uloženými zónami v data/zones.json)
-- Režimy:
--   'interior' : hodnotí pouze `rooms` (plný gain uvnitř místnosti + jemný dojezd na okraji, volitelně bucket + interiorId)
--   '3d'       : 3D útlum vzdáleností pro `rooms` i `outdoor` + stereo panning
--   'hybrid'   : `rooms` fungují jako interiér + `outdoor` zajišťuje 3D únik zvuku před vchodem
Config.Zones = {
    ['bahama_mamas'] = {
        id = 'bahama_mamas',
        label = 'Bahama Mamas',
        mode = 'hybrid',
        target = {
            coords = { x = -1381.95, y = -616.23, z = 31.50 },
            size = { x = 1.8, y = 1.0, z = 1.4 },
            rotation = 303.0,
            distance = 2.5,
        },
        jobs = nil, -- nil = použije Config.AllowedJobs
        rooms = {
            {
                id = 'main_floor',
                label = 'Hlavní parket',
                coords = { x = -1387.80, y = -618.40, z = 30.82 },
                radius = 24.0,
                gain = 1.0,
                bucket = 0,
                interiorId = nil, -- Lze doplnit přes /djcreator (GetInteriorFromEntity)
            },
            {
                id = 'vip_lounge',
                label = 'VIP Lounge',
                coords = { x = -1395.40, y = -605.10, z = 30.32 },
                radius = 12.0,
                gain = 0.70,
                bucket = 0,
                interiorId = nil,
            },
        },
        outdoor = {
            enabled = true,
            label = 'Před vchodem',
            coords = { x = -1388.76, y = -586.62, z = 30.22 },
            maxDistance = 32.0,
            maxGain = 0.42,
            bucket = 0,
        },
    },

    ['vanilla_unicorn'] = {
        id = 'vanilla_unicorn',
        label = 'Vanilla Unicorn',
        mode = 'interior',
        target = {
            coords = { x = 120.52, y = -1281.46, z = 29.48 },
            size = { x = 1.6, y = 1.0, z = 1.3 },
            rotation = 30.0,
            distance = 2.5,
        },
        jobs = {
            ['dj'] = 0,
            ['unicorn'] = 0,
        },
        rooms = {
            {
                id = 'main_stage',
                label = 'Hlavní sál',
                coords = { x = 114.20, y = -1288.60, z = 28.26 },
                radius = 20.0,
                gain = 1.0,
                bucket = 0,
                interiorId = nil,
            },
            {
                id = 'back_rooms',
                label = 'Soukromé boxy',
                coords = { x = 112.90, y = -1304.20, z = 28.26 },
                radius = 10.0,
                gain = 0.55,
                bucket = 0,
                interiorId = nil,
            },
        },
        outdoor = {
            enabled = false,
            label = 'Vchod',
            coords = { x = 128.40, y = -1298.80, z = 29.23 },
            maxDistance = 18.0,
            maxGain = 0.30,
            bucket = 0,
        },
    },

    ['del_perro_stage'] = {
        id = 'del_perro_stage',
        label = 'Del Perro Beach Stage',
        mode = '3d',
        target = {
            coords = { x = -1626.80, y = -1055.20, z = 13.02 },
            size = { x = 2.0, y = 1.2, z = 1.4 },
            rotation = 230.0,
            distance = 2.5,
        },
        jobs = nil,
        rooms = {
            {
                id = 'beach_stage',
                label = 'Plážová stage',
                coords = { x = -1626.80, y = -1055.20, z = 13.02 },
                radius = 45.0,
                gain = 1.0,
                bucket = 0,
                interiorId = nil,
            },
        },
        outdoor = {
            enabled = false,
            label = 'Okolí stage',
            coords = { x = -1626.80, y = -1055.20, z = 13.02 },
            maxDistance = 55.0,
            maxGain = 0.50,
            bucket = 0,
        },
    },
}
