/* ShulGo API v1 client.
 *
 * Plain JavaScript: it asks for an HTTP "transport" rather than reaching for one, so the same file serves
 * the GNOME widget (libsoup), a Mac or Windows build (fetch) and a phone build. Every call answers
 * {ok: true, data, meta} or {ok: false, code, message, status} — nothing throws at the caller, because a
 * widget in the top bar must never break the bar over a flaky network.
 *
 * Caching: each path+query is kept for its own little while (minyanim go stale fast, mikvaos don't), and
 * two requests for the same thing at once share one answer.
 */

/** How long an answer stays good, in seconds. */
const TTL = {
    next: 60,
    events: 600,
    mikvaos: 3600,
    zmanim: 21600,
    calendar: 43200,
    places: 300,
    shuls: 300,
    shiurim: 600,
};

/** What we tell the caller when something went wrong and the server didn't say. */
const FALLBACK = 'ShulGo couldn’t be reached.';

/** A whole day somebody picked to plan for changes far more slowly than "the next two hours". */
const DAY_TTL = 600;

const seconds = () => Date.now() / 1000;

export class ShulGoApi {
    /**
     * @param {object} opts
     * @param {string} opts.baseUrl     e.g. https://shulgo.com/api/v1
     * @param {string} opts.apiKey      sg_live_… (Admin › System › API & apps)
     * @param {Function} opts.transport (url, {headers, timeout}) => {status, body, headers}
     * @param {number} [opts.timeout]   seconds
     * @param {import('./cache.js').Cache} [opts.cache]
     *        where good answers are written down, so a request that fails can be answered from the last
     *        one instead of with nothing. Leave it out and the client simply has no memory.
     * @param {() => boolean} [opts.isOnline]
     *        what the machine says about the network. When it says no, we don't sit through a timeout
     *        to find out — we go straight to what was written down.
     */
    constructor({ baseUrl, apiKey, transport, timeout = 15, cache = null, isOnline = null } = {}) {
        if (typeof transport !== 'function')
            throw new Error('ShulGoApi needs a transport; see gnome/transport.js.');

        this._base = String(baseUrl || 'https://shulgo.com/api/v1').replace(/\/+$/, '');
        this._key = apiKey || '';
        this._transport = transport;
        this._timeout = timeout;
        this._cache = new Map();    // url -> {at, value}; this minute's answers
        this._kept = cache;         // the same answers, written down for when we're offline
        this._isOnline = isOnline;
        this._inFlight = new Map(); // url -> Promise
    }

    /** The key or the base URL changed: start clean. */
    reconfigure({ baseUrl, apiKey } = {}) {
        if (baseUrl !== undefined)
            this._base = String(baseUrl || '').replace(/\/+$/, '') || this._base;
        if (apiKey !== undefined)
            this._key = apiKey || '';
        this.forget();
    }

    /** Forgets this minute's answers. What's written down for offline use is left alone. */
    forget() {
        this._cache.clear();
    }

    /** Throws away the written-down answers too. */
    forgetEverything() {
        this._cache.clear();
        this._kept?.clear();
    }

    get hasKey() {
        return /^sg_live_[0-9a-f]{40}$/.test(this._key);
    }

    /** The public site behind this API, for "open in ShulGo" links. */
    get siteUrl() {
        return this._base.replace(/\/api\/v1$/, '') || 'https://shulgo.com';
    }

    // ---- the endpoints the widget uses -------------------------------------------------------

    /**
     * Minyanim near a point, soonest first: the ones starting within windowMin, or, with a date
     * (Y-M-D, today to 30 days ahead), that whole day there — the rest of it, for today.
     *
     * A day's answer is remembered for ten minutes but never written down. In Brooklyn it is hundreds
     * of minyanim, and the file is read whole every time the widget starts.
     */
    next({ lat, lng, tefillah = 'next', windowMin = 120, mode = 'drive', date = null }) {
        const q = date ? { lat, lng, date, mode } : { lat, lng, window: windowMin, mode };
        if (tefillah && tefillah !== 'next')
            q.tefillah = tefillah;

        return this._get('next', q, date ? { ttl: DAY_TTL, keep: false } : {});
    }

    /** Upcoming events within 50 miles (or everywhere, with no point). */
    events({ lat, lng, page = 1 } = {}) {
        const q = { page };
        if (lat !== undefined && lat !== null) {
            q.lat = lat;
            q.lng = lng;
        }

        return this._get('events', q);
    }

