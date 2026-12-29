<script setup>
import { ref } from 'vue';
import { formatTime } from '../services/nui.js';
import { useI18n } from '../services/i18n.js';

const { t } = useI18n();

defineProps({
    queue: { type: Array, default: () => [] },
    resolving: { type: Boolean, default: false },
    statusText: { type: String, default: '' },
    statusKind: { type: String, default: '' },
});

const emit = defineEmits(['resolve', 'action']);

const urlInput = ref('');

function submitUrl(targetDeck = null) {
    const trimmed = urlInput.value.trim();
    emit('resolve', {
        url: trimmed,
        targetDeck,
        onSuccess: () => {
            urlInput.value = '';
        },
    });
}
</script>

<template>
    <section class="queue-section">
        <div class="url-bar">
            <input
                v-model="urlInput"
                type="text"
                :placeholder="t('ui.queue.url_placeholder')"
                autocomplete="off"
                @keydown.enter.prevent="submitUrl(null)"
            />
            <button class="btn btn-primary" :disabled="resolving" @click="submitUrl(null)">
                {{ resolving ? t('ui.queue.loading') : t('ui.queue.add_queue') }}
            </button>
            <button class="btn btn-deck-a" :disabled="resolving" @click="submitUrl('A')">{{ t('ui.queue.load_a') }}</button>
            <button class="btn btn-deck-b" :disabled="resolving" @click="submitUrl('B')">{{ t('ui.queue.load_b') }}</button>
        </div>

        <Transition name="tab-fade">
            <div v-if="statusText" class="status-line" :class="statusKind">{{ statusText }}</div>
        </Transition>

        <div class="queue-header">
            <div class="queue-title">{{ t('ui.queue.title') }} ({{ queue.length }})</div>
            <button class="btn btn-ghost btn-xs" @click="emit('action', { action: 'clearQueue' })">
                {{ t('ui.queue.clear') }}
            </button>
        </div>

        <div class="queue-list">
            <div v-if="queue.length === 0" class="queue-empty">
                {{ t('ui.queue.empty') }}
            </div>
            <TransitionGroup v-else name="qitem" tag="div" class="queue-items-wrap">
                <div v-for="(item, idx) in queue" :key="item.id || idx" class="queue-item">
                    <div class="queue-item-left">
                        <div class="queue-index mono">#{{ idx + 1 }}</div>
                        <div class="queue-info">
                            <div class="queue-track-title">{{ item.title }}</div>
                            <div class="queue-track-sub">
                                {{ item.author }} • {{ item.duration > 0 ? formatTime(item.duration) : 'LIVE' }}
                                <template v-if="item.requestedBy"> • {{ item.requestedBy }}</template>
                            </div>
                        </div>
                    </div>
                    <div class="queue-item-actions">
                        <button
                            class="btn btn-xs btn-deck-a"
                            @click="emit('action', { action: 'loadFromQueue', deck: 'A', index: idx + 1, autoplay: true })"
                        >
                            A
                        </button>
                        <button
                            class="btn btn-xs btn-deck-b"
                            @click="emit('action', { action: 'loadFromQueue', deck: 'B', index: idx + 1, autoplay: true })"
                        >
                            B
                        </button>
                        <button
                            class="btn btn-xs btn-ghost"
                            @click="emit('action', { action: 'moveQueueItem', index: idx + 1, direction: -1 })"
                        >
                            ↑
                        </button>
                        <button
                            class="btn btn-xs btn-ghost"
                            @click="emit('action', { action: 'moveQueueItem', index: idx + 1, direction: 1 })"
                        >
                            ↓
                        </button>
                        <button
                            class="btn btn-xs btn-ghost"
                            @click="emit('action', { action: 'removeQueueItem', index: idx + 1 })"
                        >
                            ✕
                        </button>
                    </div>
                </div>
            </TransitionGroup>
        </div>
    </section>
</template>

<style scoped>
.queue-section {
    background: var(--bg-panel);
    border: 1px solid var(--border);
    border-radius: var(--radius);
    padding: 12px 13px;
    display: flex;
    flex-direction: column;
    gap: 8px;
    min-height: 195px;
    max-height: 295px;
}
.url-bar {
    display: flex;
    gap: 8px;
}
.url-bar input[type="text"] {
    flex: 1;
}
.status-line {
    font-size: 11px;
    color: var(--text-muted);
}
.status-line.ok { color: var(--accent-green); }
.status-line.err { color: var(--accent-danger); }

.queue-header {
    display: flex;
    align-items: center;
    justify-content: space-between;
}
.queue-title {
    font-size: 10.5px;
    font-weight: 800;
    letter-spacing: 0.9px;
    color: var(--text-muted);
}
.queue-list {
    overflow-y: auto;
    padding-right: 4px;
}
.queue-items-wrap {
    display: flex;
    flex-direction: column;
    gap: 6px;
}
.queue-empty {
    text-align: center;
    padding: 18px;
    font-size: 12px;
    color: var(--text-muted);
}
.queue-item {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 10px;
    padding: 7px 11px;
    background: var(--bg-panel-2);
    border: 1px solid var(--border);
    border-radius: 9px;
    transition: border-color 0.18s ease, background 0.18s ease, transform 0.2s var(--ease-spring);
}
.queue-item:hover {
    border-color: var(--border-strong);
    background: rgba(32, 42, 66, 0.92);
    transform: translateX(2px);
}
.queue-item-left {
    display: flex;
    align-items: center;
    gap: 10px;
    min-width: 0;
    flex: 1;
}
.queue-index {
    width: 24px;
    text-align: center;
    font-size: 11px;
    color: var(--text-muted);
    flex-shrink: 0;
}
.queue-info {
    min-width: 0;
    flex: 1;
}
.queue-track-title {
    font-size: 12.5px;
    font-weight: 600;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
}
.queue-track-sub {
    font-size: 10.5px;
    color: var(--text-muted);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
}
.queue-item-actions {
    display: flex;
    align-items: center;
    gap: 5px;
    flex-shrink: 0;
}

/* Queue TransitionGroup */
.qitem-enter-active,
.qitem-leave-active,
.qitem-move {
    transition: all 0.28s var(--ease-spring);
}
.qitem-enter-from,
.qitem-leave-to {
    opacity: 0;
    transform: translateY(-8px) scale(0.98);
}
</style>
