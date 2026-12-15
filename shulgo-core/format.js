/* Turning ShulGo's JSON into the words and shapes the widget shows.
 *
 * Plain JavaScript on purpose: no GLib, no GTK, no Shell. The top-bar widget and the ShulGo app share it
 * today, and a Mac, Windows, iOS or Android build can take this file as it stands.
 */

/** The API sends codes; these are the words ShulGo itself uses. */
const TEFILLAH = {
    shacharis: 'Shacharis',
    mincha: 'Mincha',
    maariv: 'Maariv',
    selichos: 'Selichos',
    musaf: 'Musaf',
    neilah: 'Neilah',
};

/** Who a mikvah is for. */
const FOR_WHOM = { women: 'Women', men: 'Men', keilim: 'Keilim' };

function titleCase(text) {
    const s = String(text ?? '');

    return s.charAt(0).toUpperCase() + s.slice(1);
}

export function tefillahLabel(code) {
    if (!code)
        return 'Minyan';

    return TEFILLAH[code] ?? titleCase(code);
}

export function forWhomLabel(code) {
    return FOR_WHOM[code] ?? titleCase(code);
}

/** Seconds since the epoch for an ISO 8601 time with an offset, or null. */
export function toUnix(iso) {
    if (!iso)
        return null;
    const ms = Date.parse(iso);

    return Number.isFinite(ms) ? Math.floor(ms / 1000) : null;
}

export function nowUnix() {
    return Math.floor(Date.now() / 1000);
}

/**
 * Minutes from now until an ISO time, worked out locally so a countdown can tick between requests
 * instead of asking the server again every minute.
 */
export function minutesUntil(iso, now = nowUnix()) {
    const at = toUnix(iso);
    if (at === null)
        return null;

    return Math.floor((at - now) / 60);
}

/** 0 → "now", 6 → "in 6 min", 95 → "in 1h 35m", −4 → "4 min ago". */
export function countdown(minutes) {
    if (minutes === null || minutes === undefined)
        return '';
    if (minutes === 0)
        return 'now';
    if (minutes < 0) {
        const past = Math.abs(minutes);

        return past < 60 ? `${past} min ago` : `${Math.floor(past / 60)}h ago`;
    }
    if (minutes < 60)
        return `in ${minutes} min`;
    const h = Math.floor(minutes / 60);
    const m = minutes % 60;

    return m ? `in ${h}h ${m}m` : `in ${h}h`;
}

/** The short form for the top bar: "6m", "1h35". */
export function countdownShort(minutes) {
    if (minutes === null || minutes === undefined)
        return '';
    if (minutes <= 0)
        return 'now';
    if (minutes < 60)
        return `${minutes}m`;
    const h = Math.floor(minutes / 60);
    const m = minutes % 60;

    return m ? `${h}h${String(m).padStart(2, '0')}` : `${h}h`;
}

/** 0.49 → "0.5 mi"; 12.4 → "12 mi". */
export function miles(value) {
    // The empty string is checked for by name because Number('') is 0, not NaN: without this an empty
    // distance printed "0.0 mi" and told someone the shul was where they were standing. A distance we
    // don't have has to come out as nothing at all.
    if (value === null || value === undefined || value === '')
        return '';
    const n = Number(value);
    if (!Number.isFinite(n))
        return '';

    return n < 10 ? `${n.toFixed(1)} mi` : `${Math.round(n)} mi`;
}

/**
 * "about 5 min drive" / "12 min walk", or nothing when ShulGo couldn't route it.
 *
 * travel_min always matches the mode that was asked for. The item's own travel_walk flag means something
 * narrower — you asked to drive, but it's near enough to walk — so the words follow the mode first, the
 * way shulgo.com's own pages put it.
 */
export function travel(item, mode = 'drive') {
    const min = item?.travel_min;
    if (min === null || min === undefined)
        return '';

    return mode === 'walk' || item.travel_walk ? `${min} min walk` : `about ${min} min drive`;
}

/**
 * How a minyan stands against the clock, for the colour of its dot and the panel pill:
 *   'comfortable' — plenty of room      'tight' — you'd have to leave now
 *   'missed'      — can't be made       'unknown' — ShulGo couldn't route it
 */
