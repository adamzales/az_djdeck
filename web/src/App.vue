<script setup>
import { onBeforeUnmount, onMounted, reactive, ref } from 'vue';
import DjDeckConsole from './components/DjDeckConsole.vue';
import CreatorPanel from './components/CreatorPanel.vue';
import DebugOverlay from './components/DebugOverlay.vue';
import {
    AudioManager,
    ensureAudioContext,
    getAudioContextState,
    getExpectedPosition,
    setAudioStateListener,
} from './audio/AudioManager.js';
import { createMockData, getPreviewMode, IS_FIVEM, postNui } from './services/nui.js';
import { useI18n } from './services/i18n.js';

const { localeCode, setLocale, t } = useI18n();
const IS_DEV_BROWSER = import.meta.env.DEV && !IS_FIVEM;
const devActiveView = ref('');

const audioManager = new AudioManager();

const zones = reactive({});
const telemetryMap = reactive({});

const deckOpen = ref(false);
const openZoneId = ref('');
const creatorOpen = ref(false);
const creatorInitialTab = ref('general');
const debugOpen = ref(false);

const audioSuspended = ref(false);
const resolving = ref(false);
const statusText = ref('');
const statusKind = ref('');
const creatorSaving = ref(false);
const creatorFeedback = ref(null);

const creatorSnapshot = reactive({
    coords: { x: 0, y: 0, z: 0 },
    heading: 0,
    bucket: 0,
    interiorId: 0,
    roomKey: 0,
});

const debugData = reactive({
    snapshot: {
        coords: { x: 0, y: 0, z: 0 },
        heading: 0,
        bucket: 0,
        interiorId: 0,
        roomKey: 0,
    },
    telemetry: null,
});

const uiDeckState = reactive({
    activeDeck: 'A',
    crossfader: 0,
    autoCrossfadeSec: 8,
    masterVolume: 0.8,
    queue: [],
    decks: {
        A: { track: null, playing: false, volume: 1, eq: { low: 0, mid: 0, high: 0 } },
        B: { track: null, playing: false, volume: 1, eq: { low: 0, mid: 0, high: 0 } },
    },
});

const uiElapsed = reactive({ A: 0, B: 0 });
const uiDurations = reactive({ A: 0, B: 0 });
const uiVuLevel = ref(0);

function syncUiFromEngine(zoneId) {
    if (!deckOpen.value || openZoneId.value !== zoneId) return;
    const eng = audioManager.getOrCreate(zoneId);
    if (!eng) return;

    uiDeckState.activeDeck = eng.activeDeck;
    uiDeckState.crossfader = eng.crossfader;
    uiDeckState.autoCrossfadeSec = eng.autoCrossfadeSec;
    uiDeckState.masterVolume = eng.masterVolume;
    uiDeckState.queue = [...eng.queue];

    for (const k of ['A', 'B']) {
        const c = eng.decks[k];
        uiDeckState.decks[k] = {
            track: c.track ? { ...c.track } : null,
            playing: c.playing,
            volume: c.volume,
            eq: { ...c.eq },
        };
    }
}

const throttleMap = {};
function sendDeckAction(extra = {}, throttleKey = null, throttleMs = 60) {
    if (!openZoneId.value) return;
    const payload = { zoneId: openZoneId.value, ...extra };

    if (!throttleKey) {
        postNui('deckAction', payload);
        return;
    }
    const now = performance.now();
    const slot = throttleMap[throttleKey] || { last: 0, timer: null };
    const wait = throttleMs - (now - slot.last);
    if (wait <= 0) {
        slot.last = now;
        if (slot.timer) {
            clearTimeout(slot.timer);
            slot.timer = null;
        }
        postNui('deckAction', payload);
    } else {
        if (slot.timer) clearTimeout(slot.timer);
        slot.timer = setTimeout(() => {
            slot.last = performance.now();
            slot.timer = null;
            postNui('deckAction', payload);
        }, wait);
    }
    throttleMap[throttleKey] = slot;
}

