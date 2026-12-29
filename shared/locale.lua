Locale = {}

local RESOURCE_NAME = GetCurrentResourceName()
local ActiveLocale = 'cs'
local ActiveStrings = {}
local FallbackStrings = {}

local function loadJsonLocale(code)
    if type(code) ~= 'string' or code == '' then return nil end
    local raw = LoadResourceFile(RESOURCE_NAME, ('locales/%s.json'):format(code))
    if not raw or raw == '' then return nil end
    local ok, decoded = pcall(json.decode, raw)
    if ok and type(decoded) == 'table' then
        return decoded
    end
    print(('^1[az_djdeck] Failed to parse locales/%s.json^7'):format(code))
    return nil
end

local function deepLookup(tbl, path)
    if type(tbl) ~= 'table' or type(path) ~= 'string' then return nil end
    local cur = tbl
    for part in path:gmatch('[^%.]+') do
        if type(cur) ~= 'table' then return nil end
        cur = cur[part]
    end
    if type(cur) == 'string' then
        return cur
    end
    return nil
end

local function deepMerge(base, override)
    local out = {}
    if type(base) == 'table' then
        for k, v in pairs(base) do
            out[k] = type(v) == 'table' and deepMerge(v, nil) or v
        end
    end
    if type(override) == 'table' then
        for k, v in pairs(override) do
            if type(v) == 'table' and type(out[k]) == 'table' then
                out[k] = deepMerge(out[k], v)
            elseif type(v) == 'table' then
                out[k] = deepMerge(v, nil)
            else
                out[k] = v
            end
        end
    end
    return out
end

function Locale.Init(localeCode)
    ActiveLocale = tostring(localeCode or (Config and Config.Locale) or 'cs'):lower()
    FallbackStrings = loadJsonLocale('en') or {}
    local loaded = loadJsonLocale(ActiveLocale)
    if not loaded then
        print(('^3[az_djdeck] Locale "%s" not found in locales/, falling back to "en".^7'):format(ActiveLocale))
        ActiveStrings = FallbackStrings
    else
        ActiveStrings = deepMerge(FallbackStrings, loaded)
    end
end

function Locale.GetCode()
    return ActiveLocale
end

function Locale.GetAll()
    return ActiveStrings
end

function Locale.T(key, ...)
    local str = deepLookup(ActiveStrings, key) or deepLookup(FallbackStrings, key) or key
    if select('#', ...) > 0 then
        local ok, formatted = pcall(string.format, str, ...)
        if ok then return formatted end
    end
    return str
end

Locale.Init(Config and Config.Locale or 'cs')
