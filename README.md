# `az_djdeck`

> **Jazyk / Language:** [🇨🇿 Česky](#cz-česká-dokumentace) | [🇬🇧 English](#en-english-documentation)

Kompletní FiveM resource pro **ESX** kombinující **ox_target**, **ox_lib**, **Vue 3 Web Audio Dual-Deck DJ pult**, **multi-room / hybridní interiéry**, **in-game Creator (`/djcreator`)**, **admin debug overlay (`/djdebug`)**, **JSON překlady (`locales/*.json`)** a **YouTube audio resolver + CORS proxy**.

Complete FiveM resource for **ESX** combining **ox_target**, **ox_lib**, **Vue 3 Web Audio Dual-Deck DJ console**, **multi-room / hybrid interiors**, **in-game Creator (`/djcreator`)**, **admin debug overlay (`/djdebug`)**, **JSON localization (`locales/*.json`)**, and a **YouTube audio resolver + CORS proxy**.

### Náhled / Preview

![AZ DJ Deck — Dual-Deck Web Audio Console](docs/previews/dj-deck.png)

| In-Game Creator — Zóna & `ox_target` / General & Booth | In-Game Creator — Multi-room interiéry / Multi-Room Interiors |
| :---: | :---: |
| ![Creator — General](docs/previews/creator-general.png) | ![Creator — Multi-Room](docs/previews/creator-rooms.png) |
| **In-Game Creator — Outdoor 3D únik zvuku / Outdoor 3D Bleed** | **Debug HUD Overlay (`/djdebug`)** |
| ![Creator — Outdoor 3D](docs/previews/creator-outdoor.png) | ![Debug HUD Overlay](docs/previews/debug-overlay.png) |

---

<a id="cz-česká-dokumentace"></a>
## 🇨🇿 Česká dokumentace

> [!IMPORTANT]
> **VYŽADUJE VPS (NE BĚŽNÝ GAMEHOSTING)!**
>
> Tento script ke svému fungování vyžaduje vlastní **VPS / dedikovaný server** (nebo alespoň samostatné VPS / Docker host pro běh resolveru), protože využívá externí službu **`resolver/server.js`** (**Node.js 18+** nebo **Docker**), která:
> - spouští systémový nástroj **`yt-dlp`** pro extrakci YouTube audio streamů a metadat,
> - funguje jako **HTTP/HTTPS CORS stream proxy** (`/stream/:token` s podporou `Range` hlaviček), aby FiveM CEF **Web Audio API** (3-pásmový EQ, crossfader, stereo panning, vizualizér) mohlo streamy přímo přehrávat z PC hráčů,
> - vyžaduje vlastní běžící proces na pozadí a veřejně dostupný port / doménu (`PUBLIC_BASE_URL`).
>
> **Běžný FiveM gamehosting** (pouze FTP / txAdmin bez možnosti spouštět vlastní Node.js/Docker služby, instalovat `yt-dlp` a otevírat vlastní porty) **nestačí**. *(Pokud máš FiveM server na gamehostingu, musíš mít alespoň malé externí VPS pro `resolver` a jeho veřejnou adresu zadat do `Config.ResolverEndpoint`.)*

### Hlavní funkce

- **Dual Deck A / B (Web Audio API)** izolovaný per-zone:
  - Každá DJ zóna má vlastní nezávislý Web Audio řetězec (`MediaElementAudioSourceNode` → 3-pásmový EQ `lowshelf/peaking/highshelf` → `channelGain` → equal-power `crossfadeGain` → `masterGain` → `spatialGain` → `StereoPannerNode` → `AnalyserNode`).
  - Více klubů / zón může hrát současně bez vzájemného přepisování nebo kolizí uzlů.
- **Auto-crossfade & fronta skladeb**:
  - Serverem řízený automatický plynulý crossfade před koncem skladby na druhý deck (`0–20 s`) a automatické posouvání fronty.
  - Plné ovládání Play/Pause/Cue/Stop/Seek, 3-pásmový EQ (`-12 dB` až `+12 dB`), master volume, crossfader, pořadí fronty.
- **Multi-room & hybridní interiéry (`interior`, `3d`, `hybrid`)**:
  - Každá zóna podporuje pole místností `rooms` (`label`, `coords`, `radius`, `gain`, volitelně `bucket` a `interiorId` přes `GetInteriorFromEntity`).
  - Volitelný `outdoor` 3D bod (`enabled`, `coords`, `maxDistance`, `maxGain`, `bucket`) pro realistický únik zvuku před vchodem klubu.
  - Klient průběžně vyhodnocuje všechny platné místnosti i outdoor bod, vybírá **nejvyšší aktuální gain**, plynule ho rampuje do NUI a odesílá telemetrii.
- **In-game Vue 3 Creator (`/djcreator`) & Debug Overlay (`/djdebug`)**:
  - Oddělená kontrola admin oprávnění (`Config.AdminGroups` nebo ACE `az_djdeck.admin`) nezávislá na DJ jobu.
  - Automatické načtení živého serverového `bucket`u (`GetPlayerRoutingBucket`), klientského `interiorId`, `roomKey`, `coords` a `heading` a jejich jednoklikové použití nebo ruční přepis.
  - Perzistence do `data/zones.json` přes `LoadResourceFile`/`SaveResourceFile` sloučená s `config.lua` + živý broadcast `az_djdeck:syncZones` a bezpečná přestavba `ox_target` box zón (`removeZone`).
- **JSON překlady (`locales/*.json`) bez nutnosti rebuildovat UI**:
  - Výchozí jazyky: `locales/cs.json` a `locales/en.json`.
  - Přepínání v `config.lua` přes `Config.Locale = 'cs'` (nebo `'en'`).
  - Jakýkoliv vlastní jazyk stačí přidat jako `locales/<kod>.json` (např. `locales/sk.json` nebo `locales/de.json`) a nastavit `Config.Locale` – přeloží se **Lua server, Lua klient i celé Vue 3 UI** bez nutnosti buildovat frontend.

### Požadavky (Dependencies)

- **FiveM server** s podporou Lua 5.4 (`cerulean`)
- [`es_extended`](https://github.com/esx-framework/esx_core)
- [`ox_lib`](https://github.com/overextended/ox_lib)
- [`ox_target`](https://github.com/overextended/ox_target)
- Pro resolver (`resolver/server.js`):
  - **Node.js 18+**
  - **[`yt-dlp`](https://github.com/yt-dlp/yt-dlp)** v `PATH` (pro YouTube URL; přímé MP3/OGG/stream URL fungují i bez `yt-dlp`)

### Instalace na FiveM server

> **Doporučení:** Pro přímé nahrání na server stáhni připravený balíček z **[GitHub Releases](https://github.com/adamzales/az_djdeck/releases)** (obsahuje pouze soubory pro FiveM server bez zdrojáků `web/`). Větev `main` obsahuje navíc i kompletní zdrojové kódy Vue 3 UI ve složce `web/`.

1. Rozbal složku `az_djdeck` do `resources/[esx]/az_djdeck`.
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
   - Nastav `Config.Locale` (`'cs'`, `'en'` nebo vlastní JSON v `locales/`).
   - Nastav `Config.ResolverEndpoint`, `Config.AllowedJobs`, `Config.AdminGroups` a výchozí `Config.Zones`.
4. Spusť resolver (přímo přes Node.js **nebo** přes Docker):

   **Varianta A — Node.js:**
   ```bash
   cd az_djdeck/resolver
   # Volitelné proměnné prostředí:
   # PORT=3010 PUBLIC_BASE_URL=https://dj.tvujserver.cz YTDLP_BIN=yt-dlp
   npm start
   ```

   **Varianta B — Docker / Docker Compose (obsahuje Node 22 + `yt-dlp` + `ffmpeg` + healthcheck):**
   ```bash
   cd az_djdeck/resolver
   cp .env.example .env
   # Uprav PUBLIC_BASE_URL v .env na veřejnou adresu resolveru (např. https://dj.tvujserver.cz)
   docker compose up -d --build

   # Ověření stavu:
   curl http://127.0.0.1:3010/health

   # Aktualizace yt-dlp na nejnovější verzi:
   docker compose build --no-cache && docker compose up -d
   ```

### Ovládání ve hře

| Akce / Příkaz | Oprávnění | Popis |
|---|---|---|
| `ox_target` na DJ pultu | `Config.AllowedJobs` / per-zone `jobs` (nebo admin při `Config.AllowAdminsAsDJ`) | Otevře Vue 3 Web Audio DJ Deck |
| `ESC` / tlačítko `✕` | kdokoliv s otevřeným UI | Zavře NUI bez zastavení hudby |
| `/djcreator` | `Config.AdminGroups` nebo ACE `az_djdeck.admin` | Otevře Vue 3 Creator (`/djcreator ox` pro klasické `ox_lib` menu) |
| `/djdebug` | `Config.AdminGroups` nebo ACE `az_djdeck.admin` | Zapne/vypne Vue 3 debug HUD overlay + 3D markery místností |

### Vývoj Vue 3 UI (pouze větev `main`)

```bash
cd az_djdeck/web
npm install
npm run dev      # Živý dev náhled s HMR + přepínačem pohledů a CZ/EN jazyka
npm run build    # Sestaví produkční NUI bundle do ../html/
```

### Známá omezení a rizika

1. **YouTube ToS, expirace URL a rate-limity (Resolver)** – stahování/proxování YouTube streamů může porušovat YouTube ToS a autorská práva; upstream URL expirují a IP datových center mohou dostávat HTTP 429 / anti-bot ověření.
2. **Časový drift mezi hráči** – HTML5 `<audio>` streamuje nezávisle na každém klientovi; server drží referenční čas a NUI dosynchronizuje při odchylce nad `Config.SyncDriftThresholdSec` (`2.0 s`).
3. **CEF Autoplay politika** – prohlížeč v FiveM může držet `AudioContext` ve stavu `suspended` do první interakce; v NUI je pro tyto případy tlačítko **Aktivovat zvuk**.

---

<a id="en-english-documentation"></a>
## 🇬🇧 English Documentation

> [!IMPORTANT]
> **REQUIRES A VPS (NOT STANDARD GAME HOSTING)!**
>
> This resource requires a **VPS / dedicated server** (or at least a separate VPS / Docker host for the resolver), because it relies on the external **`resolver/server.js`** service (**Node.js 18+** or **Docker**), which:
> - runs the **`yt-dlp`** system binary to extract YouTube audio streams and metadata,
> - acts as an **HTTP/HTTPS CORS stream proxy** (`/stream/:token` with `Range` header forwarding) required by FiveM CEF's **Web Audio API** (3-band EQ, crossfader, stereo panning, spectrum analyser) on player clients,
> - needs a persistent background process and a publicly reachable port / domain (`PUBLIC_BASE_URL`).
>
> **Standard FiveM game hosting** (FTP / txAdmin-only without custom Node.js/Docker processes, `yt-dlp` installation, or custom open ports) **is not sufficient**. *(If your FiveM server runs on game hosting, you must host the `resolver` separately on a VPS/Docker host and point `Config.ResolverEndpoint` to its public URL.)*

### Key Features

- **Per-Zone Isolated Dual Deck A / B (Web Audio API)**:
  - Each DJ zone owns an isolated Web Audio chain (`MediaElementAudioSourceNode` → 3-band EQ `lowshelf/peaking/highshelf` → `channelGain` → equal-power `crossfadeGain` → `masterGain` → `spatialGain` → `StereoPannerNode` → `AnalyserNode`).
  - Multiple clubs/stages can play simultaneously without overwriting or interfering with each other.
- **Auto-Crossfade & Track Queue**:
  - Server-authoritative auto-crossfade before a track ends (`0–20 s`) and automatic queue advancement.
  - Full transport controls (Play/Pause/Cue/Stop/Seek), 3-band EQ (`-12 dB` to `+12 dB`), master volume, crossfader, queue reordering.
- **Multi-Room & Hybrid Interiors (`interior`, `3d`, `hybrid`)**:
  - Each zone supports a `rooms` array (`label`, `coords`, `radius`, `gain`, optional `bucket` and `interiorId` via `GetInteriorFromEntity`).
  - Optional `outdoor` 3D bleed emitter (`enabled`, `coords`, `maxDistance`, `maxGain`, `bucket`) for realistic club bass bleed outside the entrance.
  - Client selects the highest active gain across all valid rooms and outdoor emitters, smoothly ramps it into Web Audio, and sends live telemetry.
- **In-Game Vue 3 Creator (`/djcreator`) & Debug Overlay (`/djdebug`)**:
  - Admin permission check (`Config.AdminGroups` or ACE `az_djdeck.admin`) separated from DJ jobs.
  - Automatically fetches live server `bucket` (`GetPlayerRoutingBucket`), client `interiorId`, `roomKey`, `coords`, and `heading` for one-click assignment or manual override.
  - Saves zones to `data/zones.json` via `LoadResourceFile`/`SaveResourceFile`, merges with `config.lua`, broadcasts `az_djdeck:syncZones`, and cleanly rebuilds `ox_target` box zones with `removeZone`.
- **JSON Localization (`locales/*.json`) — Zero Rebuild Required**:
  - Ships with `locales/cs.json` and `locales/en.json`.
  - Switch language via `Config.Locale = 'en'` in `config.lua`.
  - Drop any new `locales/<code>.json` (e.g. `de.json`, `pl.json`, `fr.json`) and set `Config.Locale` — **both Lua (server & client) and the entire Vue 3 NUI** load it automatically at runtime without rebuilding the frontend.

### Dependencies

- **FiveM server** with Lua 5.4 (`cerulean`)
- [`es_extended`](https://github.com/esx-framework/esx_core)
- [`ox_lib`](https://github.com/overextended/ox_lib)
- [`ox_target`](https://github.com/overextended/ox_target)
- For the audio resolver (`resolver/server.js`):
  - **Node.js 18+**
  - **[`yt-dlp`](https://github.com/yt-dlp/yt-dlp)** in `PATH` (for YouTube URLs; direct MP3/OGG/stream URLs work without `yt-dlp`)

### Server Installation

> **Tip:** Download the ready-to-deploy server archive from **[GitHub Releases](https://github.com/adamzales/az_djdeck/releases)** (contains only FiveM server runtime files without `web/` source files). The `main` branch includes the full Vue 3 UI source code in `web/`.

1. Place the `az_djdeck` folder into `resources/[esx]/az_djdeck`.
2. Add to your `server.cfg` (after `es_extended`, `ox_lib`, and `ox_target`):
   ```cfg
   ensure ox_lib
   ensure ox_target
   ensure es_extended
   ensure az_djdeck

   # Optional ACE permission for /djcreator and /djdebug (in addition to ESX admin groups)
   add_ace group.admin az_djdeck.admin allow
   ```
3. Edit [`config.lua`](config.lua):
   - Set `Config.Locale = 'en'` (or `'cs'` / custom locale).
   - Configure `Config.ResolverEndpoint`, `Config.AllowedJobs`, `Config.AdminGroups`, and default `Config.Zones`.
4. Start the resolver (directly via Node.js **or** with Docker):

   **Option A — Node.js:**
   ```bash
   cd az_djdeck/resolver
   # Optional environment variables:
   # PORT=3010 PUBLIC_BASE_URL=https://dj.yourserver.com YTDLP_BIN=yt-dlp
   npm start
   ```

   **Option B — Docker / Docker Compose (bundles Node 22 + latest `yt-dlp` + `ffmpeg` + healthcheck):**
   ```bash
   cd az_djdeck/resolver
   cp .env.example .env
   # Edit PUBLIC_BASE_URL in .env to a URL reachable from player clients (e.g. https://dj.yourserver.com)
   docker compose up -d --build

   # Health check:
   curl http://127.0.0.1:3010/health

   # Update yt-dlp to the latest release:
   docker compose build --no-cache && docker compose up -d
   ```

> **Production Resolver Note:** When hosting on a public server, set `PUBLIC_BASE_URL` to a URL reachable from player clients (e.g. `https://dj.yourserver.com`) and point `Config.ResolverEndpoint` to it so `<audio>` elements in FiveM CEF can stream `/stream/:token` with CORS headers.

### In-Game Commands

| Action / Command | Permission | Description |
|---|---|---|
| `ox_target` on DJ booth | `Config.AllowedJobs` / per-zone `jobs` (or admin when `Config.AllowAdminsAsDJ` is true) | Opens the Vue 3 Web Audio DJ Deck |
| `ESC` / `✕` button | Anyone with UI open | Closes NUI without stopping audio |
| `/djcreator` | `Config.AdminGroups` or ACE `az_djdeck.admin` | Opens the Vue 3 Creator (`/djcreator ox` opens the classic `ox_lib` menu) |
| `/djdebug` | `Config.AdminGroups` or ACE `az_djdeck.admin` | Toggles the Vue 3 debug HUD overlay + 3D room/outdoor markers |

### Building Vue 3 UI from Source (`main` branch)

```bash
cd az_djdeck/web
npm install
npm run dev      # Live dev preview with HMR, view switcher & CZ/EN toggle
npm run build    # Compiles production NUI bundle into ../html/
```

### Repository Structure

```text
az_djdeck/
├── fxmanifest.lua
├── config.lua
├── README.md                  # CZ + EN documentation
├── docs/
│   └── previews/              # UI preview screenshots for README
├── shared/
│   └── locale.lua             # Runtime JSON locale loader (Lua + NUI bridge)
├── locales/
│   ├── cs.json                # Czech translation
│   └── en.json                # English translation
├── data/
│   └── zones.json             # Persisted Creator zones
├── server/
│   ├── creator.lua
│   └── main.lua
├── client/
│   ├── main.lua
│   └── creator.lua
├── html/                      # Compiled production Vue 3 NUI bundle
│   ├── index.html
│   ├── dj.css
│   └── dj.js
├── web/                       # Vue 3 + Vite source code (on main branch only, omitted from release zip)
└── resolver/
    ├── Dockerfile             # Alpine Node 22 + yt-dlp + ffmpeg + healthcheck
    ├── docker-compose.yml     # Ready-to-run Docker Compose stack
    ├── .dockerignore
    ├── .env.example
    ├── package.json
    └── server.js
```

### Known Limitations & Risks

1. **YouTube ToS, URL Expiration & Rate Limits (Resolver)** – extracting/proxying YouTube streams may violate YouTube ToS and copyright laws; signed stream URLs expire and datacenter IPs may encounter HTTP 429 or bot checks. Keep `yt-dlp` up to date or use self-hosted/licensed streams.
2. **Client Playback Drift** – each player streams HTML5 `<audio>` independently over their own connection; the server maintains authoritative time and clients gently resync when drift exceeds `Config.SyncDriftThresholdSec` (`2.0 s`), though beat-perfect millisecond sync across machines is not guaranteed.
3. **CEF Autoplay Policy** – FiveM CEF may suspend `AudioContext` until first user interaction; the UI automatically resumes on open and exposes an **Enable Audio** button whenever suspended.
