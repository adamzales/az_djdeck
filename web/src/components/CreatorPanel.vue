<script setup>
import { computed, reactive, ref, watch } from 'vue';
import { useI18n } from '../services/i18n.js';

const { t } = useI18n();

const props = defineProps({
    zones: { type: Object, default: () => ({}) },
    snapshot: { type: Object, required: true },
    debugEnabled: { type: Boolean, default: false },
    saving: { type: Boolean, default: false },
    feedback: { type: Object, default: null },
    initialTab: { type: String, default: 'general' },
});

const emit = defineEmits([
    'close',
    'refresh-snapshot',
    'save-zone',
    'delete-zone',
    'reset-zone',
    'teleport-booth',
    'toggle-debug',
]);

const selectedZoneId = ref('');
const activeTab = ref(props.initialTab || 'general');
const confirmDeleteOpen = ref(false);

watch(
    () => props.initialTab,
    (tab) => {
        if (tab) activeTab.value = tab;
    }
);

const draft = reactive({
    id: '',
    label: '',
    mode: 'hybrid',
    source: 'saved',
    jobsText: '',
    target: {
        coords: { x: 0, y: 0, z: 0 },
        size: { x: 1.8, y: 1.0, z: 1.4 },
        rotation: 0,
        distance: 2.5,
    },
    rooms: [],
    outdoor: {
        enabled: false,
        label: 'Před vchodem',
        coords: { x: 0, y: 0, z: 0 },
        maxDistance: 28.0,
        maxGain: 0.4,
        bucket: 0,
    },
});

const sortedZones = computed(() => {
    return Object.values(props.zones || {}).sort((a, b) =>
        String(a.label || a.id).localeCompare(String(b.label || b.id))
    );
});

function formatJobs(jobs) {
    if (!jobs || typeof jobs !== 'object') return '';
    return Object.entries(jobs)
        .sort(([a], [b]) => a.localeCompare(b))
        .map(([k, v]) => `${k}:${v}`)
        .join(', ');
}

function parseJobs(str) {
    if (!str || !str.trim()) return null;
    const out = {};
    let count = 0;
    for (const part of str.split(',')) {
        const m = part.trim().match(/^([a-zA-Z0-9_-]+)(?::(\d+))?$/);
        if (m) {
            out[m[1]] = parseInt(m[2] || '0', 10) || 0;
            count++;
        }
    }
    return count > 0 ? out : null;
}

function slugify(str) {
    return String(str || '')
        .toLowerCase()
        .replace(/[^a-z0-9_-]+/g, '_')
        .replace(/_+/g, '_')
        .replace(/^_+|_+$/g, '');
}

let roomUidSeq = 1;
function loadZoneIntoDraft(z) {
    if (!z) return;
    selectedZoneId.value = z.id;
    confirmDeleteOpen.value = false;
    draft.id = z.id || '';
    draft.label = z.label || '';
    draft.mode = z.mode || 'hybrid';
    draft.source = z.source || 'saved';
    draft.jobsText = formatJobs(z.jobs);
    draft.target = {
        coords: { ...(z.target?.coords || { x: 0, y: 0, z: 0 }) },
        size: { x: 1.8, y: 1.0, z: 1.4, ...(z.target?.size || {}) },
        rotation: Number(z.target?.rotation || 0),
        distance: Number(z.target?.distance || 2.5),
    };
    draft.rooms = (z.rooms || []).map((r, i) => ({
        _uid: roomUidSeq++,
        id: r.id || `room_${i + 1}`,
        label: r.label || `Místnost ${i + 1}`,
        coords: { ...(r.coords || draft.target.coords) },
        radius: Number(r.radius ?? 15.0),
        gain: Number(r.gain ?? 1.0),
        bucket: r.bucket ?? -1,
        interiorId: r.interiorId ?? 0,
    }));
    draft.outdoor = {
        enabled: Boolean(z.outdoor?.enabled),
        label: z.outdoor?.label || 'Před vchodem',
        coords: { ...(z.outdoor?.coords || draft.target.coords) },
        maxDistance: Number(z.outdoor?.maxDistance ?? 28.0),
        maxGain: Number(z.outdoor?.maxGain ?? 0.4),
        bucket: z.outdoor?.bucket ?? -1,
    };
}

