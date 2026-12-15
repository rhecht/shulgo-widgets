/* A ShulGo to try the widgets against: made-up shuls, real shapes, no key and no network.
 *
 *   node integrations/tools/pretend-shulgo.mjs [port]
 *
 * Point a widget's API address at http://localhost:8099/api/v1 and give it any well-formed key. The
 * shapes are the ones app/Controllers/Api/V1 answers with; the shuls are nobody's.
 */

import { createServer } from 'node:http';

const port = Number(process.argv[2] || 8099);
const ZONE = 'America/New_York';
const pad = (n) => String(n).padStart(2, '0');
const local = (d) => Object.fromEntries(new Intl.DateTimeFormat('en-US', {
    timeZone: ZONE, hourCycle: 'h23', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit',
}).formatToParts(d).map((p) => [p.type, p.value]));
const today = () => { const p = local(new Date()); return `${p.year}-${p.month}-${p.day}`; };
const addDays = (iso, n) => { const d = new Date(`${iso}T12:00:00Z`); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };
const clock = (h, m) => `${h % 12 || 12}:${pad(m)} ${h < 12 ? 'AM' : 'PM'}`;

const SHULS = ['Cong. Example on Maple', 'Beis Medrash Sample & Sons', 'Young Example of Elm Street', 'Kollel Placeholder', 'Agudah of Testville', 'Chabad of Nowhere'];
const TIMES = [['shacharis', 6, 20], ['shacharis', 6, 45], ['shacharis', 7, 15], ['shacharis', 8, 0], ['shacharis', 9, 0],
    ['mincha', 13, 45], ['mincha', 14, 15], ['mincha', 16, 15], ['mincha', 16, 20], ['maariv', 17, 15], ['maariv', 20, 0], ['maariv', 21, 30], ['maariv', 23, 45]];

function minyan(tefillah, date, h, m, i, extra = {}) {
    const offset = '-05:00';
    return { kind: 'scheduled', tefillah, starts_at: `${date}T${pad(h)}:${pad(m)}:00${offset}`, local_date: date, local_time: `${pad(h)}:${pad(m)}`,
        display_time: clock(h, m), status: 'scheduled', notes: i % 5 === 2 ? 'Downstairs' : null, nusach: ['Ashkenaz', 'Sefard', null][i % 3],
        distance_miles: 0.3 + i * 0.4, travel_min: 2 + i, travel_walk: i === 0, buffer_min: null, can_make_it: null,
        shul: { id: i + 1, slug: `example-${i + 1}`, display_name: SHULS[i % SHULS.length], name: SHULS[i % SHULS.length], venue_type: 'shul', url: `https://shulgo.com/shul/example-${i + 1}`, location: { lat: 40.09, lng: -74.21 } }, live: null, ...extra };
}

function next(q) {
    const wanted = (t) => !['shacharis', 'mincha', 'maariv'].includes(q.tefillah) || q.tefillah === t;
    if (q.date) {
        if (!/^\d{4}-\d{2}-\d{2}$/.test(q.date) || q.date < today() || q.date > addDays(today(), 30))
            return { data: [], meta: { date: null } };
        // Thursdays have nothing at all, so that the empty day can be looked at too.
        if (new Date(`${q.date}T12:00:00Z`).getUTCDay() === 4)
            return { data: [], meta: { date: q.date } };
        return { data: TIMES.map(([t, h, m], i) => minyan(t, q.date, h, m, i)).filter((r) => wanted(r.tefillah) && Date.parse(r.starts_at) > Date.now()), meta: { date: q.date } };
    }
    const data = [4, 18, 33, 52, 75, 96].map((min, i) => {
        const p = local(new Date(Date.now() + min * 60000));
        const make = min > 2 + i;
        return minyan(i % 2 ? 'maariv' : 'mincha', `${p.year}-${p.month}-${p.day}`, Number(p.hour), Number(p.minute), i,
            { starts_in_min: min, buffer_min: min - 2 - i, can_make_it: make });
    }).filter((r) => wanted(r.tefillah));
    return { data, meta: { date: null } };
}

const ROUTES = {
    next,
    zmanim: (q) => {
        const date = q.date || today();
        const z = (label, h, m) => ({ label, time: `${date}T${pad(h)}:${pad(m)}:00-05:00`, display: clock(h, m), about: null });
        return { data: { netz: z('Sunrise (Netz)', 7, 13), shma: z('Latest Shma (Gra)', 9, 32), chatzos: z('Midday (Chatzos)', 11, 52), shkiah: z('Sunset (Shkiah)', 16, 31), tzeis: z('Tzeis (8.5°)', 17, 14) }, meta: { date, timezone: ZONE } };
    },
    calendar: (q) => {
        const month = q.month || today().slice(0, 7);
        const count = new Date(Date.UTC(Number(month.slice(0, 4)), Number(month.slice(5)), 0)).getUTCDate();
        return { data: Array.from({ length: count }, (_, i) => ({ date: `${month}-${pad(i + 1)}`, hebrew: `${i + 1} Example, 5787`, events: i === 18 ? [{ title: 'Parshas Sample', category: 'parashat' }] : [] })), meta: { month, timezone: ZONE } };
    },
    events: () => ({ data: { events: [{ title: 'A shiur that isn’t', date: addDays(today(), 2), start_time: '8:00 PM', where: SHULS[0], distance_miles: 1.2 }], total: 1, page: 1 } }),
    shiurim: () => ({ data: { shiurim: [], total: 0, page: 1 } }),
    mikvaos: () => ({ error: { code: 'forbidden', message: 'Not with this key.' }, status: 403 }),
    places: (q) => ({ data: [{ label: `${q.q || 'Lakewood'}, NJ`, lat: 40.0979, lng: -74.2176, shuls: 12 }] }),
};

createServer((request, response) => {
    const url = new URL(request.url, 'http://x');
    const name = url.pathname.replace('/api/v1/', '');
    const q = Object.fromEntries(url.searchParams);
    const { status = 200, ...body } = ROUTES[name]?.(q) ?? { error: { code: 'not_found', message: 'No such thing.' }, status: 404 };
    console.log(request.method, request.url);
    response.writeHead(status, { 'Content-Type': 'application/json' });
    response.end(JSON.stringify(body.data !== undefined ? { meta: {}, ...body } : body));
}).listen(port, () => console.log(`A pretend ShulGo at http://localhost:${port}/api/v1`));
