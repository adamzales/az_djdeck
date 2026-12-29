/**
 * az_djdeck Audio Resolver & CORS Stream Proxy
 * ============================================================================
 * UPOZORNĚNÍ (YouTube ToS & technická omezení):
 *  - Přímé vytěžování / proxování YouTube audio streamů může být v rozporu s
 *    YouTube Terms of Service a autorskými právy. Provozovatel serveru nese
 *    plnou odpovědnost za legálnost přehrávaného obsahu.
 *  - YouTube stream URL mají omezenou platnost (typicky několik hodin), bývají
 *    vázané na IP adresu resolveru a YouTube může vyžadovat anti-bot ověření
 *    nebo nasadit rate-limit (HTTP 429).
 *  - Pro produkční FiveM server doporučujeme vlastní legální audio streamy
 *    (Icecast/Shoutcast, vlastní MP3/OGG CDN s CORS) nebo pravidelně
 *    aktualizovaný `yt-dlp`.
 * ============================================================================
 */

'use strict';

const http = require('node:http');
const https = require('node:https');
const crypto = require('node:crypto');
const { execFile } = require('node:child_process');

const PORT = parseInt(process.env.PORT || '3010', 10);
const HOST = process.env.HOST || '0.0.0.0';
const PUBLIC_BASE_URL = (process.env.PUBLIC_BASE_URL || '').replace(/\/+$/, '');
const YTDLP_BIN = process.env.YTDLP_BIN || 'yt-dlp';
const CACHE_TTL_MS = parseInt(process.env.CACHE_TTL_MS || String(24 * 60 * 60 * 1000), 10);
const MAX_REDIRECTS = 5;

let ytdlpAvailable = false;

// Cache: normalizedUrl -> { expiresAt, meta, token }
const ResolveCache = new Map();
// Stream proxy store: token -> { expiresAt, upstreamUrl, headers, mimeType }
const StreamStore = new Map();

function checkYtDlp() {
    execFile(YTDLP_BIN, ['--version'], { timeout: 5000 }, (err, stdout) => {
        if (!err && stdout) {
            ytdlpAvailable = true;
            console.log(`[resolver] yt-dlp detekován: ${stdout.trim()}`);
        } else {
            ytdlpAvailable = false;
            console.warn(`[resolver] VAROVÁNÍ: "${YTDLP_BIN}" nebyl nalezen v PATH. YouTube URL nepůjdou přeložit (přímé audio URL budou fungovat).`);
        }
    });
}

function setCorsHeaders(res) {
    res.setHeader('Access-Control-Allow-Origin', '*');
    res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
    res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Range');
    res.setHeader('Access-Control-Expose-Headers', 'Content-Length, Content-Range, Content-Type, Accept-Ranges');
}

function sendJson(res, statusCode, data) {
    setCorsHeaders(res);
    const body = JSON.stringify(data);
    res.writeHead(statusCode, {
        'Content-Type': 'application/json; charset=utf-8',
        'Content-Length': Buffer.byteLength(body),
    });
    res.end(body);
}

function isYouTubeUrl(urlObj) {
    const host = urlObj.hostname.toLowerCase();
    return (
        host === 'youtube.com' ||
        host === 'www.youtube.com' ||
        host === 'm.youtube.com' ||
        host === 'music.youtube.com' ||
        host === 'youtu.be'
    );
}

function guessMimeType(ext, fallback = 'audio/mpeg') {
    const map = {
        m4a: 'audio/mp4',
        mp4: 'audio/mp4',
        webm: 'audio/webm',
        opus: 'audio/ogg',
        ogg: 'audio/ogg',
        mp3: 'audio/mpeg',
        wav: 'audio/wav',
        aac: 'audio/aac',
        flac: 'audio/flac',
    };
    return map[String(ext || '').toLowerCase()] || fallback;
}

function buildPublicBase(req) {
    if (PUBLIC_BASE_URL) return PUBLIC_BASE_URL;
    const hostHeader = req.headers.host || `127.0.0.1:${PORT}`;
    return `http://${hostHeader}`;
}

function cleanupExpiredEntries() {
    const now = Date.now();
    for (const [key, entry] of ResolveCache.entries()) {
        if (entry.expiresAt <= now) ResolveCache.delete(key);
    }
    for (const [token, entry] of StreamStore.entries()) {
        if (entry.expiresAt <= now) StreamStore.delete(token);
    }
}
setInterval(cleanupExpiredEntries, 60 * 1000).unref();