export function urgency(item) {
    if (item?.can_make_it === false)
        return 'missed';
    if (item?.can_make_it === null || item?.can_make_it === undefined)
        return 'unknown';
    // Number(null) is 0 but Number(undefined) is NaN, so coercing straight to a number made a null
    // buffer read as 'tight' while an absent one read as 'comfortable' — the same absence of
    // information, reported two different ways. Absence is handled first so it means one thing.
    // can_make_it is already true by this point: ShulGo believes you can get there, and with no
    // buffer figure to contradict that there is no reason to tell anyone to run.
    const raw = item.buffer_min;
    const buffer = raw === null || raw === undefined || raw === '' ? NaN : Number(raw);

    return Number.isFinite(buffer) && buffer <= 5 ? 'tight' : 'comfortable';
}

/** The one line under a minyan's name: shul, distance, how long to get there, nusach. */
export function minyanSubtitle(item, mode = 'drive') {
    const bits = [];
    if (item.kind === 'live')
        bits.push(item.live?.notes ? 'Forming now' : 'Forming nearby');
    else if (item.shul?.display_name)
        bits.push(item.shul.display_name);

    const d = miles(item.distance_miles);
    if (d)
        bits.push(d);
    const t = travel(item, mode);
    if (t)
        bits.push(t);
    if (item.nusach)
        bits.push(item.nusach);

    return bits.join(' · ');
}

/** The second line, when there is one worth showing: a note, a one-off change, a standing minyan's venue. */
export function minyanNote(item) {
    const bits = [];
    if (item.kind === 'standing' && item.shul?.venue_label)
        bits.push(item.shul.venue_label);
    if (item.status && item.status !== 'scheduled')
        bits.push(titleCase(item.status));
    if (item.notes)
        bits.push(item.notes);

    return bits.join(' · ');
}

/**
 * "Women" or "Men" when a shiur is for one of them, and nothing at all when it's for everyone.
 *
 * The same rule shulgo.com's own shiurim page uses: it prints the word only for 'women' and 'men',
 * because "Everyone" on every second row is noise rather than information.
 */
export function audienceLabel(code) {
    return code === 'women' ? 'Women' : (code === 'men' ? 'Men' : '');
}

/**
 * The line under a shiur's name: who gives it, where it is, who it's for.
 *
 * The time is not in here. Unlike a minyan, a shiur's `when` arrives already written out by the
 * server ("Mondays, 8:00 PM"), because it is a weekday pattern rather than a moment, and nothing on
 * this side would improve it.
 */
export function shiurSubtitle(item) {
    const bits = [];
    if (item?.maggid)
        bits.push(item.maggid);

    const shul = item?.shul;
    if (shul?.name)
        bits.push([shul.name, shul.city].filter((x) => x).join(', '));
    else if (item?.place)
        bits.push(item.place);

    if (item?.online)
        bits.push('Online');

    const who = audienceLabel(item?.audience);
    if (who)
        bits.push(who);

    return bits.join(' · ');
}

/** Where to send a map app for this minyan. */
export function minyanDestination(item) {
    if (item.kind === 'live')
        return item.live?.directions ?? null;
    const loc = item.shul?.location;
    if (loc)
        return `${loc.lat},${loc.lng}`;

    return item.shul?.address?.formatted ?? null;
}

/** A map link that works on every desktop and phone we build for. */
export function mapsUri(destination) {
    if (!destination)
        return null;

    return `https://www.google.com/maps/dir/?api=1&destination=${encodeURIComponent(destination)}`;
}

/** Midnight local time for a Y-M-D string, as a Date. */
function dateOnly(isoDate) {
    const [y, m, d] = String(isoDate || '').split('-').map(Number);
    if (!y || !m || !d)
        return null;

    return new Date(y, m - 1, d, 12, 0, 0);
}

/** A date as Y-M-D in local time; today by default. */
export function todayIso(now = new Date()) {
    const pad = (n) => String(n).padStart(2, '0');

    return `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}`;
}