    /** Mikvaos near a point. ShulGo's own apps only — another key gets 403 forbidden. */
    mikvaos({ lat, lng, forWhom = null } = {}) {
        const q = { lat, lng };
        if (forWhom)
            q.for = forWhom;

        return this._get('mikvaos', q);
    }

    /** Today's zmanim (or another date) for a point. */
    zmanim({ lat, lng, date = null } = {}) {
        const q = { lat, lng };
        if (date)
            q.date = date;

        return this._get('zmanim', q);
    }

    /** A month of Hebrew dates, yomim tovim and candle lighting. */
    calendar({ lat, lng, month = null } = {}) {
        const q = { lat, lng };
        if (month)
            q.month = month;

        return this._get('calendar', q);
    }

    /**
     * Shiurim near a point, or matching a word.
     *
     * The server only treats it as "near here" when no search word is given — a typed search is
     * meant to reach the whole directory, not just your neighbourhood — so lat/lng and q are passed
     * as they come and the decision is left where it belongs.
     */
    shiurim({ lat, lng, q = '', category = '', page = 1 } = {}) {
        const query = { page };
        if (q)
            query.q = q;
        if (category)
            query.category = category;
        if (!q && lat !== undefined && lat !== null) {
            query.lat = lat;
            query.lng = lng;
        }

        return this._get('shiurim', query);
    }

    // ---- linking this computer, which is how a key is got in the first place -----------------

    /**
     * Begin "link this computer" (RFC 8628 §3.1). Answers a short code to show and a device code to
     * poll with.
     *
     * Deliberately not through _get: these two carry no API key — being how a machine gets one —
     * and must never be cached or answered from what was written down for offline use.
     */
    deviceStart(clientName, deviceName = '') {
        return this._post('device/code', { client_name: clientName, device_name: deviceName || '' });
    }

    /**
     * Ask whether it has been approved yet (RFC 8628 §3.4).
     *
     * authorization_pending and slow_down come back with a 200 and an error code, which _answer
     * turns into {ok: false, code}. Those are the normal course of events, not failures.
     */
    devicePoll(deviceCode) {
        return this._post('device/token', { device_code: deviceCode });
    }

    /** An unauthenticated POST: no key, no cache, no offline fallback. */
    async _post(path, body) {
        let answer;
        try {
            answer = await this._transport(`${this._base}/${path}`, {
                method: 'POST',
                body,
                headers: { Accept: 'application/json' },
                timeout: this._timeout,
            });
        } catch (e) {
            return {
                ok: false,
                code: e?.code === 'timeout' ? 'timeout' : 'network',
                message: e?.message || FALLBACK,
                status: 0,
            };
        }

        return this._answer(answer);
    }

    /** Cities, neighborhoods and zip codes, for the place box. */
    places(q) {
        const text = String(q || '').trim();
        if (text.length < 2)
            return Promise.resolve({ ok: true, data: [], meta: {} });

        return this._get('places', { q: text, limit: 8 });
    }

    // ---- the plumbing ------------------------------------------------------------------------

    /**
     * What we file an answer under. Not the URL: a location fix wanders by a few metres between
     * readings, so the exact URL is never asked for twice and nothing written down would ever be found
     * again. Rounding the point to about a hundred metres makes the key stand still while the request
     * itself stays exact.
     *
     * A hundred metres is nothing against the distances this shows, and an answer served from the cache
     * is openly an old one anyway.
     */
    _cacheKey(path, query) {
        const coarse = { ...query };
        for (const name of ['lat', 'lng']) {
            if (coarse[name] !== undefined && coarse[name] !== null && coarse[name] !== '')
                coarse[name] = Number(coarse[name]).toFixed(3);
        }

        return this._url(path, coarse);
    }

    _url(path, query) {
        const parts = [];
        for (const [k, v] of Object.entries(query || {})) {
            if (v === undefined || v === null || v === '')
                continue;
            parts.push(`${encodeURIComponent(k)}=${encodeURIComponent(String(v))}`);
        }

        return `${this._base}/${path}${parts.length ? `?${parts.join('&')}` : ''}`;
    }

