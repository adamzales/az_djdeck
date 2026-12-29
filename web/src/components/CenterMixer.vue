<script setup>
import { computed } from 'vue';
import { clamp } from '../services/nui.js';
import { useI18n } from '../services/i18n.js';

const { t } = useI18n();
const SEGMENTS = 16;

const props = defineProps({
    masterVolume: { type: Number, default: 0.8 },
    autoCrossfadeSec: { type: Number, default: 8 },
    crossfader: { type: Number, default: 0 },
    vuLevel: { type: Number, default: 0 },
});

const emit = defineEmits(['master-input', 'autofade-change', 'crossfader-input', 'action']);

const pctB = computed(() => Math.round(clamp(props.crossfader, 0, 1) * 100));
const pctA = computed(() => 100 - pctB.value);
const litL = computed(() => Math.round(clamp(props.vuLevel, 0, 1) * SEGMENTS));
const litR = computed(() => Math.max(0, Math.round(clamp(props.vuLevel * 0.94, 0, 1) * SEGMENTS)));

function segColorClass(idx) {
    if (idx >= 14) return 'seg-red';
    if (idx >= 11) return 'seg-amber';
    return 'seg-green';
}

function onMaster(evt, commit) {
    emit('master-input', { value: clamp(parseFloat(evt.target.value) / 100, 0, 1), commit });
}

function onCrossfade(evt, commit) {
    emit('crossfader-input', { value: clamp(parseFloat(evt.target.value) / 100, 0, 1), commit });
}

function onAutoFade(evt, commit) {
    emit('autofade-change', { value: parseInt(evt.target.value, 10) || 0, commit });
}
</script>

<template>
    <section class="mixer">
        <div class="mixer-title">{{ t('ui.mixer.title') }}</div>

        <div class="vu-wrap">
            <div class="vu-head mono">
                <span>{{ t('ui.mixer.output_level') }}</span>
                <span>{{ Math.round(vuLevel * 100) }}%</span>
            </div>
            <div class="vu-row">
                <span class="ch-tag mono">L</span>
                <div class="led-strip">
                    <span
                        v-for="i in SEGMENTS"
                        :key="`l-${i}`"
                        class="led"
                        :class="[segColorClass(i), { lit: i <= litL }]"
                    ></span>
                </div>
            </div>
            <div class="vu-row">
                <span class="ch-tag mono">R</span>
                <div class="led-strip">
                    <span
                        v-for="i in SEGMENTS"
                        :key="`r-${i}`"
                        class="led"
                        :class="[segColorClass(i), { lit: i <= litR }]"
                    ></span>
                </div>
            </div>
        </div>

        <div class="mixer-block">
            <div class="mixer-row-head">
                <label>{{ t('ui.mixer.master_volume') }}</label>
                <span class="mono">{{ Math.round(masterVolume * 100) }}%</span>
            </div>
            <input
                type="range"
                min="0"
                max="100"
                step="1"
                :value="Math.round(masterVolume * 100)"
                @input="onMaster($event, false)"
                @change="onMaster($event, true)"
            />
        </div>

        <div class="mixer-block">
            <div class="mixer-row-head">
                <label>{{ t('ui.mixer.auto_crossfade') }}</label>
                <span class="mono">{{ autoCrossfadeSec > 0 ? `${Math.round(autoCrossfadeSec)} s` : t('common.off') }}</span>
            </div>
            <input
                type="range"
                min="0"
                max="20"
                step="1"
                :value="Math.round(autoCrossfadeSec)"
                @input="onAutoFade($event, false)"
                @change="onAutoFade($event, true)"
            />
            <div class="mixer-hint">{{ t('ui.mixer.auto_crossfade_hint') }}</div>
        </div>

        <div class="mixer-block">
            <div class="mixer-row-head">
                <label>{{ t('ui.mixer.crossfader') }}</label>
                <span class="mono">A {{ pctA }}% / B {{ pctB }}%</span>
            </div>
            <input
                class="xfade-slider"
                type="range"
                min="0"
                max="100"
                step="1"
                :value="pctB"
                @input="onCrossfade($event, false)"
                @change="onCrossfade($event, true)"
            />
            <div class="snap-row">
                <button class="btn btn-xs btn-deck-a" @click="emit('action', { action: 'setCrossfader', value: 0.0 })">A</button>
                <button class="btn btn-xs btn-secondary" @click="emit('action', { action: 'setCrossfader', value: 0.5 })">{{ t('ui.mixer.center') }}</button>
                <button class="btn btn-xs btn-deck-b" @click="emit('action', { action: 'setCrossfader', value: 1.0 })">B</button>
            </div>
        </div>

        <button class="btn btn-primary btn-skip" @click="emit('action', { action: 'skipNext' })">
            ▶▶ {{ t('ui.mixer.skip_next') }}
        </button>
    </section>
</template>

<style scoped>
.mixer {
    background: var(--bg-panel);
    border: 1px solid var(--border);
    border-radius: var(--radius);
    padding: 13px;
    display: flex;
    flex-direction: column;
    justify-content: space-between;
    gap: 10px;
}
.mixer-title {
    text-align: center;
    font-size: 11px;
    font-weight: 800;
    letter-spacing: 2px;
    color: var(--text-muted);
}
.vu-wrap {
    display: flex;
    flex-direction: column;
    gap: 5px;
    background: var(--bg-input);
    padding: 9px 10px;
    border-radius: 9px;
    border: 1px solid var(--border);
}
.vu-head {
    display: flex;
    justify-content: space-between;
    font-size: 9px;
    color: var(--text-muted);
    letter-spacing: 0.8px;
}
.vu-row {
    display: flex;
    align-items: center;
    gap: 6px;
}
.ch-tag {
    font-size: 9px;
    color: var(--text-dim);
    width: 10px;
}
.led-strip {
    flex: 1;
    display: grid;
    grid-template-columns: repeat(16, 1fr);
    gap: 2.5px;
}
.led {
    height: 9px;
    border-radius: 2px;
    background: rgba(148, 163, 184, 0.12);
    transition: background 0.08s ease, box-shadow 0.08s ease, transform 0.08s ease;
}
.led.seg-green.lit {
    background: #22c55e;
    box-shadow: 0 0 6px rgba(34, 197, 94, 0.65);
}
.led.seg-amber.lit {
    background: #f59e0b;
    box-shadow: 0 0 6px rgba(245, 158, 11, 0.65);
}
.led.seg-red.lit {
    background: #ef4444;
    box-shadow: 0 0 7px rgba(239, 68, 68, 0.75);
}

.mixer-block {
    display: flex;
    flex-direction: column;
    gap: 7px;
    background: var(--bg-panel-2);
    border: 1px solid var(--border);
    border-radius: 9px;
    padding: 8px 10px;
}
.mixer-row-head {
    display: flex;
    justify-content: space-between;
    align-items: center;
    font-size: 11px;
}
.mixer-row-head label {
    font-size: 9.5px;
    font-weight: 800;
    color: var(--text-muted);
    letter-spacing: 0.7px;
}
.mixer-hint {
    font-size: 9.5px;
    color: var(--text-dim);
    line-height: 1.25;
}
.xfade-slider {
    background: linear-gradient(90deg, rgba(56, 189, 248, 0.45), rgba(148, 163, 184, 0.2), rgba(244, 114, 182, 0.45));
}
.snap-row {
    display: grid;
    grid-template-columns: 1fr 1.2fr 1fr;
    gap: 6px;
}
.btn-skip {
    width: 100%;
}
</style>
