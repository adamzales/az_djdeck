export const IS_FIVEM = typeof window.GetParentResourceName === 'function';

export const RESOURCE_NAME = IS_FIVEM
    ? window.GetParentResourceName()
    : 'az_djdeck';

export function postNui(endpoint, payload = {}) {
    if (!IS_FIVEM) {
        return Promise.resolve({ ok: true, demo: true });
    }
    return fetch(`https://${RESOURCE_NAME}/${endpoint}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json; charset=UTF-8' },
        body: JSON.stringify(payload),
    })
        .then((r) => r.json())
        .catch(() => null);
}

export function clamp(val, min, max) {
    return Math.min(max, Math.max(min, val));
}

export function formatTime(seconds) {
    const s = Math.max(0, Math.floor(Number(seconds) || 0));
    const hrs = Math.floor(s / 3600);
    const mins = Math.floor((s % 3600) / 60);
    const secs = s % 60;
    const pad = (n) => String(n).padStart(2, '0');
    return hrs > 0 ? `${hrs}:${pad(mins)}:${pad(secs)}` : `${mins}:${pad(secs)}`;
}

export function getPreviewMode() {
    try {
        const params = new URLSearchParams(window.location.search);
        return params.get('preview');
    } catch (_e) {
        return null;
    }
}

export function createMockData() {
    const zones = {
        bahama_mamas: {
            id: 'bahama_mamas',
            label: 'Bahama Mamas',
            mode: 'hybrid',
            source: 'config',
            target: {
                coords: { x: -1381.95, y: -616.23, z: 31.5 },
                size: { x: 1.8, y: 1.0, z: 1.4 },
                rotation: 303.0,
                distance: 2.5,
            },
            jobs: { dj: 0, bahama: 1 },
            rooms: [
                {
                    id: 'main_floor',
                    label: 'Hlavní parket',
                    coords: { x: -1387.8, y: -618.4, z: 30.82 },
                    radius: 24.0,
                    gain: 1.0,
                    bucket: 0,
                    interiorId: 247809,
                },
                {
                    id: 'vip_lounge',
                    label: 'VIP Lounge',
                    coords: { x: -1395.4, y: -605.1, z: 30.32 },
                    radius: 12.0,
                    gain: 0.7,
                    bucket: 0,
                    interiorId: 247809,
                },
            ],
            outdoor: {
                enabled: true,
                label: 'Před vchodem',
                coords: { x: -1388.76, y: -586.62, z: 30.22 },
                maxDistance: 32.0,
                maxGain: 0.42,
                bucket: 0,
            },
        },
        vanilla_unicorn: {
            id: 'vanilla_unicorn',
            label: 'Vanilla Unicorn',
            mode: 'interior',
            source: 'override',
            target: {
                coords: { x: 120.52, y: -1281.46, z: 29.48 },
                size: { x: 1.6, y: 1.0, z: 1.3 },
                rotation: 30.0,
                distance: 2.5,
            },
            jobs: { dj: 0, unicorn: 0 },
            rooms: [
                {
                    id: 'main_stage',
                    label: 'Hlavní sál',
                    coords: { x: 114.2, y: -1288.6, z: 28.26 },
                    radius: 20.0,
                    gain: 1.0,
                    bucket: 0,
                    interiorId: 197121,
                },
            ],
            outdoor: {
                enabled: false,
                label: 'Vchod',
                coords: { x: 128.4, y: -1298.8, z: 29.23 },
                maxDistance: 18.0,
                maxGain: 0.3,
                bucket: 0,
            },
        },
        del_perro_stage: {
            id: 'del_perro_stage',
            label: 'Del Perro Beach Stage',
            mode: '3d',
            source: 'saved',
            target: {
                coords: { x: -1626.8, y: -1055.2, z: 13.02 },
                size: { x: 2.0, y: 1.2, z: 1.4 },
                rotation: 230.0,
                distance: 2.5,
            },
            jobs: null,
            rooms: [
                {
                    id: 'beach_stage',
                    label: 'Plážová stage',
                    coords: { x: -1626.8, y: -1055.2, z: 13.02 },
                    radius: 45.0,
                    gain: 1.0,
                    bucket: 0,
                    interiorId: null,
                },
            ],
            outdoor: {
                enabled: false,
                label: 'Okolí stage',
                coords: { x: -1626.8, y: -1055.2, z: 13.02 },
                maxDistance: 55.0,
                maxGain: 0.5,
                bucket: 0,
            },
        },
    };

    const telemetry = {
        zoneId: 'bahama_mamas',
        zoneLabel: 'Bahama Mamas',
        mode: 'hybrid',
        roomLabel: 'Hlavní parket',
        sourceType: 'room',
        distance: 4.2,
        gain: 1.0,
        pan: -0.12,
        bucket: 0,
        interiorId: 247809,
    };

    const state = {
        zoneId: 'bahama_mamas',
        activeDeck: 'A',
        crossfader: 0.15,
        autoCrossfadeSec: 8,
        masterVolume: 0.85,
        decks: {
            A: {
                track: {
                    id: 'trk_1',
                    title: 'Eric Prydz - Opus (Original Mix)',
                    author: 'Eric Prydz',
                    url: 'https://www.youtube.com/watch?v=iRA82xLsb_w',
                    streamUrl: '',
                    duration: 543,
                    thumbnail: null,
                    requestedBy: 'Adam Novák',
                },
                playing: true,
                position: 214,
                volume: 0.95,
                eq: { low: 3.0, mid: 0.5, high: 2.0 },
            },
            B: {
                track: {
                    id: 'trk_2',
                    title: 'Anyma & Chris Avantgarde - Consciousness',
                    author: 'Afterlife',
                    url: 'https://www.youtube.com/watch?v=example2',
                    streamUrl: '',
                    duration: 248,
                    thumbnail: null,
                    requestedBy: 'DJ Marek',
                },
                playing: false,
                position: 0,
                volume: 0.85,
                eq: { low: -4.0, mid: 0.0, high: 1.5 },
            },
        },
        queue: [
            { id: 'trk_3', title: 'ARTBAT - Horizon (Club Edit)', author: 'Upperground', duration: 312, requestedBy: 'Adam Novák' },
            { id: 'trk_4', title: 'Fisher - Losing It (Extended)', author: 'Catch & Release', duration: 248, requestedBy: 'DJ Marek' },
            { id: 'trk_5', title: 'Peggy Gou - (It Goes Like) Nanana', author: 'XL Recordings', duration: 231, requestedBy: 'Klub VIP' },
        ],
    };

    const snapshot = {
        coords: { x: -1387.8, y: -618.4, z: 30.82 },
        heading: 303.0,
        bucket: 0,
        interiorId: 247809,
        roomKey: -183294,
    };

    return { zones, telemetry, state, snapshot };
}