function startNewZone() {
    selectedZoneId.value = '__new__';
    confirmDeleteOpen.value = false;
    activeTab.value = 'general';
    const c = props.snapshot?.coords || { x: 0, y: 0, z: 0 };
    const b = props.snapshot?.bucket ?? 0;
    const iid = props.snapshot?.interiorId ?? 0;

    draft.id = '';
    draft.label = t('ui.creator.new_zone_default');
    draft.mode = 'hybrid';
    draft.source = 'new';
    draft.jobsText = '';
    draft.target = {
        coords: { ...c },
        size: { x: 1.8, y: 1.0, z: 1.4 },
        rotation: Number(props.snapshot?.heading || 0),
        distance: 2.5,
    };
    draft.rooms = [
        {
            _uid: roomUidSeq++,
            id: 'main_room',
            label: t('common.room_default'),
            coords: { ...c },
            radius: 20.0,
            gain: 1.0,
            bucket: b,
            interiorId: iid > 0 ? iid : 0,
        },
    ];
    draft.outdoor = {
        enabled: true,
        label: t('common.outdoor_default'),
        coords: { ...c },
        maxDistance: 28.0,
        maxGain: 0.4,
        bucket: b,
    };
}

watch(
    () => props.zones,
    (zones) => {
        const list = Object.values(zones || {});
        if (!selectedZoneId.value && list.length > 0) {
            loadZoneIntoDraft(list[0]);
        } else if (selectedZoneId.value && selectedZoneId.value !== '__new__' && zones?.[selectedZoneId.value]) {
            loadZoneIntoDraft(zones[selectedZoneId.value]);
        }
    },
    { immediate: true, deep: true }
);

function moveTargetHere() {
    draft.target.coords = { ...(props.snapshot?.coords || { x: 0, y: 0, z: 0 }) };
    draft.target.rotation = Number(props.snapshot?.heading || 0);
}

function addRoomHere() {
    const c = props.snapshot?.coords || { x: 0, y: 0, z: 0 };
    const idx = draft.rooms.length + 1;
    draft.rooms.push({
        _uid: roomUidSeq++,
        id: `room_${idx}`,
        label: `Místnost ${idx}`,
        coords: { ...c },
        radius: 14.0,
        gain: 0.85,
        bucket: props.snapshot?.bucket ?? 0,
        interiorId: (props.snapshot?.interiorId ?? 0) > 0 ? props.snapshot.interiorId : 0,
    });
    activeTab.value = 'rooms';
}

function moveRoomHere(room) {
    room.coords = { ...(props.snapshot?.coords || { x: 0, y: 0, z: 0 }) };
}

function applyCurrentEnvToRoom(room) {
    room.coords = { ...(props.snapshot?.coords || { x: 0, y: 0, z: 0 }) };
    room.bucket = props.snapshot?.bucket ?? 0;
    room.interiorId = (props.snapshot?.interiorId ?? 0) > 0 ? props.snapshot.interiorId : 0;
}

function removeRoom(idx) {
    draft.rooms.splice(idx, 1);
}

function moveOutdoorHere() {
    draft.outdoor.coords = { ...(props.snapshot?.coords || { x: 0, y: 0, z: 0 }) };
    draft.outdoor.bucket = props.snapshot?.bucket ?? 0;
}

function saveCurrentZone() {
    const zoneId = slugify(draft.id || draft.label);
    const payload = {
        id: zoneId,
        label: draft.label.trim() || zoneId,
        mode: draft.mode,
        jobs: parseJobs(draft.jobsText),
        target: {
            coords: { ...draft.target.coords },
            size: { ...draft.target.size },
            rotation: Number(draft.target.rotation) || 0,
            distance: Number(draft.target.distance) || 2.5,
        },
        rooms: draft.rooms.map((r, i) => ({
            id: slugify(r.id || r.label) || `room_${i + 1}`,
            label: String(r.label || `Místnost ${i + 1}`),
            coords: { ...r.coords },
            radius: Number(r.radius) || 15,
            gain: Number(r.gain) ?? 1,
            bucket: Number(r.bucket) >= 0 ? Math.floor(Number(r.bucket)) : null,
            interiorId: Number(r.interiorId) > 0 ? Math.floor(Number(r.interiorId)) : null,
        })),
        outdoor: {
            enabled: Boolean(draft.outdoor.enabled),
            label: String(draft.outdoor.label || 'Před vchodem'),
            coords: { ...draft.outdoor.coords },
            maxDistance: Number(draft.outdoor.maxDistance) || 28,
            maxGain: Number(draft.outdoor.maxGain) || 0.4,
            bucket: Number(draft.outdoor.bucket) >= 0 ? Math.floor(Number(draft.outdoor.bucket)) : null,
        },
    };
    selectedZoneId.value = zoneId;
    emit('save-zone', payload);
}