function readJsonBody(req) {
    return new Promise((resolve, reject) => {
        const chunks = [];
        let total = 0;
        req.on('data', (chunk) => {
            total += chunk.length;
            if (total > 32 * 1024) {
                reject(new Error('Tělo požadavku je příliš velké.'));
                req.destroy();
                return;
            }
            chunks.push(chunk);
        });
        req.on('end', () => {
            const raw = Buffer.concat(chunks).toString('utf8').trim();
            if (!raw) return resolve({});
            try {
                resolve(JSON.parse(raw));
            } catch (_e) {
                reject(new Error('Neplatný JSON v těle požadavku.'));
            }
        });
        req.on('error', reject);
    });
}

function resolveWithYtDlp(targetUrl) {
    return new Promise((resolve, reject) => {
        const args = [
            '--no-playlist',
            '--no-warnings',
            '--dump-single-json',
            '-f', 'bestaudio[ext=m4a]/bestaudio[ext=webm]/bestaudio',
            targetUrl,
        ];

        execFile(YTDLP_BIN, args, { timeout: 14000, maxBuffer: 10 * 1024 * 1024 }, (err, stdout, stderr) => {
            if (err) {
                const detail = (stderr || err.message || '').split('\n')[0];
                return reject(new Error(`yt-dlp selhal: ${detail}`));
            }
            try {
                const info = JSON.parse(stdout);
                const upstreamUrl = info.url;
                if (!upstreamUrl) {
                    return reject(new Error('yt-dlp nevrátil přímou URL audio streamu.'));
                }
                resolve({
                    title: info.title || 'YouTube skladba',
                    author: info.uploader || info.channel || info.artist || 'YouTube',
                    duration: Number(info.duration) || 0,
                    thumbnail: info.thumbnail || null,
                    upstreamUrl,
                    headers: info.http_headers || {},
                    mimeType: guessMimeType(info.ext, 'audio/mp4'),
                });
            } catch (parseErr) {
                reject(new Error(`Chyba při parsování výstupu yt-dlp: ${parseErr.message}`));
            }
        });
    });
}

function proxyStream(upstreamUrl, headers, clientReq, clientRes, mimeType, redirectCount = 0) {
    if (redirectCount > MAX_REDIRECTS) {
        sendJson(clientRes, 502, { error: 'Příliš mnoho přesměrování upstream streamu.' });
        return;
    }

    let parsed;
    try {
        parsed = new URL(upstreamUrl);
    } catch (_e) {
        sendJson(clientRes, 502, { error: 'Neplatná upstream URL.' });
        return;
    }

    const transport = parsed.protocol === 'https:' ? https : http;
    const reqHeaders = {
        'User-Agent': (headers && headers['User-Agent']) || 'Mozilla/5.0',
        Accept: '*/*',
    };

    if (clientReq.headers.range) {
        reqHeaders.Range = clientReq.headers.range;
    }

    const upstreamReq = transport.request(parsed, { method: 'GET', headers: reqHeaders }, (upstreamRes) => {
        const status = upstreamRes.statusCode || 502;

        if ([301, 302, 303, 307, 308].includes(status) && upstreamRes.headers.location) {
            upstreamRes.resume();
            const nextUrl = new URL(upstreamRes.headers.location, parsed).toString();
            proxyStream(nextUrl, headers, clientReq, clientRes, mimeType, redirectCount + 1);
            return;
        }

        setCorsHeaders(clientRes);
        const outHeaders = {
            'Content-Type': upstreamRes.headers['content-type'] || mimeType || 'audio/mpeg',
            'Accept-Ranges': upstreamRes.headers['accept-ranges'] || 'bytes',
            'Cache-Control': 'no-store',
        };
        if (upstreamRes.headers['content-length']) {
            outHeaders['Content-Length'] = upstreamRes.headers['content-length'];
        }
        if (upstreamRes.headers['content-range']) {
            outHeaders['Content-Range'] = upstreamRes.headers['content-range'];
        }

        clientRes.writeHead(status, outHeaders);
        upstreamRes.pipe(clientRes);
    });

    upstreamReq.on('error', () => {
        if (!clientRes.headersSent) {
            sendJson(clientRes, 502, { error: 'Chyba při čtení upstream audio streamu.' });
        } else {
            clientRes.end();
        }
    });

    clientReq.on('close', () => {
        upstreamReq.destroy();
    });

    upstreamReq.end();
}