    /**
     * One GET, cached and de-duplicated.
     *
     * @param {string} path
     * @param {object} query
     * @param {object} [opts]
     * @param {boolean} [opts.fresh] ignore anything cached
     * @param {number} [opts.ttl]    how long the answer stays good, when it isn't the path's usual
     * @param {boolean} [opts.keep]  write a good answer down for offline use
     */
    async _get(path, query, { fresh = false, ttl = TTL[path] ?? 60, keep = true } = {}) {
        const url = this._url(path, query);
        const key = this._cacheKey(path, query);
        const now = seconds();

        if (!fresh) {
            const hit = this._cache.get(key);
            if (hit && now - hit.at < ttl)
                return { ...hit.value, cachedAt: hit.at };

            const waiting = this._inFlight.get(key);
            if (waiting)
                return waiting;
        }

        if (!this.hasKey) {
            return {
                ok: false,
                code: 'no_key',
                message: 'Add your ShulGo API key in Settings to see minyanim.',
                status: 0,
            };
        }

        // No point sitting through a fifteen-second timeout to be told what the machine already knows.
        if (this._isOnline && this._isOnline() === false) {
            return this._fallback(key, path, {
                ok: false, code: 'offline', message: 'This computer is offline.', status: 0,
            });
        }

        const job = this._fetch(url).then((value) => {
            this._inFlight.delete(key);
            // Only good answers are kept; an error should be retried, not remembered.
            if (value.ok) {
                this._cache.set(key, { at: seconds(), value });
                if (keep)
                    this._kept?.set(key, { data: value.data, meta: value.meta });

                return value;
            }

            return this._fallback(key, path, value);
        }).catch((e) => {
            this._inFlight.delete(key);

            return this._fallback(key, path, {
                ok: false, code: 'network', message: e?.message || FALLBACK, status: 0,
            });
        });
        this._inFlight.set(key, job);

        return job;
    }

    /**
     * A request has failed. If we wrote down a good answer to the same question, hand that back instead
     * of nothing — marked `stale`, with when it was taken and what went wrong, so the panel can say so
     * plainly rather than pretending.
     *
     * An answer the server itself refused — a bad key, a key not allowed to read mikvaos — is not a
     * network problem and is never papered over with an old one.
     */
    _fallback(key, path, failure) {
        const serverSaidNo = failure.status >= 400 && failure.status < 500;
        if (serverSaidNo)
            return failure;

        const kept = this._kept?.getUsable(key, path);
        if (!kept)
            return failure;

        return {
            ok: true,
            data: kept.value.data,
            meta: kept.value.meta ?? {},
            status: failure.status,
            stale: true,
            cachedAt: kept.at,
            why: failure.code,
            whyMessage: failure.message,
        };
    }

    async _fetch(url) {
        let answer;
        try {
            answer = await this._transport(url, {
                headers: { 'X-Api-Key': this._key, Accept: 'application/json' },
                timeout: this._timeout,
            });
        } catch (e) {
            return {
                ok: false,
                code: e?.code === 'timeout' ? 'timeout' : 'network',
                message: e?.message || FALLBACK,
                status: 0,
            };
        }

        return this._answer(answer);
    }

    /** Turn a transport answer into the {ok} shape, the same way for a GET and a POST. */
    _answer(answer) {
        const status = Number(answer?.status ?? 0);
        let body = {};
        try {
            body = answer?.body ? JSON.parse(answer.body) : {};
        } catch {
            body = {};
        }

        if (status >= 200 && status < 300 && body && 'data' in body)
            return { ok: true, data: body.data, meta: body.meta ?? {}, status };

        const err = body?.error ?? {};
        const retryAfter = Number(answer?.headers?.get?.('Retry-After') || 0) || null;

        return {
            ok: false,
            status,
            code: err.code || `http_${status}`,
            message: err.message || this._httpMessage(status),
            retryAfter,
            // RFC 8628 sends the polling interval back with slow_down; the linking code needs it.
            ...(Number.isFinite(err.interval) ? { interval: err.interval } : {}),
        };
    }

    _httpMessage(status) {
        if (status === 0)
            return FALLBACK;
        if (status === 401)
            return 'That ShulGo API key isn’t valid. Check it in Settings.';
        if (status === 403)
            return 'This ShulGo API key isn’t allowed to read that.';
        if (status === 429)
            return 'ShulGo is asking us to slow down. Trying again shortly.';
        if (status >= 500)
            return 'ShulGo had a problem answering. Trying again shortly.';

        return `ShulGo answered ${status}.`;
    }
}