/** "Tue 17 Nov" for an event's date, and "Today" / "Tomorrow" when it's close. */
/**
 * `now` is a unix time and defaults to the real clock, so nothing about how this behaves changes.
 * It exists so the test fixtures can be generated against a frozen instant: when these two read the
 * wall clock directly, answers generated on one day stopped matching the next, the whole
 * same-words-as-the-JavaScript class skipped itself, and the only check holding the five widgets to
 * one wording quietly went missing from every build after the day it was generated.
 */
export function eventDate(isoDate, now = nowUnix()) {
    const when = dateOnly(isoDate);
    if (!when)
        return String(isoDate ?? '');
    const today = dateOnly(todayIso(new Date(now * 1000)));
    const days = Math.round((when - today) / 86400000);
    if (days === 0)
        return 'Today';
    if (days === 1)
        return 'Tomorrow';

    const options = days < 180 && days > -180
        ? { weekday: 'short', day: 'numeric', month: 'short' }
        : { day: 'numeric', month: 'short', year: 'numeric' };
    try {
        return new Intl.DateTimeFormat(undefined, options).format(when);
    } catch {
        return isoDate;
    }
}

// ---- planning ahead: today, tomorrow, or a day on the calendar --------------------------------------

/** As far ahead as ShulGo keeps minyan times; its API answers nothing for a later date. */
export const DAYS_AHEAD = 30;

/** Y-M-D for right now in a time zone. A widget in Toronto may be looking at Jerusalem, where it is already tomorrow. */
export function todayIn(zone, now = nowUnix()) {
    const when = new Date(now * 1000);
    if (zone) {
        try {
            const parts = Object.fromEntries(new Intl.DateTimeFormat('en-US', {
                timeZone: zone, year: 'numeric', month: '2-digit', day: '2-digit',
            }).formatToParts(when).map((p) => [p.type, p.value]));

            return `${parts.year}-${parts.month}-${parts.day}`;
        } catch { /* a zone this machine has never heard of: use its own clock */ }
    }

    return todayIso(when);
}

/** Y-M-D, some days later. */
export function addDays(isoDate, days) {
    const when = dateOnly(isoDate);
    if (!when)
        return null;
    when.setDate(when.getDate() + days);

    return todayIso(when);
}

/** The days somebody can pick, given what day it is at the place. */
export function pickableDays(today) {
    return { today, tomorrow: addDays(today, 1), max: addDays(today, DAYS_AHEAD) };
}

/** Is this a day ShulGo can answer for? */
export function canPick(isoDate, today) {
    return dateOnly(isoDate) !== null && isoDate >= today && isoDate <= addDays(today, DAYS_AHEAD);
}

/** "Today", "Tomorrow", or "Wed, Dec 16". */
export function dayLabel(isoDate, today) {
    if (isoDate === today)
        return 'Today';
    if (isoDate === addDays(today, 1))
        return 'Tomorrow';
    const when = dateOnly(isoDate);
    if (!when)
        return String(isoDate ?? '');
    try {
        return new Intl.DateTimeFormat(undefined, { weekday: 'short', day: 'numeric', month: 'short' }).format(when);
    } catch {
        return isoDate;
    }
}

/** What an empty day says: "No Mincha listed for tomorrow", "No minyanim listed for Wed, Dec 16". */
export function nothingOn(isoDate, today, tefillah = 'next') {
    const label = dayLabel(isoDate, today);
    const what = tefillah && tefillah !== 'next' ? tefillahLabel(tefillah) : 'minyanim';
    if (label === 'Today')
        return `No more ${what} listed today`;

    return `No ${what} listed for ${label === 'Tomorrow' ? 'tomorrow' : label}`;
}

/**
 * What goes under the time in a picked day's list. The heading already names the day, so a countdown is
 * only worth the room when the minyan is close enough to be leaving for.
 */
export function plannedCountdown(item, now = nowUnix()) {
    const minutes = minutesUntil(item?.starts_at, now);

    return minutes !== null && minutes >= 0 && minutes < 180 ? countdown(minutes) : '';
}