function handleDeckAction(payload) {
    ensureAudioContext();
    // V dev náhledu aktualizovat lokální stav pro interaktivní testování
    if (!IS_FIVEM && openZoneId.value) {
        if (payload.action === 'togglePlay' && payload.deck) {
            uiDeckState.decks[payload.deck].playing = !uiDeckState.decks[payload.deck].playing;
            const eng = audioManager.get(openZoneId.value);
            if (eng) eng.decks[payload.deck].playing = uiDeckState.decks[payload.deck].playing;
        } else if (payload.action === 'resetEq' && payload.deck) {
            uiDeckState.decks[payload.deck].eq = { low: 0, mid: 0, high: 0 };
        } else if (payload.action === 'setCrossfader') {
            uiDeckState.crossfader = payload.value;
        } else if (payload.action === 'removeQueueItem' && payload.index) {
            uiDeckState.queue.splice(payload.index - 1, 1);
        } else if (payload.action === 'clearQueue') {
            uiDeckState.queue = [];
        }
    }
    sendDeckAction(payload);
}

function handleEqInput({ deck, band, db, commit }) {
    uiDeckState.decks[deck].eq[band] = db;
    const eng = audioManager.get(openZoneId.value);
    if (eng) eng.setEqLive(deck, band, db);
    sendDeckAction(
        { action: 'setEq', deck, value: { band, db } },
        commit ? null : `eq_${deck}_${band}`
    );
}

function handleVolInput({ deck, volume, commit }) {
    uiDeckState.decks[deck].volume = volume;
    const eng = audioManager.get(openZoneId.value);
    if (eng) eng.setDeckVolumeLive(deck, volume);
    sendDeckAction(
        { action: 'setDeckVolume', deck, value: volume },
        commit ? null : `vol_${deck}`
    );
}

function handleMasterInput({ value, commit }) {
    uiDeckState.masterVolume = value;
    const eng = audioManager.get(openZoneId.value);
    if (eng) eng.setMasterVolumeLive(value);
    sendDeckAction({ action: 'setMasterVolume', value }, commit ? null : 'master');
}

function handleAutoFade({ value, commit }) {
    uiDeckState.autoCrossfadeSec = value;
    if (commit) {
        sendDeckAction({ action: 'setAutoCrossfade', value });
    }
}

function handleCrossfadeInput({ value, commit }) {
    uiDeckState.crossfader = value;
    const eng = audioManager.get(openZoneId.value);
    if (eng) {
        eng.crossfadeAnim = null;
        eng.setEqualPowerCrossfade(value, 0.03);
    }
    sendDeckAction({ action: 'setCrossfader', value }, commit ? null : 'crossfade');
}

async function handleResolve({ url, targetDeck, onSuccess }) {
    if (resolving.value || !openZoneId.value) return;
    if (!url) {
        statusText.value = t('ui.queue.enter_url');
        statusKind.value = 'err';
        return;
    }

    ensureAudioContext();
    resolving.value = true;
    statusText.value = t('ui.queue.resolving');
    statusKind.value = '';

    const res = await postNui('resolveAndAdd', {
        zoneId: openZoneId.value,
        url,
        targetDeck,
        autoplay: true,
    });

    resolving.value = false;
    if (res && res.ok) {
        statusText.value = res.message || t('ui.queue.added_ok');
        statusKind.value = 'ok';
        if (typeof onSuccess === 'function') onSuccess();
    } else {
        statusText.value = (res && res.message) || t('ui.queue.resolve_error');
        statusKind.value = 'err';
    }
}

function handleUnlockAudio() {
    audioManager.unlockAll(openZoneId.value);
    audioSuspended.value = getAudioContextState() === 'suspended';
}

function closeDeck() {
    deckOpen.value = false;
    openZoneId.value = '';
    postNui('close');
}

function closeCreator() {
    creatorOpen.value = false;
    postNui('creator:close');
}

async function refreshCreatorSnapshot() {
    const res = await postNui('creator:refreshSnapshot');
    if (res && res.snapshot) {
        Object.assign(creatorSnapshot, res.snapshot);
    }
}

async function handleCreatorSave(zonePayload) {
    creatorSaving.value = true;
    creatorFeedback.value = null;
    const res = await postNui('creator:saveZone', zonePayload);
    creatorSaving.value = false;
    if (res && res.ok) {
        if (res.zone && res.zone.id) {
            zones[res.zone.id] = res.zone;
        } else if (!IS_FIVEM && zonePayload?.id) {
            zones[zonePayload.id] = { ...zonePayload, source: 'saved' };
        }
        creatorFeedback.value = { kind: 'ok', text: res.message || t('ui.creator.saved_sync_ok') };
    } else {
        creatorFeedback.value = { kind: 'err', text: (res && res.message) || t('notify.save_failed') };
    }
}

