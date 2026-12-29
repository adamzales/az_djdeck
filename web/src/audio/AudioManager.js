import { clamp, postNui } from '../services/nui.js';

let sharedAudioCtx = null;
let onAudioStateChangeCb = null;

export function setAudioStateListener(cb) {
    onAudioStateChangeCb = cb;
}

function notifyAudioState() {
    if (typeof onAudioStateChangeCb === 'function') {
        onAudioStateChangeCb(sharedAudioCtx ? sharedAudioCtx.state : 'uninitialized');
    }
}

export function ensureAudioContext() {
    if (!sharedAudioCtx) {
        const Ctx = window.AudioContext || window.webkitAudioContext;
        if (!Ctx) return null;
        sharedAudioCtx = new Ctx();
        sharedAudioCtx.onstatechange = notifyAudioState;
    }
    if (sharedAudioCtx.state === 'suspended') {
        sharedAudioCtx.resume().then(notifyAudioState).catch(notifyAudioState);
    } else {
        notifyAudioState();
    }
    return sharedAudioCtx;
}

export function getAudioContextState() {
    return sharedAudioCtx ? sharedAudioCtx.state : 'uninitialized';
}

export function getExpectedPosition(chain) {
    if (!chain || !chain.track) return 0;
    let pos = chain.serverPosition || 0;
    if (chain.playing) {
        pos += (performance.now() - chain.syncedAtMs) / 1000;
    }
    const dur = Number(chain.track.duration) || (chain.audio && isFinite(chain.audio.duration) ? chain.audio.duration : 0);
    if (dur > 0 && pos > dur) pos = dur;
    return Math.max(0, pos);
}

function createDeckChain(ctx, zoneId, deckKey, destinationNode) {
    const audio = new Audio();
    audio.crossOrigin = 'anonymous';
    audio.preload = 'auto';

    const source = ctx.createMediaElementSource(audio);

    const eqLow = ctx.createBiquadFilter();
    eqLow.type = 'lowshelf';
    eqLow.frequency.value = 120;
    eqLow.gain.value = 0;

    const eqMid = ctx.createBiquadFilter();
    eqMid.type = 'peaking';
    eqMid.frequency.value = 1000;
    eqMid.Q.value = 1.0;
    eqMid.gain.value = 0;

    const eqHigh = ctx.createBiquadFilter();
    eqHigh.type = 'highshelf';
    eqHigh.frequency.value = 6000;
    eqHigh.gain.value = 0;

    const channelGain = ctx.createGain();
    channelGain.gain.value = 1.0;

    const xfadeGain = ctx.createGain();
    xfadeGain.gain.value = deckKey === 'A' ? 1.0 : 0.0;

    source.connect(eqLow);
    eqLow.connect(eqMid);
    eqMid.connect(eqHigh);
    eqHigh.connect(channelGain);
    channelGain.connect(xfadeGain);
    xfadeGain.connect(destinationNode);

    const chain = {
        deckKey,
        audio,
        source,
        eqLow,
        eqMid,
        eqHigh,
        channelGain,
        xfadeGain,
        track: null,
        playing: false,
        serverPosition: 0,
        syncedAtMs: performance.now(),
        volume: 1.0,
        eq: { low: 0, mid: 0, high: 0 },
        currentUrl: null,
        endedReportedFor: null,
    };

    audio.addEventListener('ended', () => {
        if (chain.track && (!chain.track.duration || chain.track.duration <= 0)) {
            if (chain.endedReportedFor !== chain.track.id) {
                chain.endedReportedFor = chain.track.id;
                postNui('deckEnded', {
                    zoneId,
                    deck: deckKey,
                    trackId: chain.track.id,
                });
            }
        }
    });

    audio.addEventListener('loadedmetadata', () => {
        if (chain.playing) {
            const expected = getExpectedPosition(chain);
            if (expected > 0.5 && isFinite(audio.duration) && expected < audio.duration - 0.5) {
                try { audio.currentTime = expected; } catch (_e) {}
            }
        }
    });

    return chain;
}