/**
 * One month laid out in weeks from Sunday, for the builds that have to draw their own calendar.
 * Blank cells are null; a day outside what ShulGo can answer for is there but not pickable.
 *
 * @param {string} isoMonth Y-M
 * @returns {{title: string, previous: string|null, next: string|null, weeks: Array<Array<{date: string, day: number, pickable: boolean, isToday: boolean}|null>>}}
 */
export function monthGrid(isoMonth, today) {
    const [year, month] = isoMonth.split('-').map(Number);
    const pad = (n) => String(n).padStart(2, '0');
    const count = new Date(year, month, 0, 12).getDate();
    const cells = new Array(new Date(year, month - 1, 1, 12).getDay()).fill(null);
    for (let day = 1; day <= count; day++) {
        const date = `${year}-${pad(month)}-${pad(day)}`;
        cells.push({ date, day, pickable: canPick(date, today), isToday: date === today });
    }
    while (cells.length % 7)
        cells.push(null);
    const weeks = [];
    for (let i = 0; i < cells.length; i += 7)
        weeks.push(cells.slice(i, i + 7));

    const beside = (by) => {
        const d = new Date(year, month - 1 + by, 1, 12);

        return `${d.getFullYear()}-${pad(d.getMonth() + 1)}`;
    };
    let title = isoMonth;
    try {
        title = new Intl.DateTimeFormat(undefined, { month: 'long', year: 'numeric' }).format(new Date(year, month - 1, 1, 12));
    } catch { /* the numbers will do */ }

    return {
        title,
        previous: beside(-1) >= today.slice(0, 7) ? beside(-1) : null,
        next: beside(1) <= addDays(today, DAYS_AHEAD).slice(0, 7) ? beside(1) : null,
        weeks,
    };
}

/** Zmanim come back as an object; this puts them in clock order and says which is still ahead. */
export function zmanimList(data, now = nowUnix()) {
    const rows = Object.entries(data || {})
        .filter(([, z]) => z && z.time)
        .map(([name, z]) => ({ name, ...z, at: toUnix(z.time) }))
        .filter((z) => z.at !== null)
        .sort((a, b) => a.at - b.at);
    const nextIndex = rows.findIndex((r) => r.at > now);

    return rows.map((r, i) => ({ ...r, isNext: i === nextIndex, past: r.at <= now }));
}

/** A one-line "what today is", from the calendar endpoint's day. */
export function hebrewDayLine(day) {
    if (!day)
        return '';
    const titles = (day.events || [])
        .filter((e) => e.category !== 'note' && e.category !== 'zmanim' && e.category !== 'candles')
        .map((e) => e.title);
    const extra = titles.length ? ` · ${titles.slice(0, 2).join(' · ')}` : '';

    return `${day.hebrew || ''}${extra}`.trim();
}

/**
 * The mikvah data comes from mikvah.org and their terms say so on the page. The API sends
 * {text, name, logo, url}; this is the line to print, and the URL to open.
 */
export function creditLine(attribution) {
    if (!attribution)
        return null;
    if (typeof attribution === 'string')
        return { text: attribution, url: null };

    return {
        text: [attribution.text, attribution.name].filter((x) => x).join(' ') || null,
        url: attribution.url ?? null,
    };
}

/** Candle lighting for a day, when the calendar has it. */
export function candleLighting(day) {
    const e = (day?.events || []).find((x) => x.category === 'candles' || /candle/i.test(x.title || ''));

    return e?.display_time ?? null;
}