async function handleCreatorDelete(zoneId) {
    creatorSaving.value = true;
    creatorFeedback.value = null;
    const res = await postNui('creator:deleteZone', { zoneId });
    creatorSaving.value = false;
    if (res && res.ok) {
        delete zones[zoneId];
        creatorFeedback.value = { kind: 'ok', text: res.message || t('ui.creator.deleted_ok') };
    } else {
        creatorFeedback.value = { kind: 'err', text: (res && res.message) || t('notify.delete_failed') };
    }
}

async function handleCreatorReset(zoneId) {
    creatorSaving.value = true;
    creatorFeedback.value = null;
    const res = await postNui('creator:resetZone', { zoneId });
    creatorSaving.value = false;
    if (res && res.ok) {
        creatorFeedback.value = { kind: 'ok', text: res.message || t('ui.creator.reset_ok') };
    } else {
        creatorFeedback.value = { kind: 'err', text: (res && res.message) || t('notify.reset_failed') };
    }
}

function handleCreatorTeleport(coords) {
    postNui('creator:teleportToBooth', { coords });
}

function handleCreatorToggleDebug() {
    if (!IS_FIVEM) {
        debugOpen.value = !debugOpen.value;
        return;
    }
    postNui('creator:toggleDebug');
}

function replaceZones(nextZones) {
    const incoming = nextZones || {};
    for (const key of Object.keys(zones)) {
        if (!incoming[key]) delete zones[key];
    }
    const validIds = new Set();
    for (const [id, z] of Object.entries(incoming)) {
        zones[id] = z;
        validIds.add(id);
        audioManager.getOrCreate(id);
    }
    audioManager.pruneExcept(validIds);
}

function onNuiMessage(event) {
    const data = event.data;
    if (!data || !data.type) return;

    if (data.locale || data.strings) {
        setLocale(data.locale || localeCode.value, data.strings || null);
    }

    switch (data.type) {
        case 'initAll': {
            if (typeof data.rampSec === 'number') audioManager.defaultRampSec = data.rampSec;
            if (typeof data.driftThreshold === 'number') audioManager.driftThreshold = data.driftThreshold;
            replaceZones(data.zones);
            for (const [zId, st] of Object.entries(data.states || {})) {
                const eng = audioManager.getOrCreate(zId);
                if (eng) eng.applyZoneState(st, deckOpen.value && openZoneId.value === zId);
            }
            for (const [zId, tele] of Object.entries(data.telemetry || {})) {
                telemetryMap[zId] = tele;
                const eng = audioManager.get(zId);
                if (eng) eng.applySpatial(tele, audioManager.defaultRampSec, deckOpen.value && openZoneId.value === zId);
            }
            break;
        }
        case 'syncZones': {
            replaceZones(data.zones);
            break;
        }
        case 'syncDeckState': {
            const eng = audioManager.getOrCreate(data.zoneId);
            if (eng && data.state) {
                eng.applyZoneState(data.state, deckOpen.value && openZoneId.value === data.zoneId);
                syncUiFromEngine(data.zoneId);
            }
            break;
        }
        case 'spatialBatch': {
            const ramp = typeof data.rampSec === 'number' ? data.rampSec : audioManager.defaultRampSec;
            for (const [zId, tele] of Object.entries(data.zones || {})) {
                telemetryMap[zId] = tele;
                const eng = audioManager.getOrCreate(zId);
                if (eng) eng.applySpatial(tele, ramp, deckOpen.value && openZoneId.value === zId);
            }
            break;
        }
        case 'openUI': {
            ensureAudioContext();
            creatorOpen.value = false;
            openZoneId.value = data.zoneId;
            deckOpen.value = true;
            statusText.value = '';
            if (data.zone) zones[data.zoneId] = data.zone;
            if (data.telemetry) telemetryMap[data.zoneId] = data.telemetry;
            const eng = audioManager.getOrCreate(data.zoneId);
            if (eng && data.state) eng.applyZoneState(data.state, true);
            if (eng && data.telemetry) eng.applySpatial(data.telemetry, 0.15, true);
            syncUiFromEngine(data.zoneId);
            audioSuspended.value = getAudioContextState() === 'suspended';
            break;
        }
        case 'closeUI': {
            deckOpen.value = false;
            openZoneId.value = '';
            break;
        }
        case 'openCreator': {
            deckOpen.value = false;
            openZoneId.value = '';
            creatorFeedback.value = null;
            if (data.zones) replaceZones(data.zones);
            if (data.snapshot) Object.assign(creatorSnapshot, data.snapshot);
            if (typeof data.debugEnabled === 'boolean') debugOpen.value = data.debugEnabled;
            creatorOpen.value = true;
            break;
        }
        case 'closeCreator': {
            creatorOpen.value = false;
            break;
        }
        case 'debugState': {
            debugOpen.value = Boolean(data.enabled);
            if (data.snapshot) Object.assign(debugData.snapshot, data.snapshot);
            if ('telemetry' in data) debugData.telemetry = data.telemetry;
            break;
        }
        case 'removeZone': {
            if (data.zoneId) {
                audioManager.remove(data.zoneId);
                delete zones[data.zoneId];
                delete telemetryMap[data.zoneId];
                if (openZoneId.value === data.zoneId) {
                    deckOpen.value = false;
                    openZoneId.value = '';
                }
            }
            break;
        }
        case 'shutdown': {
            deckOpen.value = false;
            creatorOpen.value = false;
            debugOpen.value = false;
            openZoneId.value = '';
            audioManager.destroyAll();
            break;
        }
    }
}

