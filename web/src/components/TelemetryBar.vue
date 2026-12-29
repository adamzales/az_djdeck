<script setup>
import { computed } from 'vue';

const props = defineProps({
    zone: { type: Object, default: null },
    zoneId: { type: String, default: '' },
    telemetry: { type: Object, default: null },
    audioSuspended: { type: Boolean, default: false },
});

const emit = defineEmits(['unlock-audio', 'close']);

const modeLabel = computed(() => String(props.telemetry?.mode || props.zone?.mode || 'hybrid').toUpperCase());
const roomDisplay = computed(() => {
    if (!props.telemetry) return 'Mimo dosah';
    const prefix = props.telemetry.sourceType === 'outdoor' ? 'Outdoor: ' : '';
    return `${prefix}${props.telemetry.roomLabel || 'Mimo dosah'}`;
});
const distanceDisplay = computed(() => {
    const d = props.telemetry?.distance;
    return typeof d === 'number' && d >= 0 ? `${d.toFixed(1)} m` : '-- m';
});
const gainPct = computed(() => `${Math.round((props.telemetry?.gain || 0) * 100)}%`);
const panDisplay = computed(() => (props.telemetry?.pan || 0).toFixed(2));
const bucketIntDisplay = computed(() => `${props.telemetry?.bucket ?? 0} / ${props.telemetry?.interiorId ?? 0}`);
</script>

<template>
    <header class="topbar">
        <div class="brand">
            <div class="brand-logo mono">AZ</div>
            <div>
                <div class="brand-title">{{ zone?.label || zoneId || 'AZ DJ DECK' }}</div>
                <div class="brand-sub mono">az_djdeck • {{ zoneId }}</div>
            </div>
        </div>

        <div class="telemetry-bar">
            <div class="tele-pill">
                <span class="tele-label">REŽIM</span>
                <span class="tele-value badge-mode">{{ modeLabel }}</span>
            </div>
            <div class="tele-pill">
                <span class="tele-label">MÍSTNOST / ZDROJ</span>
                <span class="tele-value">{{ roomDisplay }}</span>
            </div>
            <div class="tele-pill">
                <span class="tele-label">VZDÁLENOST</span>
                <span class="tele-value mono">{{ distanceDisplay }}</span>
            </div>
            <div class="tele-pill">
                <span class="tele-label">GAIN</span>
                <span class="tele-value mono accent-green">{{ gainPct }}</span>
            </div>
            <div class="tele-pill">
                <span class="tele-label">PAN</span>
                <span class="tele-value mono">{{ panDisplay }}</span>
            </div>
            <div class="tele-pill">
                <span class="tele-label">BUCKET / INT</span>
                <span class="tele-value mono">{{ bucketIntDisplay }}</span>
            </div>
        </div>

        <div class="topbar-actions">
            <button
                v-if="audioSuspended"
                class="btn btn-warning pulse-unlock"
                title="Klikni pro povolení zvuku v CEF"
                @click="emit('unlock-audio')"
            >
                🔊 Aktivovat zvuk
            </button>
            <button class="btn btn-close" title="Zavřít (ESC)" @click="emit('close')">✕</button>
        </div>
    </header>
</template>

<style scoped>
.topbar {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    padding-bottom: 12px;
    border-bottom: 1px solid var(--border);
}
.brand {
    display: flex;
    align-items: center;
    gap: 11px;
    min-width: 185px;
}
.brand-logo {
    width: 34px;
    height: 34px;
    border-radius: 9px;
    display: flex;
    align-items: center;
    justify-content: center;
    font-size: 13px;
    font-weight: 900;
    letter-spacing: 0.5px;
    color: #fff;
    background: linear-gradient(135deg, var(--accent-a), #6366f1 55%, var(--accent-b));
    box-shadow: 0 0 18px rgba(56, 189, 248, 0.4);
    animation: logoGlow 4s ease-in-out infinite;
}
@keyframes logoGlow {
    0%, 100% { box-shadow: 0 0 14px rgba(56, 189, 248, 0.35); }
    50% { box-shadow: 0 0 22px rgba(244, 114, 182, 0.45); }
}
.brand-title {
    font-size: 16px;
    font-weight: 700;
    letter-spacing: 0.3px;
}
.brand-sub {
    font-size: 10.5px;
    color: var(--text-muted);
}
.telemetry-bar {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 8px;
    flex: 1;
    justify-content: center;
}
.tele-pill {
    display: flex;
    flex-direction: column;
    gap: 1px;
    padding: 5px 11px;
    background: rgba(17, 23, 38, 0.85);
    border: 1px solid var(--border);
    border-radius: 9px;
    min-width: 82px;
    transition: border-color 0.2s ease, transform 0.2s var(--ease-spring);
}
.tele-pill:hover {
    border-color: var(--border-strong);
    transform: translateY(-1px);
}
.tele-label {
    font-size: 8.5px;
    letter-spacing: 0.75px;
    color: var(--text-muted);
    font-weight: 700;
}
.tele-value {
    font-size: 12px;
    font-weight: 600;
    color: var(--text-main);
    white-space: nowrap;
}
.badge-mode {
    color: var(--accent-a);
}
.accent-green {
    color: var(--accent-green);
}
.topbar-actions {
    display: flex;
    align-items: center;
    gap: 8px;
}
.pulse-unlock {
    animation: unlockPulse 2s ease-in-out infinite;
}
@keyframes unlockPulse {
    0%, 100% { box-shadow: 0 0 0 0 rgba(245, 158, 11, 0.45); }
    50% { box-shadow: 0 0 0 6px rgba(245, 158, 11, 0); }
}
</style>