function confirmDelete() {
    if (!draft.id || draft.source === 'new') return;
    emit('delete-zone', draft.id);
    confirmDeleteOpen.value = false;
    selectedZoneId.value = '';
}
</script>

<template>
    <div class="backdrop">
        <div class="creator-shell">
            <div class="ambient-glow"></div>

            <!-- Horní lišta -->
            <header class="creator-header">
                <div class="header-left">
                    <div class="brand-logo mono">AZ</div>
                    <div>
                        <div class="title">{{ t('ui.creator.title') }}</div>
                        <div class="sub">{{ t('ui.creator.subtitle') }}</div>
                    </div>
                </div>
                <div class="header-actions">
                    <button
                        class="btn"
                        :class="debugEnabled ? 'btn-success' : 'btn-secondary'"
                        @click="emit('toggle-debug')"
                    >
                        {{ debugEnabled ? `● ${t('ui.creator.debug_on')}` : `○ ${t('ui.creator.debug_off')}` }}
                    </button>
                    <button class="btn btn-close" :title="t('common.close')" @click="emit('close')">✕</button>
                </div>
            </header>

            <div class="creator-body">
                <!-- Levý sloupec: Živý snapshot + seznam zón -->
                <aside class="sidebar">
                    <div class="snapshot-card">
                        <div class="snap-head">
                            <span>{{ t('ui.creator.env_title') }}</span>
                            <button class="btn btn-xs btn-ghost" @click="emit('refresh-snapshot')">↻ {{ t('ui.creator.refresh') }}</button>
                        </div>
                        <div class="snap-grid mono">
                            <div class="snap-item">
                                <span class="snap-lbl">{{ t('ui.creator.bucket') }}</span>
                                <span class="snap-val c-warn">{{ snapshot.bucket }}</span>
                            </div>
                            <div class="snap-item">
                                <span class="snap-lbl">{{ t('ui.creator.interior_id') }}</span>
                                <span class="snap-val c-green">{{ snapshot.interiorId || t('ui.creator.outside_tag') }}</span>
                            </div>
                            <div class="snap-item">
                                <span class="snap-lbl">{{ t('ui.creator.room_key') }}</span>
                                <span class="snap-val">{{ snapshot.roomKey }}</span>
                            </div>
                            <div class="snap-item">
                                <span class="snap-lbl">{{ t('ui.creator.heading') }}</span>
                                <span class="snap-val">{{ Number(snapshot.heading || 0).toFixed(1) }}°</span>
                            </div>
                        </div>
                        <div class="snap-coords mono">
                            X: {{ Number(snapshot.coords?.x || 0).toFixed(2) }} •
                            Y: {{ Number(snapshot.coords?.y || 0).toFixed(2) }} •
                            Z: {{ Number(snapshot.coords?.z || 0).toFixed(2) }}
                        </div>
                    </div>

                    <div class="zones-head">
                        <span>{{ t('ui.creator.zones_title') }} ({{ sortedZones.length }})</span>
                        <button class="btn btn-xs btn-success" @click="startNewZone">{{ t('ui.creator.new_zone') }}</button>
                    </div>

                    <div class="zones-list">
                        <button
                            v-for="z in sortedZones"
                            :key="z.id"
                            class="zone-row"
                            :class="{ active: selectedZoneId === z.id }"
                            @click="loadZoneIntoDraft(z)"
                        >
                            <div class="zone-row-top">
                                <span class="zone-name">{{ z.label }}</span>
                                <span class="mode-pill" :class="`mode-${z.mode}`">{{ String(z.mode).toUpperCase() }}</span>
                            </div>
                            <div class="zone-row-sub mono">
                                {{ z.id }} • {{ (z.rooms || []).length }} {{ t('ui.creator.rooms_short') }} • {{ z.outdoor?.enabled ? t('ui.creator.outdoor_on') : t('ui.creator.outdoor_off') }}
                            </div>
                        </button>
                    </div>
                </aside>

                <!-- Pravý editor -->
                <section class="editor">
                    <div class="tabs-bar">
                        <div class="tabs">
                            <button
                                class="tab-btn"
                                :class="{ active: activeTab === 'general' }"
                                @click="activeTab = 'general'"
                            >
                                {{ t('ui.creator.tab_general') }}
                            </button>
                            <button
                                class="tab-btn"
                                :class="{ active: activeTab === 'rooms' }"
                                @click="activeTab = 'rooms'"
                            >
                                {{ t('ui.creator.tab_rooms') }} ({{ draft.rooms.length }})
                            </button>
                            <button
                                class="tab-btn"
                                :class="{ active: activeTab === 'outdoor' }"
                                @click="activeTab = 'outdoor'"
                            >
                                {{ t('ui.creator.tab_outdoor') }} ({{ draft.outdoor.enabled ? t('common.on') : t('common.off') }})
                            </button>
                        </div>

                        <div class="tab-meta">
                            <span class="source-tag mono">{{ draft.source }}</span>
                            <button
                                v-if="draft.source !== 'new'"
                                class="btn btn-xs btn-ghost"
                                @click="emit('teleport-booth', draft.target.coords)"
                            >
                                {{ t('ui.creator.teleport') }}
                            </button>
                        </div>
                    </div>

                    <div class="editor-scroll">
                        <Transition name="tab-fade" mode="out-in">
                            <!-- TAB: Základní & Pult -->
                            <div v-if="activeTab === 'general'" key="general" class="form-grid">
                                <div class="card">
                                    <div class="card-title">{{ t('ui.creator.ident_title') }}</div>
                                    <div class="row-2">
                                        <div class="field">
                                            <label>{{ t('ui.creator.zone_name') }}</label>
                                            <input v-model="draft.label" type="text" :placeholder="t('ui.creator.zone_name_placeholder')" />
                                        </div>
                                        <div class="field">
                                            <label>{{ t('ui.creator.zone_id') }}</label>
                                            <input
                                                v-model="draft.id"
                                                type="text"
                                                :disabled="draft.source !== 'new'"
                                                :placeholder="t('ui.creator.zone_id_placeholder')"
                                            />
                                        </div>
                                    </div>
                                    <div class="row-2">
                                        <div class="field">
                                            <label>{{ t('ui.creator.audio_mode') }}</label>
                                            <select v-model="draft.mode">
                                                <option value="hybrid">{{ t('ui.creator.mode_hybrid') }}</option>
                                                <option value="interior">{{ t('ui.creator.mode_interior') }}</option>
                                                <option value="3d">{{ t('ui.creator.mode_3d') }}</option>
                                            </select>
                                        </div>
                                        <div class="field">
                                            <label>{{ t('ui.creator.allowed_jobs') }}</label>
                                            <input v-model="draft.jobsText" type="text" placeholder="dj:0, bahama:1" />
                                        </div>
                                    </div>
                                </div>

                                <div class="card">
                                    <div class="card-title-row">
                                        <span>{{ t('ui.creator.booth_title') }}</span>
                                        <button class="btn btn-xs btn-deck-a" @click="moveTargetHere">
                                            📍 {{ t('ui.creator.move_booth_here') }}
                                        </button>
                                    </div>
                                    <div class="row-4">
                                        <div class="field">
                                            <label>X</label>
                                            <input v-model.number="draft.target.coords.x" type="number" step="0.01" />
                                        </div>
                                        <div class="field">
                                            <label>Y</label>
                                            <input v-model.number="draft.target.coords.y" type="number" step="0.01" />
                                        </div>
                                        <div class="field">
                                            <label>Z</label>
                                            <input v-model.number="draft.target.coords.z" type="number" step="0.01" />
                                        </div>
                                        <div class="field">
                                            <label>{{ t('ui.creator.rotation') }}</label>
                                            <input v-model.number="draft.target.rotation" type="number" step="1" />
                                        </div>
                                    </div>
                                    <div class="row-4">
                                        <div class="field">
                                            <label>{{ t('ui.creator.size_x') }}</label>
                                            <input v-model.number="draft.target.size.x" type="number" step="0.1" />
                                        </div>
                                        <div class="field">
                                            <label>{{ t('ui.creator.size_y') }}</label>
                                            <input v-model.number="draft.target.size.y" type="number" step="0.1" />
                                        </div>
                                        <div class="field">
                                            <label>{{ t('ui.creator.size_z') }}</label>
                                            <input v-model.number="draft.target.size.z" type="number" step="0.1" />
                                        </div>
                                        <div class="field">
                                            <label>{{ t('ui.creator.distance') }}</label>
                                            <input v-model.number="draft.target.distance" type="number" step="0.1" />
                                        </div>
                                    </div>
                                </div>
                            </div>

                            <!-- TAB: Místnosti (Rooms) -->
                            <div v-else-if="activeTab === 'rooms'" key="rooms" class="rooms-tab">
                                <div class="rooms-toolbar">
                                    <div class="hint">{{ t('ui.creator.rooms_hint') }}</div>
                                    <button class="btn btn-success" @click="addRoomHere">
                                        {{ t('ui.creator.add_room_here') }}
                                    </button>
                                </div>

                                <div v-if="draft.rooms.length === 0" class="empty-box">
                                    {{ t('ui.creator.rooms_empty') }}
                                </div>

                                <TransitionGroup v-else name="room-list" tag="div" class="rooms-stack">
                                    <div v-for="(room, idx) in draft.rooms" :key="room._uid || idx" class="card room-card">
                                        <div class="card-title-row">
                                            <span class="room-heading">#{{ idx + 1 }} — {{ room.label }}</span>
                                            <div class="room-actions">
                                                <button
                                                    class="btn btn-xs btn-deck-a"
                                                    @click="applyCurrentEnvToRoom(room)"
                                                >
                                                    {{ t('ui.creator.apply_current_env', { bucket: snapshot.bucket, interiorId: snapshot.interiorId }) }}
                                                </button>
                                                <button class="btn btn-xs btn-secondary" @click="moveRoomHere(room)">
                                                    {{ t('ui.creator.only_coords') }}
                                                </button>
                                                <button class="btn btn-xs btn-danger" @click="removeRoom(idx)">
                                                    {{ t('common.delete') }}
                                                </button>
                                            </div>
                                        </div>

                                        <div class="row-3">
                                            <div class="field">
                                                <label>{{ t('ui.creator.room_name') }}</label>
                                                <input v-model="room.label" type="text" />
                                            </div>
                                            <div class="field">
                                                <label>{{ t('ui.creator.radius') }}: {{ Number(room.radius).toFixed(1) }} m</label>
                                                <input v-model.number="room.radius" type="range" min="1.5" max="150" step="0.5" />
                                            </div>
                                            <div class="field">
                                                <label>{{ t('ui.creator.gain') }}: {{ Math.round(Number(room.gain) * 100) }}%</label>
                                                <input v-model.number="room.gain" type="range" min="0" max="1" step="0.05" />
                                            </div>
                                        </div>

                                        <div class="row-5">
                                            <div class="field">
                                                <label>{{ t('ui.creator.bucket_any') }}</label>
                                                <input v-model.number="room.bucket" type="number" min="-1" />
                                            </div>
                                            <div class="field">
                                                <label>{{ t('ui.creator.interior_off') }}</label>
                                                <input v-model.number="room.interiorId" type="number" min="0" />
                                            </div>
                                            <div class="field">
                                                <label>X</label>
                                                <input v-model.number="room.coords.x" type="number" step="0.01" />
                                            </div>
                                            <div class="field">
                                                <label>Y</label>
                                                <input v-model.number="room.coords.y" type="number" step="0.01" />
                                            </div>
                                            <div class="field">
                                                <label>Z</label>
                                                <input v-model.number="room.coords.z" type="number" step="0.01" />
                                            </div>
                                        </div>
                                    </div>
                                </TransitionGroup>
                            </div>

                            <!-- TAB: Outdoor 3D -->
                            <div v-else key="outdoor" class="form-grid">
                                <div class="card">
                                    <div class="card-title-row">
                                        <span>{{ t('ui.creator.outdoor_title') }}</span>
                                        <button class="btn btn-xs btn-deck-a" @click="moveOutdoorHere">
                                            📍 {{ t('ui.creator.move_outdoor_here', { bucket: snapshot.bucket }) }}
                                        </button>
                                    </div>

                                    <label class="toggle-box">
                                        <input v-model="draft.outdoor.enabled" type="checkbox" />
                                        <span>{{ t('ui.creator.outdoor_enabled') }}</span>
                                    </label>

                                    <div class="row-3">
                                        <div class="field">
                                            <label>{{ t('ui.creator.outdoor_label') }}</label>
                                            <input v-model="draft.outdoor.label" type="text" :placeholder="t('common.outdoor_default')" />
                                        </div>
                                        <div class="field">
                                            <label>{{ t('ui.creator.outdoor_max_dist') }}: {{ Number(draft.outdoor.maxDistance).toFixed(1) }} m</label>
                                            <input v-model.number="draft.outdoor.maxDistance" type="range" min="2" max="120" step="1" />
                                        </div>
                                        <div class="field">
                                            <label>{{ t('ui.creator.outdoor_max_gain') }}: {{ Math.round(Number(draft.outdoor.maxGain) * 100) }}%</label>
                                            <input v-model.number="draft.outdoor.maxGain" type="range" min="0" max="1" step="0.02" />
                                        </div>
                                    </div>

                                    <div class="row-4">
                                        <div class="field">
                                            <label>{{ t('ui.creator.bucket_any_long') }}</label>
                                            <input v-model.number="draft.outdoor.bucket" type="number" min="-1" />
                                        </div>
                                        <div class="field">
                                            <label>X</label>
                                            <input v-model.number="draft.outdoor.coords.x" type="number" step="0.01" />
                                        </div>
                                        <div class="field">
                                            <label>Y</label>
                                            <input v-model.number="draft.outdoor.coords.y" type="number" step="0.01" />
                                        </div>
                                        <div class="field">
                                            <label>Z</label>
                                            <input v-model.number="draft.outdoor.coords.z" type="number" step="0.01" />
                                        </div>
                                    </div>
                                </div>
                            </div>
                        </Transition>
                    </div>

                    <!-- Spodní akční lišta -->
                    <footer class="editor-footer">
                        <div class="footer-left">
                            <button
                                v-if="draft.source === 'override'"
                                class="btn btn-warning"
                                @click="emit('reset-zone', draft.id)"
                            >
                                ↺ {{ t('ui.creator.reset_config') }}
                            </button>
                            <template v-if="draft.source !== 'new' && draft.id">
                                <Transition name="tab-fade" mode="out-in">
                                    <button
                                        v-if="!confirmDeleteOpen"
                                        key="del-btn"
                                        class="btn btn-danger"
                                        @click="confirmDeleteOpen = true"
                                    >
                                        {{ t('ui.creator.delete_zone') }}
                                    </button>
                                    <div v-else key="del-confirm" class="confirm-inline">
                                        <span>{{ t('ui.creator.delete_confirm') }} <strong>{{ draft.label }}</strong>?</span>
                                        <button class="btn btn-xs btn-danger" @click="confirmDelete">{{ t('ui.creator.delete_yes') }}</button>
                                        <button class="btn btn-xs btn-ghost" @click="confirmDeleteOpen = false">{{ t('common.cancel') }}</button>
                                    </div>
                                </Transition>
                            </template>
                        </div>

                        <div class="footer-right">
                            <Transition name="tab-fade">
                                <span v-if="feedback?.text" class="feedback" :class="feedback.kind">
                                    {{ feedback.text }}
                                </span>
                            </Transition>
                            <button class="btn btn-primary" :disabled="saving" @click="saveCurrentZone">
                                {{ saving ? t('ui.creator.saving') : `💾 ${t('ui.creator.save_sync')}` }}
                            </button>
                        </div>
                    </footer>
                </section>
            </div>
        </div>
    </div>
