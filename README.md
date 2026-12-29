# `az_djdeck`

Kompletní FiveM resource pro ESX kombinující **ox_target**, **ox_lib**, **NUI Web Audio Dual-Deck DJ pult**, **multi-room / hybridní interiérovou akustiku**, **in-game Creator (`/djcreator`)**, **admin debug overlay (`/djdebug`)** a **YouTube audio resolver + CORS proxy**.

---

## Hlavní funkce

- **Dual Deck A / B (Web Audio API)** izolovaný per-zone:
  - Každá DJ zóna má vlastní nezávislý Web Audio řetězec (`MediaElementAudioSourceNode` → 3-pásmový EQ `lowshelf/peaking/highshelf` → `channelGain` → equal-power `crossfadeGain` → `masterGain` → `spatialGain` → `StereoPannerNode` → `AnalyserNode`).
  - Více klubů / zón může hrát současně bez vzájemného přepisování nebo kolizí uzlů.
- **Auto-crossfade & fronta skladeb**:
  - Serverem řízený automatický plynulý crossfade před koncem skladby na druhý deck (`0–20 s`) a automatické posouvání fronty.
  - Ruční ovládání Play/Pause/Cue/Stop/Seek, 3-pásmový EQ (`-12 dB` až `+12 dB`), master volume, crossfader, pořadí fronty.
- **Multi-room & hybridní interiéry (`interior`, `3d`, `hybrid`)**:
  - Každá zóna podporuje pole místností `rooms` (`label`, `coords`, `radius`, `gain`, volitelně `bucket` a `interiorId` přes `GetInteriorFromEntity`).
  - Volitelný `outdoor` 3D bod (`enabled`, `coords`, `maxDistance`, `maxGain`, `bucket`) pro realistický únik zvuku před vchodem klubu.
  - Klient průběžně vyhodnocuje všechny platné místnosti i outdoor bod, vybírá **nejvyšší aktuální gain**, plynule ho rampuje do NUI a odesílá telemetrii (režim, název místnosti, vzdálenost, gain, pan, bucket, interiorId).
- **In-game Creator (`/djcreator`) & Debug Overlay (`/djdebug`)**:
  - Oddělená kontrola admin oprávnění (`Config.AdminGroups` nebo ACE `az_djdeck.admin`) nezávislá na DJ jobu.
  - Automatické načtení živého serverového `bucket`u (`GetPlayerRoutingBucket`), klientského `interiorId` (`GetInteriorFromEntity`), `roomKey` (`GetRoomKeyFromEntity` s fallbackem), `coords` a `heading` a jejich předvyplnění v `ox_lib` dialozích.
  - Perzistence do `data/zones.json` přes `LoadResourceFile`/`SaveResourceFile` sloučená s výchozími zónami v `config.lua` + živý broadcast `az_djdeck:syncZones` a bezpečná přestavba `ox_target` box zón (`removeZone`).

---

## Požadavky (Dependencies)