export class ZoneAudioEngine {
    constructor(zoneId, driftThreshold = 2.0) {
        this.zoneId = zoneId;
        this.driftThreshold = driftThreshold;
        this.ctx = ensureAudioContext();

        this.mixGain = this.ctx.createGain();
        this.mixGain.gain.value = 1.0;

        this.masterGain = this.ctx.createGain();
        this.masterGain.gain.value = 0.8;

        this.spatialGain = this.ctx.createGain();
        this.spatialGain.gain.value = 0.0;

        this.panner = this.ctx.createStereoPanner();
        this.panner.pan.value = 0.0;

        this.analyser = this.ctx.createAnalyser();
        this.analyser.fftSize = 256;
        this.analyser.smoothingTimeConstant = 0.8;
        this.vuBuffer = new Uint8Array(this.analyser.frequencyBinCount);

        this.mixGain.connect(this.masterGain);
        this.masterGain.connect(this.spatialGain);
        this.spatialGain.connect(this.panner);
        this.panner.connect(this.analyser);
        this.analyser.connect(this.ctx.destination);

        this.decks = {
            A: createDeckChain(this.ctx, zoneId, 'A', this.mixGain),
            B: createDeckChain(this.ctx, zoneId, 'B', this.mixGain),
        };

        this.activeDeck = 'A';
        this.crossfader = 0.0;
        this.autoCrossfadeSec = 8.0;
        this.masterVolume = 0.8;
        this.queue = [];
        this.currentSpatialGain = 0.0;
        this.crossfadeAnim = null;
    }

    setEqualPowerCrossfade(x, rampSec = 0.05) {
        const val = clamp(Number(x) || 0, 0, 1);
        this.crossfader = val;
        const gainA = Math.cos(val * Math.PI * 0.5);
        const gainB = Math.sin(val * Math.PI * 0.5);
        const now = this.ctx.currentTime;

        this.decks.A.xfadeGain.gain.cancelScheduledValues(now);
        this.decks.A.xfadeGain.gain.setValueAtTime(this.decks.A.xfadeGain.gain.value, now);
        this.decks.A.xfadeGain.gain.linearRampToValueAtTime(gainA, now + rampSec);

        this.decks.B.xfadeGain.gain.cancelScheduledValues(now);
        this.decks.B.xfadeGain.gain.setValueAtTime(this.decks.B.xfadeGain.gain.value, now);
        this.decks.B.xfadeGain.gain.linearRampToValueAtTime(gainB, now + rampSec);
    }

    startCrossfadeAnimation(from, to, durationSec) {
        this.crossfadeAnim = {
            from: clamp(from, 0, 1),
            to: clamp(to, 0, 1),
            startMs: performance.now(),
            durationMs: Math.max(200, durationSec * 1000),
        };
    }

    stepCrossfadeAnimation(nowMs) {
        if (!this.crossfadeAnim) return false;
        const t = clamp((nowMs - this.crossfadeAnim.startMs) / this.crossfadeAnim.durationMs, 0, 1);
        const val = this.crossfadeAnim.from + (this.crossfadeAnim.to - this.crossfadeAnim.from) * t;
        this.setEqualPowerCrossfade(val, 0.04);
        if (t >= 1) {
            this.crossfadeAnim = null;
        }
        return true;
    }

    setEqLive(deckKey, band, db) {
        const c = this.decks[deckKey];
        if (!c) return;
        const clamped = clamp(Number(db) || 0, -12, 12);
        c.eq[band] = clamped;
        const node = band === 'low' ? c.eqLow : (band === 'mid' ? c.eqMid : c.eqHigh);
        node.gain.setTargetAtTime(clamped, this.ctx.currentTime, 0.02);
    }

    setDeckVolumeLive(deckKey, vol) {
        const c = this.decks[deckKey];
        if (!c) return;
        c.volume = clamp(Number(vol) || 0, 0, 1);
        c.channelGain.gain.setTargetAtTime(c.volume, this.ctx.currentTime, 0.02);
    }

    setMasterVolumeLive(vol) {
        this.masterVolume = clamp(Number(vol) || 0, 0, 1);
        this.masterGain.gain.setTargetAtTime(this.masterVolume, this.ctx.currentTime, 0.02);
    }

