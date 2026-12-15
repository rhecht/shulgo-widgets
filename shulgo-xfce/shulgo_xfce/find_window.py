"""Find a minyan: today, tomorrow, or a day on the calendar — imported only when somebody opens it.

The tray menu answers "what's next from now", which is what a glance is for. This answers "when is
Shacharis on Thursday", which is a different question and wants room for a calendar and a whole day's
list: a day in Brooklyn is hundreds of minyanim.

The list is a Gtk.TreeView on a plain ListStore and nothing fancier. It is the one GTK widget that
draws only the rows on screen, so those hundreds cost a Pentium III no more than a dozen.

Which days can be picked and what each is called live in fmt.py, where they are tested.
"""

import threading

import gi

gi.require_version('Gtk', '3.0')
from gi.repository import Gio, GLib, Gtk, Pango  # noqa: E402

from . import config, icon as icons  # noqa: E402
from .fmt import (  # noqa: E402
    add_days, can_pick, day_label, maps_uri, miles, minyan_destination, minyan_note, minyan_time,
    minyan_where, nothing_on, planned_rows, tefillah_label, today_in, travel,
)
from .pick import rows as rows_in  # noqa: E402

TEFILLOS = (('next', 'Every tefillah'), ('shacharis', 'Shacharis'), ('mincha', 'Mincha'),
            ('maariv', 'Maariv'))


