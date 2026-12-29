<script setup>
import { computed } from 'vue';
import { clamp } from '../services/nui.js';
import { useI18n } from '../services/i18n.js';

const { t } = useI18n();

const props = defineProps({
    data: { type: Object, required: true },
});

const gainPct = computed(() => Math.round(clamp(props.data?.telemetry?.gain || 0, 0, 1) * 100));
const panVal = computed(() => clamp(props.data?.telemetry?.pan || 0, -1, 1));
const panLeftPct = computed(() => ((panVal.value + 1) / 2) * 100);
</script>

<template>
    <aside class="debug-overlay">
        <div class="debug-head">
            <span class="dot"></span>
            <span>{{ t('ui.debug.title') }}</span>
            <span class="tag mono">{{ t('ui.debug.live') }}</span>
        </div>

        <div class="debug-grid mono">
            <div class="kv">
                <span class="k">{{ t('ui.debug.coords') }}</span>
                <span class="v">
                    {{ Number(data.snapshot?.coords?.x || 0).toFixed(2) }},
                    {{ Number(data.snapshot?.coords?.y || 0).toFixed(2) }},
                    {{ Number(data.snapshot?.coords?.z || 0).toFixed(2) }}
                </span>
            </div>
            <div class="kv-row">
                <div class="kv">
                    <span class="k">{{ t('ui.debug.heading') }}</span>
                    <span class="v">{{ Number(data.snapshot?.heading || 0).toFixed(1) }}°</span>
                </div>
                <div class="kv">
                    <span class="k">{{ t('ui.debug.bucket') }}</span>
                    <span class="v c-warn">{{ data.snapshot?.bucket ?? 0 }}</span>
                </div>
                <div class="kv">
                    <span class="k">{{ t('ui.debug.interior') }}</span>
                    <span class="v c-green">{{ data.snapshot?.interiorId ?? 0 }}</span>
                </div>
            </div>
            <div class="kv">
                <span class="k">{{ t('ui.debug.room_key') }}</span>
                <span class="v">{{ data.snapshot?.roomKey ?? 0 }}</span>
            </div>
        </div>

        <div class="divider"></div>

        <div v-if="data.telemetry" class="zone-block">
            <div class="zone-title-row">
                <strong>{{ data.telemetry.zoneLabel || data.telemetry.zoneId }}</strong>
                <span class="mode-badge mono">{{ String(data.telemetry.mode || 'hybrid').toUpperCase() }}</span>
            </div>
            <div class="zone-sub">
                {{ t('ui.debug.source') }} <strong>{{ data.telemetry.roomLabel || t('common.out_of_range') }}</strong>&#32;<span class="muted">({{ data.telemetry.sourceType || 'none' }})</span>
            </div>
            <div class="zone-sub mono">
                {{ t('ui.debug.distance') }}
                <strong>{{ data.telemetry.distance >= 0 ? `${data.telemetry.distance.toFixed(2)} m` : '--' }}</strong>
            </div>

            <div class="meter-row">
                <div class="meter-head mono">
                    <span>{{ t('ui.debug.gain') }}</span>
                    <span class="c-green">{{ gainPct }}%</span>
                </div>
                <div class="bar-track">
                    <div class="bar-fill" :style="{ width: `${gainPct}%` }"></div>
                </div>
            </div>

            <div class="meter-row">
                <div class="meter-head mono">
                    <span>{{ t('ui.debug.pan') }}</span>
                    <span>{{ panVal.toFixed(2) }}</span>
                </div>
                <div class="pan-track">
                    <div class="pan-center"></div>
                    <div class="pan-dot" :style="{ left: `${panLeftPct}%` }"></div>
                </div>
            </div>
        </div>
        <div v-else class="muted">{{ t('ui.debug.no_zone') }}</div>
    </aside>
</template>