async function handleResolve(req, res, parsedUrl) {
    let rawUrl = parsedUrl.searchParams.get('url');
    if (!rawUrl && req.method === 'POST') {
        try {
            const body = await readJsonBody(req);
            rawUrl = body.url;
        } catch (err) {
            sendJson(res, 400, { error: err.message });
            return;
        }
    }

    if (typeof rawUrl !== 'string' || !rawUrl.trim()) {
        sendJson(res, 400, { error: 'Chybí parametr "url".' });
        return;
    }

    let urlObj;
    try {
        urlObj = new URL(rawUrl.trim());
    } catch (_e) {
        sendJson(res, 400, { error: 'Neplatný formát URL.' });
        return;
    }

    if (urlObj.protocol !== 'http:' && urlObj.protocol !== 'https:') {
        sendJson(res, 400, { error: 'Povoleny jsou pouze protokoly http:// a https://.' });
        return;
    }

    const normalizedUrl = urlObj.toString();
    const baseUrl = buildPublicBase(req);

    // Přímý audio stream (ne-YouTube) -> lze volitelně proxovat pro CORS
    if (!isYouTubeUrl(urlObj)) {
        const token = crypto.randomBytes(12).toString('hex');
        const ext = (urlObj.pathname.split('.').pop() || '').toLowerCase();
        const fileName = decodeURIComponent(urlObj.pathname.split('/').pop() || urlObj.hostname);

        StreamStore.set(token, {
            expiresAt: Date.now() + CACHE_TTL_MS,
            upstreamUrl: normalizedUrl,
            headers: {},
            mimeType: guessMimeType(ext, 'audio/mpeg'),
        });

        sendJson(res, 200, {
            title: fileName || 'Audio Stream',
            author: urlObj.hostname,
            duration: 0,
            thumbnail: null,
            streamUrl: `${baseUrl}/stream/${token}`,
            source: 'direct-proxy',
        });
        return;
    }

    if (!ytdlpAvailable) {
        sendJson(res, 503, {
            error: `YouTube resolver vyžaduje nainstalovaný "${YTDLP_BIN}" na serveru. Viz README.md.`,
        });
        return;
    }

    const cached = ResolveCache.get(normalizedUrl);
    if (cached && cached.expiresAt > Date.now() && StreamStore.has(cached.token)) {
        sendJson(res, 200, Object.assign({}, cached.meta, {
            streamUrl: `${baseUrl}/stream/${cached.token}`,
            cached: true,
        }));
        return;
    }

    try {
        const info = await resolveWithYtDlp(normalizedUrl);
        const token = crypto.randomBytes(12).toString('hex');
        const expiresAt = Date.now() + CACHE_TTL_MS;

        StreamStore.set(token, {
            expiresAt,
            upstreamUrl: info.upstreamUrl,
            headers: info.headers,
            mimeType: info.mimeType,
        });

        const meta = {
            title: info.title,
            author: info.author,
            duration: info.duration,
            thumbnail: info.thumbnail,
            source: 'youtube',
        };

        ResolveCache.set(normalizedUrl, { expiresAt, meta, token });

        sendJson(res, 200, Object.assign({}, meta, {
            streamUrl: `${baseUrl}/stream/${token}`,
            cached: false,
        }));
    } catch (err) {
        sendJson(res, 502, { error: err.message });
    }
}

const server = http.createServer((req, res) => {
    setCorsHeaders(res);

    if (req.method === 'OPTIONS') {
        res.writeHead(204);
        res.end();
        return;
    }

    const parsedUrl = new URL(req.url || '/', `http://${req.headers.host || '127.0.0.1'}`);

    if (parsedUrl.pathname === '/health' && req.method === 'GET') {
        sendJson(res, 200, {
            ok: true,
            ytdlpAvailable,
            cachedTracks: ResolveCache.size,
            activeStreams: StreamStore.size,
        });
        return;
    }

    if (parsedUrl.pathname === '/resolve' && (req.method === 'POST' || req.method === 'GET')) {
        handleResolve(req, res, parsedUrl);
        return;
    }

    if (parsedUrl.pathname.startsWith('/stream/') && req.method === 'GET') {
        const token = parsedUrl.pathname.slice('/stream/'.length);
        const entry = StreamStore.get(token);
        if (!entry || entry.expiresAt <= Date.now()) {
            sendJson(res, 404, { error: 'Stream token neexistuje nebo vypršel.' });
            return;
        }
        proxyStream(entry.upstreamUrl, entry.headers, req, res, entry.mimeType);
        return;
    }

    sendJson(res, 404, { error: 'Endpoint nenalezen. Použij /resolve, /stream/:token nebo /health.' });
});

checkYtDlp();

server.listen(PORT, HOST, () => {
    console.log('========================================================================');
    console.log(`[az_djdeck resolver] Běží na http://${HOST}:${PORT}`);
    console.log(`[az_djdeck resolver] Endpoint: POST http://127.0.0.1:${PORT}/resolve`);
    console.log('[az_djdeck resolver] UPOZORNĚNÍ: Použití YouTube streamů podléhá YouTube');
    console.log('[az_djdeck resolver] ToS, autorským právům a limitům (expirace URL, 429).');
    console.log('========================================================================');
});