/** Pango and Clutter both read markup, so anything from the API has to be made safe first. */
export function escapeMarkup(text) {
    return String(text ?? '')
        .replace(/&/g, '&amp;')
        .replace(/</g, '&lt;')
        .replace(/>/g, '&gt;')
        .replace(/"/g, '&quot;')
        .replace(/'/g, '&apos;');
}

/**
 * The machine's own time zone, as an IANA name like "America/Toronto". Works the same in GJS and in
 * Node, which is why the travelling check lives in core rather than in each platform.
 */
export function systemTimezone() {
    try {
        return Intl.DateTimeFormat().resolvedOptions().timeZone || null;
    } catch {
        return null;
    }
}

/** "America/Argentina/Buenos_Aires" → "Buenos Aires". The city is the part worth saying out loud. */
export function placeFromTimezone(zone) {
    if (!zone)
        return '';
    const city = String(zone).split('/').pop();

    return city.replace(/_/g, ' ');
}

/** "from 1:45 PM", or "from yesterday" once it's no longer today's. */
export function takenAt(unix, now = nowUnix()) {
    if (!unix)
        return '';
    const when = new Date(unix * 1000);
    const sameDay = todayIso(when) === todayIso(new Date(now * 1000));
    let clock;
    try {
        clock = new Intl.DateTimeFormat(undefined, { hour: 'numeric', minute: '2-digit' }).format(when);
    } catch {
        clock = `${when.getHours()}:${String(when.getMinutes()).padStart(2, '0')}`;
    }

    if (sameDay)
        return `from ${clock}`;

    const days = Math.round((dateOnly(todayIso(new Date(now * 1000)))
                             - dateOnly(todayIso(when))) / 86400000);
    if (days === 1)
        return `from yesterday, ${clock}`;

    let day;
    try {
        day = new Intl.DateTimeFormat(undefined, { weekday: 'short', day: 'numeric', month: 'short' }).format(when);
    } catch {
        day = todayIso(when);
    }

    return `from ${day}, ${clock}`;
}

/**
 * What to say when ShulGo can't be reached. Kept here so the top-bar widget, the window and the Mac
 * panel all say it the same way — and say it kindly: this is a thing you glance at on your way out of
 * the door, not a server you are administering.
 *
 * @param {object} state the store's state
 * @param {boolean} hasAnything whether there is saved data to show behind the message
 * @returns {{title: string, body: string, tone: string}|null} null when all is well
 */
export function offlineNotice(state, hasAnything) {
    if (!state?.why)
        return null;

    const offline = state.why === 'offline';
    const taken = takenAt(state.staleSince);

    // A rejected key is not an outage, and it is the one failure that retrying cannot mend. It used
    // to arrive here as "ShulGo isn't answering just now \u2014 it keeps trying in the background",
    // which blamed the wrong thing and promised something that could never happen: somebody sat
    // waiting for a widget that was never going to recover on its own. Linking the same computer
    // twice replaces the older key, so this is a state people reach by ordinary means.
    if (state.why === 'key') {
        return {
            tone: 'resting',
            action: 'link',
            title: 'This computer isn\u2019t linked any more',
            body: hasAnything
                ? 'Its key was replaced or removed, so these times have stopped updating. Link it again.'
                : 'Its key was replaced or removed. Linking the same computer again replaces the old '
                    + 'key, so this happens if you link it twice. Link it again and the times come back.',
            short: 'This computer isn\u2019t linked any more',
        };
    }

    if (hasAnything) {
        const title = offline ? 'You’re offline' : 'ShulGo isn’t answering';

        return {
            tone: 'resting',
            title,
            body: taken
                ? `This is the list ${taken}. It’ll catch up on its own.`
                : 'Showing what was here a moment ago. It’ll catch up on its own.',
            // One line, for somewhere that gets a single ellipsising line and no wrap — a GTK banner,
            // a tooltip. Everything that matters and nothing that doesn't.
            short: taken ? `${title} — showing the list ${taken}` : title,
        };
    }

    const title = offline ? 'You’re offline' : 'ShulGo isn’t answering just now';

    return {
        tone: 'resting',
        title,
        body: offline
            ? 'Nothing saved yet to show you. The moment you’re back, this fills itself in.'
            : 'Nothing saved yet to show you. It keeps trying in the background.',
        short: title,
    };
}

/** "Updated 2 min ago", for the footer. */
export function updatedAgo(unix, now = nowUnix()) {
    if (!unix)
        return '';
    const mins = Math.floor((now - unix) / 60);
    if (mins <= 0)
        return 'Updated just now';
    if (mins === 1)
        return 'Updated a minute ago';
    if (mins < 60)
        return `Updated ${mins} min ago`;
    const h = Math.floor(mins / 60);

    return `Updated ${h} hour${h === 1 ? '' : 's'} ago`;
}