    applyDeckState(deckKey, remoteDeck, isZoneOpen) {
        const chain = this.decks[deckKey];
        if (!chain || !remoteDeck) return;

        const now = this.ctx.currentTime;

        chain.volume = clamp(Number(remoteDeck.volume ?? 1), 0, 1);
        chain.channelGain.gain.setTargetAtTime(chain.volume, now, 0.03);

        const eq = remoteDeck.eq || { low: 0, mid: 0, high: 0 };
        chain.eq = {
            low: clamp(Number(eq.low || 0), -12, 12),
            mid: clamp(Number(eq.mid || 0), -12, 12),
            high: clamp(Number(eq.high || 0), -12, 12),
        };
        chain.eqLow.gain.setTargetAtTime(chain.eq.low, now, 0.03);
        chain.eqMid.gain.setTargetAtTime(chain.eq.mid, now, 0.03);
        chain.eqHigh.gain.setTargetAtTime(chain.eq.high, now, 0.03);

        const remoteTrack = remoteDeck.track || null;
        const prevTrackId = chain.track ? chain.track.id : null;
        const nextTrackId = remoteTrack ? remoteTrack.id : null;

        chain.track = remoteTrack;
        chain.playing = remoteDeck.playing === true;
        chain.serverPosition = Math.max(0, Number(remoteDeck.position) || 0);
        chain.syncedAtMs = performance.now();

        if (!remoteTrack || !remoteTrack.streamUrl) {
            if (chain.currentUrl) {
                chain.audio.pause();
                chain.audio.removeAttribute('src');
                chain.audio.load();
                chain.currentUrl = null;
            }
            return;
        }

        if (prevTrackId !== nextTrackId || chain.currentUrl !== remoteTrack.streamUrl) {
            chain.currentUrl = remoteTrack.streamUrl;
            chain.endedReportedFor = null;
            chain.audio.src = remoteTrack.streamUrl;
            chain.audio.load();
        }

        const shouldBeAudible = this.currentSpatialGain > 0.001 || isZoneOpen;
        if (chain.playing && shouldBeAudible) {
            this.syncAudioPlayback(chain);
        } else if (!chain.playing) {
            if (!chain.audio.paused) chain.audio.pause();
            if (chain.audio.readyState >= 1 && Math.abs(chain.audio.currentTime - chain.serverPosition) > 0.4) {
                try { chain.audio.currentTime = chain.serverPosition; } catch (_e) {}
            }
        } else if (!chain.audio.paused) {
            chain.audio.pause();
        }
    }

    syncAudioPlayback(chain) {
        if (!chain || !chain.track || !chain.track.streamUrl || !chain.playing) return;
        ensureAudioContext();

        const expected = getExpectedPosition(chain);
        if (chain.audio.readyState >= 1) {
            const dur = isFinite(chain.audio.duration) ? chain.audio.duration : 0;
            const drift = Math.abs(chain.audio.currentTime - expected);
            if (drift > this.driftThreshold && (dur <= 0 || expected < dur - 0.3)) {
                try { chain.audio.currentTime = expected; } catch (_e) {}
            }
        }

        if (chain.audio.paused) {
            const p = chain.audio.play();
            if (p && typeof p.catch === 'function') {
                p.catch(() => notifyAudioState());
            }
        }
    }

    applyZoneState(state, isZoneOpen = false) {
        if (!state) return;

        this.activeDeck = state.activeDeck === 'B' ? 'B' : 'A';
        this.autoCrossfadeSec = clamp(Number(state.autoCrossfadeSec ?? 8), 0, 20);
        this.masterVolume = clamp(Number(state.masterVolume ?? 0.8), 0, 1);
        this.queue = Array.isArray(state.queue) ? state.queue : [];

        this.masterGain.gain.setTargetAtTime(this.masterVolume, this.ctx.currentTime, 0.04);

        if (state.crossfadeTransition && state.crossfadeTransition.durationSec > 0.1) {
            this.startCrossfadeAnimation(
                state.crossfadeTransition.from,
                state.crossfadeTransition.to,
                state.crossfadeTransition.durationSec
            );
        } else {
            this.crossfadeAnim = null;
            this.setEqualPowerCrossfade(state.crossfader ?? 0, 0.08);
        }

        if (state.decks) {
            this.applyDeckState('A', state.decks.A, isZoneOpen);
            this.applyDeckState('B', state.decks.B, isZoneOpen);
        }
    }