</template>

<style scoped>
.creator-shell {
    position: relative;
    width: min(1240px, 96vw);
    height: min(820px, 92vh);
    display: flex;
    flex-direction: column;
    background: var(--bg-console);
    backdrop-filter: blur(18px);
    border: 1px solid rgba(148, 163, 184, 0.22);
    border-radius: 16px;
    box-shadow: 0 28px 70px rgba(0, 0, 0, 0.78), inset 0 1px 0 rgba(255, 255, 255, 0.08);
    overflow: hidden;
}
.ambient-glow {
    position: absolute;
    top: -140px;
    left: 25%;
    width: 480px;
    height: 280px;
    background: radial-gradient(circle, rgba(56, 189, 248, 0.18), transparent 70%);
    filter: blur(60px);
    pointer-events: none;
}
.creator-header {
    position: relative;
    z-index: 2;
    display: flex;
    align-items: center;
    justify-content: space-between;
    padding: 14px 16px;
    border-bottom: 1px solid var(--border);
    background: rgba(16, 21, 35, 0.85);
}
.header-left {
    display: flex;
    align-items: center;
    gap: 12px;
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
    color: #fff;
    background: linear-gradient(135deg, var(--accent-a), #6366f1 55%, var(--accent-b));
    box-shadow: 0 0 16px rgba(56, 189, 248, 0.35);
}
.title {
    font-size: 15px;
    font-weight: 700;
}
.sub {
    font-size: 11px;
    color: var(--text-muted);
}
.header-actions {
    display: flex;
    align-items: center;
    gap: 8px;
}
.creator-body {
    position: relative;
    z-index: 2;
    flex: 1;
    display: grid;
    grid-template-columns: 310px 1fr;
    min-height: 0;
}
.sidebar {
    border-right: 1px solid var(--border);
    padding: 14px;
    display: flex;
    flex-direction: column;
    gap: 12px;
    background: rgba(13, 18, 30, 0.72);
    min-height: 0;
}
.snapshot-card {
    background: var(--bg-panel);
    border: 1px solid var(--border-strong);
    border-radius: 11px;
    padding: 10px;
    display: flex;
    flex-direction: column;
    gap: 8px;
}
.snap-head {
    display: flex;
    justify-content: space-between;
    align-items: center;
    font-size: 10px;
    font-weight: 800;
    letter-spacing: 0.8px;
    color: var(--accent-a);
}
.snap-grid {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: 6px;
}
.snap-item {
    background: var(--bg-input);
    border: 1px solid var(--border);
    border-radius: 7px;
    padding: 6px 8px;
    display: flex;
    flex-direction: column;
    gap: 2px;
}
.snap-lbl {
    font-size: 9px;
    color: var(--text-muted);
}
.snap-val {
    font-size: 12px;
    font-weight: 700;
}
.c-warn { color: var(--accent-warn); }
.c-green { color: var(--accent-green); }
.snap-coords {
    font-size: 10.5px;
    color: var(--text-muted);
    text-align: center;
    padding-top: 2px;
}
.zones-head {
    display: flex;
    justify-content: space-between;
    align-items: center;
    font-size: 11px;
    font-weight: 800;
    color: var(--text-muted);
    letter-spacing: 0.8px;
}
.zones-list {
    flex: 1;
    overflow-y: auto;
    display: flex;
    flex-direction: column;
    gap: 7px;
    padding-right: 2px;
}
.zone-row {
    width: 100%;
    text-align: left;
    background: var(--bg-panel);
    border: 1px solid var(--border);
    border-radius: 9px;
    padding: 9px 10px;
    color: var(--text-main);
    cursor: pointer;
    display: flex;
    flex-direction: column;
    gap: 4px;
    transition: border-color 0.2s ease, background 0.2s ease, transform 0.2s var(--ease-spring), box-shadow 0.2s ease;
}
.zone-row:hover {
    background: var(--bg-panel-2);
    transform: translateX(3px);
}
.zone-row.active {
    border-color: var(--accent-a);
    background: rgba(56, 189, 248, 0.13);
    box-shadow: 0 0 18px rgba(56, 189, 248, 0.14);
}
.zone-row-top {
    display: flex;
    justify-content: space-between;
    align-items: center;
    gap: 8px;
}
.zone-name {
    font-size: 13px;
    font-weight: 700;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
}
.mode-pill {
    font-size: 9.5px;
    font-weight: 800;
    padding: 2px 6px;
    border-radius: 999px;
}
.mode-hybrid { background: rgba(56, 189, 248, 0.2); color: #7dd3fc; }
.mode-interior { background: rgba(34, 197, 94, 0.2); color: #86efac; }
.mode-3d { background: rgba(249, 115, 22, 0.2); color: #fdba74; }

.zone-row-sub {
    font-size: 10px;
    color: var(--text-muted);
}

.editor {
    display: flex;
    flex-direction: column;
    min-height: 0;
    min-width: 0;
    overflow: hidden;
}
.tabs-bar {
    display: flex;
    justify-content: space-between;
    align-items: center;
    padding: 10px 16px;
    border-bottom: 1px solid var(--border);
    background: rgba(19, 24, 38, 0.52);
}
.tabs {
    display: flex;
    gap: 6px;
}
.tab-btn {
    background: transparent;
    border: 1px solid var(--border);
    border-radius: 8px;
    padding: 6px 13px;
    color: var(--text-muted);
    font-size: 12px;
    font-weight: 600;
    cursor: pointer;
    transition: all 0.2s var(--ease-smooth);
}
.tab-btn:hover {
    color: var(--text-main);
    border-color: var(--border-strong);
}
.tab-btn.active {
    background: rgba(56, 189, 248, 0.16);
    border-color: rgba(56, 189, 248, 0.52);
    color: var(--text-main);
    box-shadow: 0 0 14px rgba(56, 189, 248, 0.15);
}
.tab-meta {
    display: flex;
    align-items: center;
    gap: 8px;
}
.source-tag {
    font-size: 10px;
    padding: 3px 8px;
    border-radius: 6px;
    background: var(--bg-panel-2);
    color: var(--text-muted);
    border: 1px solid var(--border);
}
.editor-scroll {
    flex: 1;
    overflow-y: auto;
    padding: 16px;
    display: flex;
    flex-direction: column;
    gap: 12px;
}
.form-grid, .rooms-tab, .rooms-stack {
    display: flex;
    flex-direction: column;
    gap: 12px;
}
.card {
    background: var(--bg-panel);
    border: 1px solid var(--border);
    border-radius: 11px;
    padding: 14px;
    display: flex;
    flex-direction: column;
    gap: 12px;
    transition: border-color 0.2s ease, box-shadow 0.2s ease;
}
.card:hover {
    border-color: var(--border-strong);
}
.card-title {
    font-size: 11.5px;
    font-weight: 800;
    color: var(--accent-a);
    letter-spacing: 0.6px;
    text-transform: uppercase;
}
.card-title-row {
    display: flex;
    justify-content: space-between;
    align-items: center;
    gap: 8px;
    font-size: 12px;
    font-weight: 700;
    color: var(--text-main);
    flex-wrap: wrap;
}
.room-heading {
    color: var(--accent-green);
}
.room-actions {
    display: flex;
    gap: 6px;
    flex-wrap: wrap;
}
.rooms-toolbar {
    display: flex;
    justify-content: space-between;
    align-items: center;
    gap: 12px;
}
.hint {
    font-size: 11px;
    color: var(--text-muted);
}
.hint code {
    color: var(--accent-a);
    font-family: Consolas, monospace;
}
.empty-box {
    text-align: center;
    padding: 28px;
    border: 1px dashed var(--border-strong);
    border-radius: 10px;
    color: var(--text-muted);
    font-size: 12px;
}
.row-2 { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 10px; }
.row-3 { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 10px; }
.row-4 { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 10px; }
.row-5 { display: grid; grid-template-columns: repeat(5, minmax(0, 1fr)); gap: 10px; }

.field {
    display: flex;
    flex-direction: column;
    gap: 5px;
    min-width: 0;
}
.field input,
.field select {
    width: 100%;
    min-width: 0;
}
.field label {
    font-size: 10.5px;
    font-weight: 600;
    color: var(--text-muted);
}
.toggle-box {
    display: flex;
    align-items: center;
    gap: 8px;
    padding: 9px 12px;
    background: var(--bg-panel-2);
    border: 1px solid var(--border);
    border-radius: 9px;
    font-size: 12px;
    font-weight: 600;
    cursor: pointer;
}
.editor-footer {
    display: flex;
    justify-content: space-between;
    align-items: center;
    gap: 12px;
    padding: 12px 16px;
    border-top: 1px solid var(--border);
    background: rgba(16, 21, 35, 0.85);
}
.footer-left, .footer-right {
    display: flex;
    align-items: center;
    gap: 8px;
}
.confirm-inline {
    display: flex;
    align-items: center;
    gap: 8px;
    padding: 5px 10px;
    background: rgba(239, 68, 68, 0.14);
    border: 1px solid rgba(239, 68, 68, 0.45);
    border-radius: 8px;
    font-size: 12px;
}
.feedback {
    font-size: 12px;
    font-weight: 600;
}
.feedback.ok { color: var(--accent-green); }
.feedback.err { color: var(--accent-danger); }

/* Room cards TransitionGroup */
.room-list-enter-active,
.room-list-leave-active,
.room-list-move {
    transition: all 0.28s var(--ease-spring);
}
.room-list-enter-from,
.room-list-leave-to {
    opacity: 0;
    transform: translateY(-10px) scale(0.98);
}
</style>
