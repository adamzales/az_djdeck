<script setup>
import { computed } from 'vue';
import { clamp, formatTime } from '../services/nui.js';
import { useI18n } from '../services/i18n.js';

const { t } = useI18n();

const props = defineProps({
    deckKey: { type: String, required: true }, // 'A' | 'B'
    deck: { type: Object, required: true },
    isActive: { type: Boolean, default: false },
    elapsed: { type: Number, default: 0 },
    duration: { type: Number, default: 0 },
});

const emit = defineEmits(['action', 'eq-input', 'vol-input']);

const progressPct = computed(() => {
    if (props.duration > 0) {
        return clamp((props.elapsed / props.duration) * 100, 0, 100);
    }
    return props.deck.playing ? 100 : 0;
});

const durationLabel = computed(() => {
    if (props.duration > 0) return formatTime(props.duration);
    return props.deck.track ? 'LIVE' : '0:00';
});

const thumbStyle = computed(() => {
    const t = props.deck.track?.thumbnail;
    if (!t) return {};
    return { backgroundImage: `url("${String(t).replace(/"/g, '')}")` };
});

function onSeekClick(evt) {
    if (props.duration <= 0) return;
    const rect = evt.currentTarget.getBoundingClientRect();
    const ratio = clamp((evt.clientX - rect.left) / rect.width, 0, 1);
    emit('action', { action: 'seek', deck: props.deckKey, value: ratio * props.duration });
}

function onEqInput(band, evt, commit = false) {
    const db = parseFloat(evt.target.value);
    emit('eq-input', { deck: props.deckKey, band, db, commit });
}

function onVolInput(evt, commit = false) {
    const vol = clamp(parseFloat(evt.target.value) / 100, 0, 1);
    emit('vol-input', { deck: props.deckKey, volume: vol, commit });
}
</script>

<template>
    <section
        class="deck"
        :class="[deckKey === 'A' ? 'deck-a' : 'deck-b', { 'is-live': deck.playing, 'is-on-air': isActive }]"
    >
        <div class="deck-header">
            <div class="deck-title-group">
                <div class="deck-badge">{{ t('ui.deck.deck_label') }} {{ deckKey }}</div>
                <span v-if="isActive" class="deck-active-tag">
                    <span class="eq-bars" :class="{ active: deck.playing }">
                        <i></i><i></i><i></i>
                    </span>
                    {{ t('ui.deck.on_air') }}
                </span>
            </div>
            <button
                class="btn btn-ghost btn-xs"
                @click="emit('action', { action: 'resetEq', deck: deckKey })"
            >
                {{ t('ui.deck.reset_eq') }}
            </button>
        </div>

        <div class="track-card">
            <!-- CDJ Platter / Vinyl Jog Wheel -->
            <div class="platter-ring" :class="{ spinning: deck.playing }">
                <div class="platter-disc" :style="thumbStyle">
                    <template v-if="!deck.track?.thumbnail">
                        <div class="platter-groove"></div>
                        <div class="platter-spindle"></div>
                        <div class="platter-marker"></div>
                    </template>
                </div>
            </div>

            <div class="track-meta">
                <div class="track-title">{{ deck.track?.title || t('ui.deck.no_track') }}</div>
                <div class="track-author">{{ deck.track?.author || t('ui.deck.no_track_hint') }}</div>
                <div v-if="deck.track?.requestedBy" class="track-req">
                    {{ t('ui.deck.added_by') }} {{ deck.track.requestedBy }}
                </div>
            </div>
        </div>

        <div class="progress-wrap">
            <div class="time-row mono">
                <span>{{ formatTime(elapsed) }}</span>
                <span>{{ durationLabel }}</span>
            </div>
            <div class="progress-bar" :title="t('ui.deck.seek_title')" @click="onSeekClick">
                <div class="progress-fill" :style="{ width: `${progressPct.toFixed(2)}%` }">
                    <span class="progress-knob"></span>
                </div>
            </div>
        </div>

        <div class="transport-row">
            <button
                class="btn btn-play"
                :class="{ 'is-playing': deck.playing }"
                @click="emit('action', { action: 'togglePlay', deck: deckKey })"
            >
                {{ deck.playing ? `❚❚ ${t('ui.deck.pause')}` : `▶ ${t('ui.deck.play')}` }}
            </button>
            <button class="btn btn-secondary" @click="emit('action', { action: 'cue', deck: deckKey })">{{ t('ui.deck.cue') }}</button>
            <button class="btn btn-secondary" @click="emit('action', { action: 'stop', deck: deckKey })">■ {{ t('ui.deck.stop') }}</button>
            <button
                class="btn btn-ghost"
                :title="t('ui.deck.from_queue_title')"
                @click="emit('action', { action: 'loadFromQueue', deck: deckKey, index: 1, autoplay: true })"
            >
                {{ t('ui.deck.from_queue') }}
            </button>
        </div>

        <div class="deck-controls">
            <div class="eq-grid">
                <div class="slider-col">
                    <div class="slider-head">
                        <label>{{ t('ui.deck.low') }}</label>
                        <span class="mono val-readout">{{ Number(deck.eq.low).toFixed(1) }} dB</span>
                    </div>
                    <input
                        type="range"
                        min="-12"
                        max="12"
                        step="0.5"
                        :value="deck.eq.low"
                        @input="onEqInput('low', $event, false)"
                        @change="onEqInput('low', $event, true)"
                    />
                </div>
                <div class="slider-col">
                    <div class="slider-head">
                        <label>{{ t('ui.deck.mid') }}</label>
                        <span class="mono val-readout">{{ Number(deck.eq.mid).toFixed(1) }} dB</span>
                    </div>
                    <input
                        type="range"
                        min="-12"
                        max="12"
                        step="0.5"
                        :value="deck.eq.mid"
                        @input="onEqInput('mid', $event, false)"
                        @change="onEqInput('mid', $event, true)"
                    />
                </div>
                <div class="slider-col">
                    <div class="slider-head">
                        <label>{{ t('ui.deck.high') }}</label>
                        <span class="mono val-readout">{{ Number(deck.eq.high).toFixed(1) }} dB</span>
                    </div>
                    <input
                        type="range"
                        min="-12"
                        max="12"
                        step="0.5"
                        :value="deck.eq.high"
                        @input="onEqInput('high', $event, false)"
                        @change="onEqInput('high', $event, true)"
                    />
                </div>
            </div>

            <div class="fader-row">
                <label>{{ t('ui.deck.channel') }} {{ deckKey }}</label>
                <input
                    type="range"
                    min="0"
                    max="100"
                    step="1"
                    :value="Math.round(deck.volume * 100)"
                    @input="onVolInput($event, false)"
                    @change="onVolInput($event, true)"
                />
                <span class="mono val-readout">{{ Math.round(deck.volume * 100) }}%</span>
            </div>
        </div>
    </section>