class FindWindow(Gtk.Window):
    def __init__(self, api, settings, zone=None, on_close=None, day='today'):
        super().__init__(title='Find a minyan')
        self.api = api
        self.settings = settings
        self.zone = zone
        self._on_close = on_close
        self._asked = 0       # which asking is the latest; an answer to an earlier one is dropped
        self._shown = []
        self._setting = False  # the calendar is being moved by us, not by a person

        self.set_default_size(900, 440)
        self.set_border_width(12)
        self.connect('destroy', self._finish)
        self.connect('key-press-event', self._on_key)
        try:
            self.set_icon_name(icons.ICON_NAME)
        except Exception:
            pass

        across = Gtk.Box(spacing=12)
        self.add(across)
        across.pack_start(self._choices(), False, False, 0)
        across.pack_start(self._results(), True, True, 0)
        self.show_all()

        self.pick(add_days(self.today, 1) if day == 'tomorrow' else self.today)
        if day == 'pick':
            self.calendar.grab_focus()

    @property
    def today(self):
        return today_in(self.zone)

    # ---- the two halves --------------------------------------------------------------------

    def _choices(self):
        column = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)

        quick = Gtk.Box(spacing=6, homogeneous=True)
        for label, days in (('Today', 0), ('Tomorrow', 1)):
            button = Gtk.Button(label=label)
            button.connect('clicked', lambda _b, n=days: self.pick(add_days(self.today, n)))
            quick.pack_start(button, True, True, 0)
        column.pack_start(quick, False, False, 0)

        self.calendar = Gtk.Calendar()
        self.calendar.connect('day-selected', self._on_calendar)
        # Turning the page keeps the day's number and says nothing about the day having changed.
        self.calendar.connect('month-changed', self._on_calendar)
        column.pack_start(self.calendar, False, False, 0)

        self.tefillah = Gtk.ComboBoxText()
        for value, label in TEFILLOS:
            self.tefillah.append(value, label)
        wanted = self.settings.get('tefillah', 'next')
        self.tefillah.set_active_id(wanted if wanted in dict(TEFILLOS) else 'next')
        self.tefillah.connect('changed', lambda *_: self.look())
        column.pack_start(self.tefillah, False, False, 0)

        return column

    def _results(self):
        column = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)

        self.heading = Gtk.Label()
        self.heading.set_xalign(0.0)
        self.heading.set_ellipsize(Pango.EllipsizeMode.END)
        column.pack_start(self.heading, False, False, 0)

        # time, tefillah, shul, how far, note
        self.store = Gtk.ListStore(str, str, str, str, str)
        self.list = Gtk.TreeView(model=self.store)
        for i, title in enumerate(('Time', 'Tefillah', 'Where', 'How far', 'Note')):
            cell = Gtk.CellRendererText()
            view = Gtk.TreeViewColumn(title, cell, text=i)
            view.set_resizable(True)
            if i == 2:
                view.set_expand(True)
                cell.set_property('ellipsize', Pango.EllipsizeMode.END)
                view.set_min_width(180)
            self.list.append_column(view)
        self.list.get_selection().connect('changed', self._on_selected)
        self.list.connect('row-activated', lambda *_: self._open_shul())

        scroller = Gtk.ScrolledWindow()
        scroller.set_shadow_type(Gtk.ShadowType.IN)
        scroller.add(self.list)
        column.pack_start(scroller, True, True, 0)

        buttons = Gtk.Box(spacing=8)
        buttons.set_halign(Gtk.Align.END)
        self.directions = Gtk.Button(label='Directions')
        self.directions.connect('clicked', lambda *_: self._open_directions())
        self.shul = Gtk.Button(label='This shul')
        self.shul.connect('clicked', lambda *_: self._open_shul())
        close = Gtk.Button(label='Close')
        close.connect('clicked', lambda *_: self.destroy())
        for button in (self.directions, self.shul, close):
            buttons.pack_start(button, False, False, 0)
        column.pack_start(buttons, False, False, 0)
        self._on_selected()

        return column

    # ---- picking a day ---------------------------------------------------------------------

    def pick(self, day):
        """Show this day: move the calendar to it, and ask."""
        self.day = day
        year, month, date = (int(p) for p in day.split('-'))
        self._setting = True
        self.calendar.select_month(month - 1, year)
        self.calendar.select_day(date)
        self._setting = False
        self.look()

    def _on_calendar(self, calendar):
        if self._setting:
            return
        year, month, date = calendar.get_date()
        day = '%04d-%02d-%02d' % (year, month + 1, date)
        if day == self.day:
            return
        self.day = day
        self.look()

    def look(self):
        """Ask ShulGo for the day on show, on a thread of its own."""
        self._asked += 1
        self._fill([])
        if not can_pick(self.day, self.today):
            # Turning the calendar to another month selects a day in it, so this is ordinary.
            self._say(day_label(self.day, self.today),
                      'ShulGo has times from today up to %s.'
                      % day_label(add_days(self.today, 30), self.today))

            return
        place = config.saved_place(self.settings)
        if place is None:
            self._say('Where are you?', 'Open Settings from the ShulGo icon and choose a place.')

            return
        if not self.api.has_key:
            self._say('This computer isn’t linked yet',
                      'Click the ShulGo icon, then “Link this computer”.')

            return

        self._say(day_label(self.day, self.today), 'Looking…')
        threading.Thread(target=self._ask, daemon=True, args=(
            self._asked, place, self.day, self.tefillah.get_active_id() or 'next',
            self.settings.get('travel-mode', 'drive'))).start()

    def _ask(self, number, place, day, tefillah, mode):
        """Runs OFF the main loop. Touches no widget, then hands the answer back."""
        answer = self.api.next(place[0], place[1], tefillah=tefillah, mode=mode, date=day)
        GLib.idle_add(self._answer, number, answer, day, tefillah, mode)

    def _answer(self, number, answer, day, tefillah, mode):
        # Another day was picked while this one was on its way, or the window has gone.
        if number != self._asked:
            return False

        label = day_label(day, self.today)
        if not answer.get('ok'):
            self._say(label, answer.get('message') or 'ShulGo couldn’t answer.')
        elif (answer.get('meta') or {}).get('date') != day:
            # An older ShulGo doesn't know &date= and answers with the next hour. Never call that Tuesday.
            self._say(label, 'ShulGo couldn’t look that day up.')
        else:
            rows = planned_rows(rows_in(answer))
            self._fill(rows, mode)
            if rows:
                self._say(label, '%d minyan%s' % (len(rows), '' if len(rows) == 1 else 'im'))
            else:
                self._say(label, nothing_on(day, self.today, tefillah))

        return False

    # ---- showing it ------------------------------------------------------------------------

    def _say(self, title, detail):
        self.heading.set_markup('<b>%s</b>   %s' % (GLib.markup_escape_text(title),
                                                    GLib.markup_escape_text(detail)))

    def _fill(self, rows, mode='drive'):
        self._shown = rows
        self.store.clear()
        for row in rows:
            self.store.append([
                minyan_time(row) or '',
                tefillah_label(row.get('tefillah')),
                minyan_where(row) or '',
                ' · '.join([x for x in (miles(row.get('distance_miles')), travel(row, mode)) if x]),
                ' · '.join([x for x in (row.get('nusach'), minyan_note(row)) if x]),
            ])
        if rows:
            self.list.scroll_to_point(0, 0)

    def _selected(self):
        _model, where = self.list.get_selection().get_selected()
        if where is None:
            return None

        return self._shown[self.store.get_path(where).get_indices()[0]]

    def _on_selected(self, *_):
        row = self._selected()
        self.directions.set_sensitive(bool(row and minyan_destination(row)))
        self.shul.set_sensitive(bool(row and (row.get('shul') or {}).get('url')))

    def _open_directions(self):
        row = self._selected()
        self._open(maps_uri(minyan_destination(row)) if row else None)

    def _open_shul(self):
        row = self._selected()
        self._open(((row or {}).get('shul') or {}).get('url'))

    def _open(self, uri):
        if not uri:
            return
        try:
            Gio.AppInfo.launch_default_for_uri(uri, None)
        except GLib.Error:
            pass

    def _on_key(self, _window, event):
        from gi.repository import Gdk

        if event.keyval == Gdk.KEY_Escape:
            self.destroy()

            return True

        return False

    def _finish(self, *_):
        self._asked += 1  # whatever is still on its way has nowhere to go
        if self._on_close:
            self._on_close()
