import { reactive, ref } from 'vue';
import csLocale from '../../../locales/cs.json';
import enLocale from '../../../locales/en.json';

const BUILTIN_LOCALES = {
    cs: csLocale,
    en: enLocale,
};

const localeCode = ref('cs');
const strings = reactive(deepMerge(enLocale, csLocale));

function deepMerge(base, override) {
    const out = {};
    if (base && typeof base === 'object') {
        for (const [k, v] of Object.entries(base)) {
            out[k] = v && typeof v === 'object' && !Array.isArray(v) ? deepMerge(v, null) : v;
        }
    }
    if (override && typeof override === 'object') {
        for (const [k, v] of Object.entries(override)) {
            if (v && typeof v === 'object' && !Array.isArray(v) && out[k] && typeof out[k] === 'object') {
                out[k] = deepMerge(out[k], v);
            } else if (v && typeof v === 'object' && !Array.isArray(v)) {
                out[k] = deepMerge(v, null);
            } else {
                out[k] = v;
            }
        }
    }
    return out;
}

function lookup(obj, path) {
    const parts = String(path || '').split('.');
    let cur = obj;
    for (const part of parts) {
        if (!cur || typeof cur !== 'object') return undefined;
        cur = cur[part];
    }
    return typeof cur === 'string' ? cur : undefined;
}

export function setLocale(code, externalStrings = null) {
    const norm = String(code || 'cs').toLowerCase();
    localeCode.value = norm;
    const builtin = BUILTIN_LOCALES[norm] || enLocale;
    const merged = deepMerge(deepMerge(enLocale, builtin), externalStrings || null);

    for (const k of Object.keys(strings)) {
        delete strings[k];
    }
    Object.assign(strings, merged);
}

export function t(path, vars = null) {
    let text = lookup(strings, path) ?? lookup(enLocale, path) ?? path;
    if (vars && typeof vars === 'object') {
        for (const [k, v] of Object.entries(vars)) {
            text = text.replace(new RegExp(`\\{${k}\\}`, 'g'), String(v ?? ''));
        }
    }
    return text;
}

export function useI18n() {
    return {
        localeCode,
        setLocale,
        t,
    };
}