</template>

<style scoped>
.deck {
    background: var(--bg-panel);
    border: 1px solid var(--border);
    border-radius: var(--radius);
    padding: 13px;
    display: flex;
    flex-direction: column;
    gap: 11px;
    position: relative;
    transition: border-color 0.3s ease, box-shadow 0.35s ease;
}
.deck-a {
    --slider-accent: var(--accent-a);
    --slider-glow: var(--accent-a-glow);
    border-top: 2px solid var(--accent-a);
}
.deck-b {
    --slider-accent: var(--accent-b);
    --slider-glow: var(--accent-b-glow);
    border-top: 2px solid var(--accent-b);
}
.deck-a.is-live {
    box-shadow: inset 0 1px 28px rgba(56, 189, 248, 0.08), 0 0 24px rgba(56, 189, 248, 0.08);
    border-color: rgba(56, 189, 248, 0.35);
}
.deck-b.is-live {
    box-shadow: inset 0 1px 28px rgba(244, 114, 182, 0.08), 0 0 24px rgba(244, 114, 182, 0.08);
    border-color: rgba(244, 114, 182, 0.35);
}
.deck-header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 8px;
}
.deck-title-group {
    display: flex;
    align-items: center;
    gap: 8px;
}
.deck-badge {
    font-weight: 800;
    font-size: 13px;
    letter-spacing: 0.9px;
}
.deck-a .deck-badge { color: var(--accent-a); }
.deck-b .deck-badge { color: var(--accent-b); }

.deck-active-tag {
    display: inline-flex;
    align-items: center;
    gap: 5px;
    font-size: 10px;
    font-weight: 800;
    padding: 3px 9px;
    border-radius: 999px;
    background: rgba(34, 197, 94, 0.16);
    color: var(--accent-green);
    border: 1px solid rgba(34, 197, 94, 0.45);
    letter-spacing: 0.7px;
}
.eq-bars {
    display: inline-flex;
    align-items: flex-end;
    gap: 2px;
    height: 10px;
}
.eq-bars i {
    display: block;
    width: 2.5px;
    height: 4px;
    border-radius: 2px;
    background: var(--accent-green);
}
.eq-bars.active i:nth-child(1) { animation: eqBounce 0.65s ease-in-out infinite; }
.eq-bars.active i:nth-child(2) { animation: eqBounce 0.52s ease-in-out 0.16s infinite; }
.eq-bars.active i:nth-child(3) { animation: eqBounce 0.74s ease-in-out 0.30s infinite; }

@keyframes eqBounce {
    0%, 100% { height: 3px; }
    50% { height: 10px; }
}

.track-card {
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 9px 10px;
    background: var(--bg-panel-2);
    border: 1px solid var(--border);
    border-radius: 10px;
}

