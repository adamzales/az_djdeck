<script setup>
import TelemetryBar from './TelemetryBar.vue';
import DeckPanel from './DeckPanel.vue';
import CenterMixer from './CenterMixer.vue';
import QueuePanel from './QueuePanel.vue';

defineProps({
    zone: { type: Object, default: null },
    zoneId: { type: String, required: true },
    state: { type: Object, required: true },
    telemetry: { type: Object, default: null },
    elapsed: { type: Object, required: true },
    durations: { type: Object, required: true },
    vuLevel: { type: Number, default: 0 },
    audioSuspended: { type: Boolean, default: false },
    resolving: { type: Boolean, default: false },
    statusText: { type: String, default: '' },
    statusKind: { type: String, default: '' },
});

const emit = defineEmits([
    'unlock-audio',
    'close',
    'action',
    'eq-input',
    'vol-input',
    'master-input',
    'autofade-change',
    'crossfader-input',
    'resolve',
]);
</script>

<template>
    <div class="backdrop">
        <div class="console">
            <div class="ambient ambient-a" :class="{ active: state.decks.A.playing }"></div>
            <div class="ambient ambient-b" :class="{ active: state.decks.B.playing }"></div>

            <div class="console-inner">
                <TelemetryBar
                    :zone="zone"
                    :zone-id="zoneId"
                    :telemetry="telemetry"
                    :audio-suspended="audioSuspended"
                    @unlock-audio="emit('unlock-audio')"
                    @close="emit('close')"
                />

                <main class="workspace">
                    <DeckPanel
                        deck-key="A"
                        :deck="state.decks.A"
                        :is-active="state.activeDeck === 'A'"
                        :elapsed="elapsed.A"
                        :duration="durations.A"
                        @action="emit('action', $event)"
                        @eq-input="emit('eq-input', $event)"
                        @vol-input="emit('vol-input', $event)"
                    />

                    <CenterMixer
                        :master-volume="state.masterVolume"
                        :auto-crossfade-sec="state.autoCrossfadeSec"
                        :crossfader="state.crossfader"
                        :vu-level="vuLevel"
                        @master-input="emit('master-input', $event)"
                        @autofade-change="emit('autofade-change', $event)"
                        @crossfader-input="emit('crossfader-input', $event)"
                        @action="emit('action', $event)"
                    />

                    <DeckPanel
                        deck-key="B"
                        :deck="state.decks.B"
                        :is-active="state.activeDeck === 'B'"
                        :elapsed="elapsed.B"
                        :duration="durations.B"
                        @action="emit('action', $event)"
                        @eq-input="emit('eq-input', $event)"
                        @vol-input="emit('vol-input', $event)"
                    />
                </main>

                <QueuePanel
                    :queue="state.queue"
                    :resolving="resolving"
                    :status-text="statusText"
                    :status-kind="statusKind"
                    @resolve="emit('resolve', $event)"
                    @action="emit('action', $event)"
                />
            </div>
        </div>
    </div>
</template>

<style scoped>
.console {
    position: relative;
    width: min(1240px, 96vw);
    max-height: 92vh;
    padding: 16px;
    background: var(--bg-console);
    backdrop-filter: blur(18px);
    border: 1px solid rgba(148, 163, 184, 0.22);
    border-radius: 16px;
    box-shadow:
        0 28px 70px rgba(0, 0, 0, 0.78),
        inset 0 1px 0 rgba(255, 255, 255, 0.08);
    overflow: hidden;
}
.console-inner {
    position: relative;
    z-index: 2;
    display: flex;
    flex-direction: column;
    gap: 12px;
}
.ambient {
    position: absolute;
    width: 360px;
    height: 360px;
    border-radius: 50%;
    filter: blur(90px);
    pointer-events: none;
    z-index: 0;
    opacity: 0.14;
    transition: opacity 0.6s ease, transform 0.6s ease;
}
.ambient-a {
    top: -120px;
    left: -80px;
    background: var(--accent-a);
}
.ambient-b {
    top: -120px;
    right: -80px;
    background: var(--accent-b);
}
.ambient.active {
    opacity: 0.28;
    animation: ambientPulse 4.5s ease-in-out infinite;
}
@keyframes ambientPulse {
    0%, 100% { transform: scale(1); opacity: 0.22; }
    50% { transform: scale(1.12); opacity: 0.32; }
}
.workspace {
    display: grid;
    grid-template-columns: 1fr 260px 1fr;
    gap: 12px;
}
</style>