function onKeyDown(evt) {
    if (evt.key !== 'Escape') return;
    if (creatorOpen.value) {
        evt.preventDefault();
        closeCreator();
    } else if (deckOpen.value) {
        evt.preventDefault();
        closeDeck();
    }
}

let rafId = null;
function tick(nowMs) {
    for (const eng of audioManager.engines.values()) {
        const stepped = eng.stepCrossfadeAnimation(nowMs);
        if (stepped && deckOpen.value && openZoneId.value === eng.zoneId) {
            uiDeckState.crossfader = eng.crossfader;
        }
    }

    if (deckOpen.value && openZoneId.value) {
        const eng = audioManager.get(openZoneId.value);
        if (eng) {
            for (const k of ['A', 'B']) {
                const c = eng.decks[k];
                uiElapsed[k] = getExpectedPosition(c);
                uiDurations[k] = c.track
                    ? (Number(c.track.duration) || (c.audio && isFinite(c.audio.duration) ? c.audio.duration : 0))
                    : 0;
            }
            const realVu = eng.getVuLevel();
            if (!IS_FIVEM && (uiDeckState.decks.A.playing || uiDeckState.decks.B.playing) && realVu === 0) {
                // Plynulý demo VU signál v browser preview
                const beat = Math.abs(Math.sin(nowMs / 240)) * 0.42 + Math.abs(Math.sin(nowMs / 115)) * 0.25 + 0.22;
                uiVuLevel.value = Math.min(0.94, beat * uiDeckState.masterVolume);
            } else {
                uiVuLevel.value = realVu;
            }
        }
    }

    rafId = requestAnimationFrame(tick);
}

function activateDevPreview(mode) {
    const mock = createMockData();
    replaceZones(mock.zones);
    telemetryMap.bahama_mamas = mock.telemetry;
    Object.assign(creatorSnapshot, mock.snapshot);
    Object.assign(debugData.snapshot, mock.snapshot);
    debugData.telemetry = mock.telemetry;

    devActiveView.value = mode;
    deckOpen.value = false;
    creatorOpen.value = false;
    debugOpen.value = false;

    if (mode === 'deck') {
        openZoneId.value = 'bahama_mamas';
        deckOpen.value = true;
        const eng = audioManager.getOrCreate('bahama_mamas');
        eng.applyZoneState(mock.state, true);
        syncUiFromEngine('bahama_mamas');
        uiVuLevel.value = 0.72;
        audioSuspended.value = true;
    } else if (mode === 'creator' || mode === 'creator-rooms' || mode === 'creator-outdoor') {
        creatorInitialTab.value = mode === 'creator-rooms'
            ? 'rooms'
            : (mode === 'creator-outdoor' ? 'outdoor' : 'general');
        creatorOpen.value = true;
    } else if (mode === 'debug') {
        debugOpen.value = true;
    }
}

const initialPreview = getPreviewMode() || (IS_DEV_BROWSER ? 'deck' : null);

if (initialPreview) {
    activateDevPreview(initialPreview);
}

onMounted(() => {
    setAudioStateListener((st) => {
        audioSuspended.value = st === 'suspended';
    });

    window.addEventListener('message', onNuiMessage);
    window.addEventListener('keydown', onKeyDown);
    rafId = requestAnimationFrame(tick);

    if (!initialPreview) {
        postNui('nuiReady');
    }
});

onBeforeUnmount(() => {
    window.removeEventListener('message', onNuiMessage);
    window.removeEventListener('keydown', onKeyDown);
    if (rafId) cancelAnimationFrame(rafId);
});
</script>