- **FiveM server** s podporou Lua 5.4 (`cerulean`)
- [`es_extended`](https://github.com/esx-framework/esx_core)
- [`ox_lib`](https://github.com/overextended/ox_lib)
- [`ox_target`](https://github.com/overextended/ox_target)
- Pro resolver (`resolver/server.js`):
  - **Node.js 18+**
  - **[`yt-dlp`](https://github.com/yt-dlp/yt-dlp)** v `PATH` (pro YouTube URL; přímé MP3/OGG/stream URL fungují i bez `yt-dlp`)

---

## Instalace

1. Zkopíruj složku `az_djdeck` do `resources/[esx]/az_djdeck` (nebo jiné složky v `resources`).
2. Přidej do `server.cfg` (za `es_extended`, `ox_lib` a `ox_target`):
   ```cfg
   ensure ox_lib
   ensure ox_target
   ensure es_extended
   ensure az_djdeck

   # Volitelné ACE oprávnění pro /djcreator a /djdebug (mimo ESX admin group)
   add_ace group.admin az_djdeck.admin allow
   ```
3. Uprav [`config.lua`](config.lua):
   - Nastav `Config.ResolverEndpoint` na adresu běžícího resolveru.
   - Nastav `Config.AllowedJobs`, `Config.AdminGroups` a případně výchozí `Config.Zones`.
4. Spusť resolver:
   ```bash
   cd az_djdeck/resolver
   # Volitelné proměnné prostředí:
   # PORT=3010 PUBLIC_BASE_URL=https://dj.tvujserver.cz YTDLP_BIN=yt-dlp
   npm start
   ```

> **Poznámka k produkčnímu nasazení resolveru:**
> Pokud server běží na VPS/dedikovaném stroji a hráči se připojují z internetu, musí být adresa vrácená v `streamUrl` dostupná z počítačů hráčů! Nastav proto proměnnou `PUBLIC_BASE_URL` (např. `https://dj.tvujserver.cz` nebo `http://<IP_SERVERU>:3010`) a v `config.lua` nastav odpovídající `Config.ResolverEndpoint`.

---

## Ovládání ve hře

| Akce / Příkaz | Oprávnění | Popis |
|---|---|---|
| `ox_target` na DJ pultu | `Config.AllowedJobs` / per-zone `jobs` (nebo admin při `Config.AllowAdminsAsDJ`) | Otevře NUI Web Audio DJ Deck |
| `ESC` / tlačítko `✕` | kdokoliv s otevřeným UI | Zavře NUI bez zastavení hudby |
| `/djcreator` | `Config.AdminGroups` nebo ACE `az_djdeck.admin` | Otevře Vue 3 Creator pro zóny, místnosti, outdoor body a pulty (`/djcreator ox` pro klasické `ox_lib` menu) |
| `/djdebug` | `Config.AdminGroups` nebo ACE `az_djdeck.admin` | Zapne/vypne Vue 3 debug HUD overlay + 3D vizualizaci místností, outdoor bodů a pultů |

---

## Akustické režimy zón

1. **`interior`**
   - Vyhodnocuje pouze pole `rooms` (`outdoor` se ignoruje).
   - Každá místnost kontroluje `bucket` (pokud je nastaven), `interiorId` (pokud je `> 0`) a vzdálenost vůči `radius`.
   - Uvnitř prvních 85 % poloměru drží plný `room.gain`, na okraji (85–100 %) plynule sjíždí k `0.0`.
2. **`3d`**
   - Vyhodnocuje `rooms` i volitelný `outdoor` pomocí 3D útlumu vzdáleností (`(1 - dist/maxDist)^1.6`) a stereo panningu podle orientace kamery.
3. **`hybrid`**
   - `rooms` fungují v interiérovém režimu (čistý klubový zvuk v místnostech).
   - `outdoor` funguje v 3D režimu před vchodem (únik zvuku na ulici se stereo panningem).
   - Klient vždy zvolí nejvyšší platný gain ze všech zdrojů a plynule ho rampuje.

---

## Struktura souborů

```text
az_djdeck/
├── fxmanifest.lua
├── config.lua
├── README.md
├── data/
│   └── zones.json
├── server/
│   ├── creator.lua
│   └── main.lua
├── client/
│   ├── main.lua
│   └── creator.lua
├── html/                      # Sestavený produkční Vue 3 build (Vite -> IIFE)
│   ├── index.html
│   ├── dj.css
│   └── dj.js
├── web/                       # Zdrojové soubory Vue 3 UI (Vite + SFC)
│   ├── package.json
│   ├── vite.config.js
│   ├── index.html
│   └── src/
│       ├── main.js
│       ├── App.vue
│       ├── audio/AudioManager.js
│       ├── services/nui.js
│       ├── styles/base.css
│       └── components/
│           ├── DjDeckConsole.vue
│           ├── TelemetryBar.vue
│           ├── DeckPanel.vue
│           ├── CenterMixer.vue
│           ├── QueuePanel.vue
│           ├── CreatorPanel.vue
│           └── DebugOverlay.vue
└── resolver/
    ├── package.json
    └── server.js
```

---

## Známá omezení a rizika

1. **YouTube ToS, expirace URL a rate-limity (Resolver)**
   - Stahování / proxování YouTube audio streamů může porušovat YouTube Terms of Service a autorská práva.
   - YouTube může blokovat IP adresy datových center (HTTP 429 / požadavek na přihlášení), podepsané stream URL po několika hodinách expirují a `yt-dlp` je nutné pravidelně aktualizovat.
   - Proxování streamů přes `/stream/:token` spotřebovává odchozí šířku pásma resolveru podle počtu posluchačů.
2. **Časový drift mezi hráči**
   - Každý klient přehrává HTML5 `<audio>` stream nezávisle přes vlastní síťové připojení (různý buffering a latence).
   - Skript drží autoritativní čas na serveru a jemně dosynchronizuje pozici při odchylce větší než `Config.SyncDriftThresholdSec` (výchozí `2.0 s`), nelze však garantovat synchronizaci na milisekundy (beat-perfect sync mezi dvěma počítači).
3. **CEF Autoplay politika**
   - FiveM CEF může při prvním spuštění držet `AudioContext` ve stavu `suspended` nebo blokovat `audio.play()` bez uživatelské interakce.
   - NUI automaticky volá `AudioContext.resume()` při otevření pultu a zobrazuje tlačítko **Aktivovat zvuk**, pokud prohlížeč přehrávání pozastavil; posluchači, kteří ještě nikdy neklikli v NUI, mohou v některých sestaveních FiveM vyžadovat první uživatelskou interakci.
4. **Velké MLO a přechodové interiéry**
   - Pokud má MLO více pod-místností se stejným `interiorId`, doporučujeme rozdělit klub do více `rooms` s různým `radius` a `gain` (např. Hlavní parket `1.0`, VIP `0.70`, Chodba `0.40`).
   - Při smazání výchozí zóny z `config.lua` v Creatoru se do `data/zones.json` zapíše tombstone (`{ "__deleted": true }`), aby se zóna po restartu nevrátila.