/* CDJ Platter Jog Wheel */
.platter-ring {
    width: 58px;
    height: 58px;
    border-radius: 50%;
    padding: 3px;
    flex-shrink: 0;
    background: conic-gradient(
        from 0deg,
        var(--slider-accent) 0deg,
        rgba(148, 163, 184, 0.18) 120deg,
        var(--slider-accent) 240deg,
        rgba(148, 163, 184, 0.18) 360deg
    );
    box-shadow: 0 0 0 1px rgba(255, 255, 255, 0.06);
    transition: box-shadow 0.3s ease;
}
.platter-ring.spinning {
    animation: platterSpin 3.2s linear infinite;
    box-shadow: 0 0 16px var(--slider-glow);
}
@keyframes platterSpin {
    from { transform: rotate(0deg); }
    to { transform: rotate(360deg); }
}
.platter-disc {
    width: 100%;
    height: 100%;
    border-radius: 50%;
    background: radial-gradient(circle at center, #1e293b 0%, #0b0f1b 62%, #05070e 100%);
    background-size: cover;
    background-position: center;
    position: relative;
    display: flex;
    align-items: center;
    justify-content: center;
    overflow: hidden;
}
.platter-groove {
    width: 72%;
    height: 72%;
    border-radius: 50%;
    border: 1px dashed rgba(148, 163, 184, 0.28);
}
.platter-spindle {
    position: absolute;
    width: 14px;
    height: 14px;
    border-radius: 50%;
    background: var(--slider-accent);
    border: 3px solid #0b0e17;
    box-shadow: 0 0 8px var(--slider-glow);
}
.platter-marker {
    position: absolute;
    top: 4px;
    width: 4px;
    height: 8px;
    border-radius: 2px;
    background: #f8fafc;
}

.track-meta {
    min-width: 0;
    flex: 1;
}
.track-title {
    font-size: 13.5px;
    font-weight: 700;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
}
.track-author {
    font-size: 11px;
    color: var(--text-muted);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
    margin-top: 2px;
}
.track-req {
    font-size: 10px;
    color: var(--text-dim);
    margin-top: 2px;
}

.progress-wrap {
    display: flex;
    flex-direction: column;
    gap: 5px;
}
.time-row {
    display: flex;
    justify-content: space-between;
    font-size: 11px;
    color: var(--text-muted);
}
.progress-bar {
    height: 9px;
    background: var(--bg-input);
    border-radius: 999px;
    cursor: pointer;
    border: 1px solid var(--border);
    position: relative;
}
.progress-fill {
    height: 100%;
    border-radius: 999px;
    position: relative;
    transition: width 0.14s linear;
}
.deck-a .progress-fill {
    background: linear-gradient(90deg, #0284c7, var(--accent-a));
    box-shadow: 0 0 10px rgba(56, 189, 248, 0.35);
}
.deck-b .progress-fill {
    background: linear-gradient(90deg, #db2777, var(--accent-b));
    box-shadow: 0 0 10px rgba(244, 114, 182, 0.35);
}
.progress-knob {
    position: absolute;
    right: -4px;
    top: 50%;
    width: 11px;
    height: 11px;
    border-radius: 50%;
    background: #fff;
    border: 2px solid var(--slider-accent);
    transform: translateY(-50%) scale(0);
    transition: transform 0.16s var(--ease-spring);
}
.progress-bar:hover .progress-knob {
    transform: translateY(-50%) scale(1);
}

.transport-row {
    display: flex;
    gap: 6px;
}
.transport-row .btn {
    flex: 1;
}

.deck-controls {
    display: flex;
    flex-direction: column;
    gap: 10px;
    padding-top: 2px;
}
.eq-grid {
    display: grid;
    grid-template-columns: repeat(3, minmax(0, 1fr));
    gap: 8px;
}
.slider-col {
    display: flex;
    flex-direction: column;
    gap: 8px;
    background: var(--bg-panel-2);
    border: 1px solid var(--border);
    border-radius: 9px;
    padding: 8px 9px;
    transition: border-color 0.2s ease;
}
.slider-col:hover {
    border-color: var(--border-strong);
}
.slider-head {
    display: flex;
    justify-content: space-between;
    align-items: center;
}
.slider-col label, .fader-row label {
    font-size: 9.5px;
    font-weight: 800;
    color: var(--text-muted);
    letter-spacing: 0.7px;
}
.val-readout {
    font-size: 10.5px;
    color: var(--text-main);
    text-align: right;
}
.fader-row {
    display: grid;
    grid-template-columns: 64px 1fr 44px;
    align-items: center;
    gap: 8px;
    background: var(--bg-panel-2);
    border: 1px solid var(--border);
    border-radius: 9px;
    padding: 8px 11px;
}
</style>