    applySpatial(telemetry, rampSec = 0.25, isZoneOpen = false) {
        if (!telemetry) return;
        const targetGain = clamp(Number(telemetry.gain) || 0, 0, 1);
        const targetPan = clamp(Number(telemetry.pan) || 0, -1, 1);
        const ramp = clamp(Number(rampSec) || 0.25, 0.04, 1.5);
        const now = this.ctx.currentTime;

        const wasSilent = this.currentSpatialGain <= 0.001;
        this.currentSpatialGain = targetGain;

        this.spatialGain.gain.cancelScheduledValues(now);
        this.spatialGain.gain.setValueAtTime(this.spatialGain.gain.value, now);
        this.spatialGain.gain.linearRampToValueAtTime(targetGain, now + ramp);

        this.panner.pan.cancelScheduledValues(now);
        this.panner.pan.setValueAtTime(this.panner.pan.value, now);
        this.panner.pan.linearRampToValueAtTime(targetPan, now + ramp);

        const audibleNow = targetGain > 0.001 || isZoneOpen;
        if (audibleNow && wasSilent) {
            this.syncAudioPlayback(this.decks.A);
            this.syncAudioPlayback(this.decks.B);
        } else if (!audibleNow) {
            if (!this.decks.A.audio.paused) this.decks.A.audio.pause();
            if (!this.decks.B.audio.paused) this.decks.B.audio.pause();
        }
    }

    getVuLevel() {
        this.analyser.getByteTimeDomainData(this.vuBuffer);
        let sumSq = 0;
        for (let i = 0; i < this.vuBuffer.length; i++) {
            const v = (this.vuBuffer[i] - 128) / 128;
            sumSq += v * v;
        }
        const rms = Math.sqrt(sumSq / this.vuBuffer.length);
        return clamp(rms * 2.4, 0, 1);
    }

    destroy() {
        this.crossfadeAnim = null;
        for (const key of ['A', 'B']) {
            const c = this.decks[key];
            try {
                c.audio.pause();
                c.audio.removeAttribute('src');
                c.audio.load();
            } catch (_e) {}
            try { c.source.disconnect(); } catch (_e) {}
            try { c.eqLow.disconnect(); } catch (_e) {}
            try { c.eqMid.disconnect(); } catch (_e) {}
            try { c.eqHigh.disconnect(); } catch (_e) {}
            try { c.channelGain.disconnect(); } catch (_e) {}
            try { c.xfadeGain.disconnect(); } catch (_e) {}
        }
        try { this.mixGain.disconnect(); } catch (_e) {}
        try { this.masterGain.disconnect(); } catch (_e) {}
        try { this.spatialGain.disconnect(); } catch (_e) {}
        try { this.panner.disconnect(); } catch (_e) {}
        try { this.analyser.disconnect(); } catch (_e) {}
    }
}

export class AudioManager {
    constructor() {
        this.engines = new Map();
        this.driftThreshold = 2.0;
        this.defaultRampSec = 0.25;
    }

    getOrCreate(zoneId) {
        if (!zoneId) return null;
        if (!this.engines.has(zoneId)) {
            this.engines.set(zoneId, new ZoneAudioEngine(zoneId, this.driftThreshold));
        }
        return this.engines.get(zoneId);
    }

    get(zoneId) {
        return this.engines.get(zoneId) || null;
    }

    remove(zoneId) {
        const eng = this.engines.get(zoneId);
        if (eng) {
            eng.destroy();
            this.engines.delete(zoneId);
        }
    }

    pruneExcept(validZoneIds) {
        for (const id of Array.from(this.engines.keys())) {
            if (!validZoneIds.has(id)) {
                this.remove(id);
            }
        }
    }

    destroyAll() {
        for (const id of Array.from(this.engines.keys())) {
            this.remove(id);
        }
    }

    unlockAll(openZoneId) {
        ensureAudioContext();
        for (const eng of this.engines.values()) {
            if (eng.currentSpatialGain > 0.001 || eng.zoneId === openZoneId) {
                eng.syncAudioPlayback(eng.decks.A);
                eng.syncAudioPlayback(eng.decks.B);
            }
        }
    }
}
