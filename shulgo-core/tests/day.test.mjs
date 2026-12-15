/* Planning ahead: today, tomorrow, a day on the calendar.   node --test shulgo-core/tests/day.test.mjs */

import assert from 'node:assert/strict';
import { test } from 'node:test';

import { ShulGoApi } from '../api.js';
import { Cache } from '../cache.js';
import * as F from '../format.js';
import { Store } from '../store.js';

const KEY = `sg_live_${'0'.repeat(40)}`;
const at = (iso) => Math.floor(Date.parse(iso) / 1000);

test('the day is the place’s, not the machine’s', () => {
    const now = at('2026-12-15T23:30:00-05:00');
    assert.equal(F.todayIn('America/New_York', now), '2026-12-15');
    assert.equal(F.todayIn('Asia/Jerusalem', now), '2026-12-16');
});

test('a month of days can be picked, and nothing either side of it', () => {
    const today = '2026-12-15';
    assert.deepEqual(F.pickableDays(today), { today, tomorrow: '2026-12-16', max: '2027-01-14' });
    assert.ok(F.canPick('2026-12-15', today));
    assert.ok(F.canPick('2027-01-14', today));
    assert.ok(!F.canPick('2026-12-14', today));
    assert.ok(!F.canPick('2027-01-15', today));
    assert.ok(!F.canPick('', today));
    assert.ok(!F.canPick('tomorrow', today));
});

test('days keep their place across a clock change', () => {
    assert.equal(F.addDays('2026-10-31', 1), '2026-11-01');
    assert.equal(F.addDays('2026-11-01', 1), '2026-11-02');
    assert.equal(F.addDays('2027-03-13', 2), '2027-03-15');
});

test('words for a day', () => {
    const today = '2026-12-15';
    assert.equal(F.dayLabel(today, today), 'Today');
    assert.equal(F.dayLabel('2026-12-16', today), 'Tomorrow');
    assert.match(F.dayLabel('2026-12-18', today), /Fri/);
    assert.equal(F.nothingOn(today, today), 'No more minyanim listed today');
    assert.equal(F.nothingOn('2026-12-16', today, 'mincha'), 'No Mincha listed for tomorrow');
});

test('the calendar is whole weeks, and stops where ShulGo does', () => {
    const december = F.monthGrid('2026-12', '2026-12-15');
    assert.equal(december.previous, null);
    assert.equal(december.next, '2027-01');
    assert.ok(december.weeks.every((w) => w.length === 7));
    assert.equal(december.weeks[0][2].date, '2026-12-01'); // a Tuesday
    const days = december.weeks.flat().filter(Boolean);
    assert.equal(days.length, 31);
    assert.equal(days.filter((d) => d.pickable).length, 17);
    assert.equal(days.find((d) => d.isToday).day, 15);
    const january = F.monthGrid('2027-01', '2026-12-15');
    assert.equal(january.previous, '2026-12');
    assert.equal(january.next, null);
});

/** A ShulGo that answers whatever was asked, and remembers the asking. */
function pretend({ delay = () => 0, knowsDates = true } = {}) {
    const asked = [];
    const transport = async (url) => {
        const u = new URL(url);
        const path = u.pathname.split('/').pop();
        const q = Object.fromEntries(u.searchParams);
        asked.push({ path, ...q });
        await new Promise((r) => setTimeout(r, delay(q)));
        const zone = 'America/New_York';
        const data = path === 'next'
            ? [{ tefillah: q.tefillah ?? 'shacharis', starts_at: `${q.date ?? '2099-01-01'}T23:59:00-05:00`, shul: { display_name: q.date ?? 'now' } }]
            : (path === 'calendar' ? [{ date: `${q.month}-20`, hebrew: 'a Hebrew date', events: [] }] : (path === 'zmanim' ? {} : []));

        return { status: 200, headers: new Map(), body: JSON.stringify({ data, meta: { timezone: zone, date: path === 'next' && knowsDates ? q.date ?? null : null } }) };
    };
    const written = [];
    const api = new ShulGoApi({ apiKey: KEY, transport, cache: new Cache({ read: () => null, write: (t) => written.push(t) }) });
    const config = { refreshSeconds: 60, tefillah: 'next', windowMinutes: 120, travelMode: 'drive', mikvahFor: null };
    const store = new Store(api, config, { resolve: async () => ({ lat: 40, lng: -74, label: 'Lakewood' }) });

    return { asked, api, config, store };
}

test('a picked day leaves the next minyan alone', async () => {
    const { store, asked } = pretend();
    await store.refresh();
    const headline = store.headline;
    const day = F.addDays(store.today, 3);
    await store.pickDay(day);
    assert.equal(store.headline, headline);
    assert.equal(store.state.day.minyanim[0].shul.display_name, day);
    assert.equal(store.state.day.loading, false);
    const call = asked.findLast((a) => a.path === 'next');
    assert.equal(call.date, day);
    assert.equal(call.window, undefined);
    await store.pickDay(null);
    assert.equal(store.state.day, null);
});

test('the last day tapped wins, whichever answer comes back last', async () => {
    const slow = {};
    const { store } = pretend({ delay: (q) => slow[q.date] ?? 0 });
    await store.refresh();
    const [first, second] = [F.addDays(store.today, 1), F.addDays(store.today, 2)];
    slow[first] = 40;
    await Promise.all([store.pickDay(first), store.pickDay(second)]);
    assert.equal(store.state.day.date, second);
    assert.equal(store.state.day.minyanim[0].shul.display_name, second);
});

test('changing the tefillah asks again for the day on show', async () => {
    const { store, config, asked } = pretend();
    await store.refresh();
    await store.pickDay(F.addDays(store.today, 1));
    config.tefillah = 'mincha';
    await store.refresh();
    assert.equal(store.state.day.minyanim[0].tefillah, 'mincha');
    const before = asked.length;
    await store.refresh();
    assert.equal(asked.length, before, 'nothing changed, so nothing was asked');
});

test('a setting changed while a refresh is out is not lost', async () => {
    const { store, config } = pretend({ delay: () => 5 });
    const out = store.refresh();
    await new Promise((r) => setTimeout(r, 2)); // the request has gone
    config.tefillah = 'maariv';
    await store.refresh();
    await out;
    assert.equal(store.state.minyanim[0].tefillah, 'maariv');
});

test('a day out of range, or one a ShulGo can’t answer for, is never shown as that day', async () => {
    const { store } = pretend({ knowsDates: false });
    await store.refresh();
    await store.pickDay(F.addDays(store.today, 45));
    assert.equal(store.state.day, null);
    await store.pickDay(F.addDays(store.today, 2));
    assert.deepEqual(store.state.day.minyanim, []);
    assert.equal(store.state.day.error.code, 'no_date');
});

test('a day’s long list is not written to disk', async () => {
    const { store, api } = pretend();
    await store.refresh();
    await store.pickDay(F.addDays(store.today, 1));
    assert.ok([...api._kept._entries.keys()].every((k) => !k.includes('date=')));
});