<template>
    <Transition name="modal-pop">
        <DjDeckConsole
            v-if="deckOpen"
            :zone="zones[openZoneId]"
            :zone-id="openZoneId"
            :state="uiDeckState"
            :telemetry="telemetryMap[openZoneId]"
            :elapsed="uiElapsed"
            :durations="uiDurations"
            :vu-level="uiVuLevel"
            :audio-suspended="audioSuspended"
            :resolving="resolving"
            :status-text="statusText"
            :status-kind="statusKind"
            @unlock-audio="handleUnlockAudio"
            @close="closeDeck"
            @action="handleDeckAction"
            @eq-input="handleEqInput"
            @vol-input="handleVolInput"
            @master-input="handleMasterInput"
            @autofade-change="handleAutoFade"
            @crossfader-input="handleCrossfadeInput"
            @resolve="handleResolve"
        />
    </Transition>

    <Transition name="modal-pop">
        <CreatorPanel
            v-if="creatorOpen"
            :zones="zones"
            :snapshot="creatorSnapshot"
            :debug-enabled="debugOpen"
            :saving="creatorSaving"
            :feedback="creatorFeedback"
            :initial-tab="creatorInitialTab"
            @close="closeCreator"
            @refresh-snapshot="refreshCreatorSnapshot"
            @save-zone="handleCreatorSave"
            @delete-zone="handleCreatorDelete"
            @reset-zone="handleCreatorReset"
            @teleport-booth="handleCreatorTeleport"
            @toggle-debug="handleCreatorToggleDebug"
        />
    </Transition>

    <div v-if="IS_DEV_BROWSER && debugOpen && !deckOpen && !creatorOpen" class="dev-debug-bg"></div>
    <Transition name="debug-slide">
        <DebugOverlay
            v-if="debugOpen && !deckOpen && !creatorOpen"
            :data="debugData"
        />
    </Transition>

    <div v-if="IS_DEV_BROWSER" class="dev-switcher">
        <span class="dev-badge mono">AZ DEV</span>
        <button class="btn btn-xs" :class="devActiveView === 'deck' ? 'btn-primary' : 'btn-ghost'" @click="activateDevPreview('deck')">DJ Deck</button>
        <button class="btn btn-xs" :class="devActiveView === 'creator' ? 'btn-primary' : 'btn-ghost'" @click="activateDevPreview('creator')">Creator: General</button>
        <button class="btn btn-xs" :class="devActiveView === 'creator-rooms' ? 'btn-primary' : 'btn-ghost'" @click="activateDevPreview('creator-rooms')">Creator: Rooms</button>
        <button class="btn btn-xs" :class="devActiveView === 'creator-outdoor' ? 'btn-primary' : 'btn-ghost'" @click="activateDevPreview('creator-outdoor')">Creator: Outdoor</button>
        <button class="btn btn-xs" :class="devActiveView === 'debug' ? 'btn-primary' : 'btn-ghost'" @click="activateDevPreview('debug')">Debug HUD</button>
        <span class="dev-sep"></span>
        <button class="btn btn-xs" :class="localeCode === 'cs' ? 'btn-success' : 'btn-ghost'" @click="setLocale('cs')">CZ</button>
        <button class="btn btn-xs" :class="localeCode === 'en' ? 'btn-success' : 'btn-ghost'" @click="setLocale('en')">EN</button>
    </div>
</template>

<style scoped>
.dev-debug-bg {
    position: fixed;
    inset: 0;
    background:
        radial-gradient(circle at 30% 40%, rgba(34, 197, 94, 0.14), transparent 36%),
        radial-gradient(circle at 70% 65%, rgba(249, 115, 22, 0.14), transparent 38%),
        linear-gradient(140deg, #0b101d 0%, #11192c 50%, #090d16 100%);
    pointer-events: none;
}
.dev-switcher {
    position: fixed;
    left: 16px;
    bottom: 16px;
    z-index: 999;
    display: flex;
    align-items: center;
    gap: 6px;
    padding: 7px 10px;
    background: rgba(11, 14, 23, 0.9);
    backdrop-filter: blur(12px);
    border: 1px solid rgba(56, 189, 248, 0.35);
    border-radius: 10px;
    box-shadow: 0 12px 30px rgba(0, 0, 0, 0.55);
}
.dev-badge {
    font-size: 10px;
    font-weight: 800;
    color: var(--accent-a);
    letter-spacing: 0.8px;
    padding-right: 4px;
}
.dev-sep {
    width: 1px;
    height: 18px;
    background: var(--border-strong);
    margin: 0 2px;
}
</style>