<style scoped>
.debug-overlay {
    position: fixed;
    top: 22px;
    right: 22px;
    width: 315px;
    padding: 13px 15px;
    background: rgba(10, 14, 24, 0.88);
    backdrop-filter: blur(14px);
    border: 1px solid rgba(56, 189, 248, 0.42);
    border-radius: 12px;
    box-shadow: 0 18px 42px rgba(0, 0, 0, 0.62), inset 0 1px 0 rgba(255, 255, 255, 0.08);
    pointer-events: none;
    z-index: 50;
    display: flex;
    flex-direction: column;
    gap: 8px;
}
.debug-head {
    display: flex;
    align-items: center;
    gap: 8px;
    font-size: 11px;
    font-weight: 800;
    letter-spacing: 0.9px;
    color: var(--accent-a);
}
.dot {
    width: 8px;
    height: 8px;
    border-radius: 50%;
    background: var(--accent-green);
    box-shadow: 0 0 8px var(--accent-green);
    animation: liveDot 1.8s ease-in-out infinite;
}
@keyframes liveDot {
    0%, 100% { transform: scale(1); opacity: 1; }
    50% { transform: scale(1.25); opacity: 0.65; }
}
.tag {
    margin-left: auto;
    font-size: 9px;
    padding: 2px 7px;
    border-radius: 999px;
    background: rgba(34, 197, 94, 0.18);
    color: var(--accent-green);
}
.debug-grid {
    display: flex;
    flex-direction: column;
    gap: 6px;
}
.kv-row {
    display: grid;
    grid-template-columns: repeat(3, 1fr);
    gap: 6px;
}
.kv {
    background: rgba(20, 26, 41, 0.85);
    border: 1px solid var(--border);
    border-radius: 7px;
    padding: 5px 7px;
    display: flex;
    flex-direction: column;
    gap: 1px;
}
.k {
    font-size: 8.5px;
    color: var(--text-muted);
}
.v {
    font-size: 11px;
    font-weight: 700;
}
.c-warn { color: var(--accent-warn); }
.c-green { color: var(--accent-green); }
.divider {
    height: 1px;
    background: var(--border);
}
.zone-block {
    display: flex;
    flex-direction: column;
    gap: 6px;
}
.zone-title-row {
    display: flex;
    justify-content: space-between;
    align-items: center;
    font-size: 12.5px;
}
.mode-badge {
    font-size: 9.5px;
    font-weight: 800;
    padding: 2px 7px;
    border-radius: 6px;
    background: rgba(56, 189, 248, 0.18);
    color: var(--accent-a);
}
.zone-sub {
    font-size: 11px;
    color: #cbd5e1;
}
.muted {
    color: var(--text-muted);
    font-size: 11px;
}
.meter-row {
    display: flex;
    flex-direction: column;
    gap: 4px;
}
.meter-head {
    display: flex;
    justify-content: space-between;
    font-size: 10px;
    color: var(--text-muted);
}
.bar-track {
    height: 7px;
    background: #171c2b;
    border-radius: 999px;
    overflow: hidden;
}
.bar-fill {
    height: 100%;
    background: linear-gradient(90deg, #0284c7, #22c55e);
    box-shadow: 0 0 10px rgba(34, 197, 94, 0.4);
    transition: width 0.22s var(--ease-smooth);
}
.pan-track {
    position: relative;
    height: 7px;
    background: #171c2b;
    border-radius: 999px;
}
.pan-center {
    position: absolute;
    left: 50%;
    top: 0;
    bottom: 0;
    width: 2px;
    background: rgba(148, 163, 184, 0.45);
    transform: translateX(-50%);
}
.pan-dot {
    position: absolute;
    top: 50%;
    width: 11px;
    height: 11px;
    border-radius: 50%;
    background: var(--accent-a);
    border: 2px solid #0b0e17;
    box-shadow: 0 0 8px var(--accent-a-glow);
    transform: translate(-50%, -50%);
    transition: left 0.22s var(--ease-smooth);
}
</style>
