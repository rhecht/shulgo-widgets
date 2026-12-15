# -*- coding: utf-8 -*-
u"""Find a minyan: today, tomorrow, or a day on the calendar, on PyGTK 2.12.

The same window as the Xfce widget's find_window.py, rebuilt on what 2007 had. Which days can be
picked and what each is called live in fmt.py, where they are tested; here is layout and callbacks.

One difference, on purpose: there is no "every tefillah" here. A whole day in Brooklyn is hundreds
of minyanim, and simplejson without its C half takes the better part of a minute over that on a
Pentium II. One tefillah at a time is a third of it, and is what somebody is asking anyway.
"""

from __future__ import division, with_statement

import threading

import gobject
import gtk
import pango

from . import config
from .fmt import (
    add_days, can_pick, day_label, escape_markup, maps_uri, miles, minyan_destination, minyan_note,
    minyan_time, minyan_where, nothing_on, planned_rows, tefillah_label, today_iso, travel,
)
from .windows import _Window

TEFILLOS = ((u'shacharis', u'Shacharis'), (u'mincha', u'Mincha'), (u'maariv', u'Maariv'))


class FindWindow(_Window):
    def __init__(self, tray, day=u'today'):
        _Window.__init__(self, tray, u'Find a minyan')
        self._asked = 0       # which asking is the latest; an answer to an earlier one is dropped
        self._shown = []
        self._setting = False  # the calendar is being moved by us, not by a person
        self.window.set_default_size(820, 400)

        across = gtk.HBox(False, 12)
        self.window.add(across)
        across.pack_start(self._choices(), False, False, 0)
        across.pack_start(self._results(), True, True, 0)

        self.pick(add_days(today_iso(), day == u'tomorrow' and 1 or 0))

    # ---- the two halves --------------------------------------------------------------------

    def _choices(self):
        column = gtk.VBox(False, 8)

        quick = gtk.HBox(True, 6)
        for label, days in ((u'Today', 0), (u'Tomorrow', 1)):
            button = gtk.Button(label)
            button.connect('clicked', self._on_quick, days)
            quick.pack_start(button)
        column.pack_start(quick, False, False, 0)

        self.calendar = gtk.Calendar()
        self.calendar.connect('day-selected', self._on_calendar)
        # Turning the page keeps the day's number and says nothing about the day having changed.
        self.calendar.connect('month-changed', self._on_calendar)
        column.pack_start(self.calendar, False, False, 0)

        self.tefillah = self._choice(TEFILLOS, self.tray.settings.get(u'tefillah', u'shacharis'))
        self.tefillah.connect('changed', self._on_tefillah)
        column.pack_start(self.tefillah, False, False, 0)

        return column

    def _results(self):
        column = gtk.VBox(False, 8)

        self.heading = gtk.Label()
        self.heading.set_alignment(0.0, 0.5)
        column.pack_start(self.heading, False, False, 0)

        # time, where, how far, note
        self.store = gtk.ListStore(str, str, str, str)
        self.list = gtk.TreeView(self.store)
        titles = (u'Time', u'Where', u'How far', u'Note')
        for i in range(len(titles)):
            cell = gtk.CellRendererText()
            view = gtk.TreeViewColumn(titles[i], cell, text=i)
            view.set_resizable(True)
            if i == 1:
                view.set_expand(True)
                view.set_min_width(170)
                cell.set_property('ellipsize', pango.ELLIPSIZE_END)
            self.list.append_column(view)
        self.list.get_selection().connect('changed', self._on_selected)
        self.list.connect('row-activated', self._on_shul)

        scroller = gtk.ScrolledWindow()
        scroller.set_policy(gtk.POLICY_AUTOMATIC, gtk.POLICY_AUTOMATIC)
        scroller.set_shadow_type(gtk.SHADOW_IN)
        scroller.add(self.list)
        column.pack_start(scroller, True, True, 0)

        buttons = gtk.HBox(False, 8)
        self.directions = gtk.Button(u'Directions')
        self.directions.connect('clicked', self._on_directions)
        self.shul = gtk.Button(u'This shul')
        self.shul.connect('clicked', self._on_shul)
        close = gtk.Button(u'Close')
        close.connect('clicked', self._on_close)
        for button in (close, self.shul, self.directions):
            buttons.pack_end(button, False, False, 0)
        column.pack_start(buttons, False, False, 0)
        self._on_selected()

        return column

    # ---- picking a day ---------------------------------------------------------------------

    def pick(self, day):
        u"""Show this day: move the calendar to it, and ask."""
        self.day = day
        year, month, date = [int(p) for p in day.split(u'-')]
        self._setting = True
        # The 1st first: select_month keeps the day, and there is no 31st of February to keep.
        self.calendar.select_day(1)
        self.calendar.select_month(month - 1, year)
        self.calendar.select_day(date)
        self._setting = False
        self.look()

    def _on_quick(self, button, days):
        self.pick(add_days(today_iso(), days))

    def _on_tefillah(self, *ignored):
        self.look()

    def _on_calendar(self, calendar):
        if self._setting:
            return
        year, month, date = calendar.get_date()
        day = u'%04d-%02d-%02d' % (year, month + 1, date)
        if day != self.day:
            self.day = day
            self.look()

    def look(self):
        u"""Ask ShulGo for the day on show, on a thread of its own."""
        self._asked += 1
        self._fill([])
        today = today_iso()
        if not can_pick(self.day, today):
            # Turning the calendar to another month selects a day in it, so this is ordinary.
            self._say(day_label(self.day, today), u'ShulGo has times from today up to %s.'
                      % day_label(add_days(today, 30), today))

            return
        place = config.saved_place(self.tray.settings)
        if place is None:
            self._say(u'Where are you?', u'Open Settings from the ShulGo icon and choose a place.')

            return
        if not self.tray.api.has_key:
            self._say(u'This computer isn’t linked yet',
                      u'Click the ShulGo icon, then “Link this computer”.')

            return

        self._say(day_label(self.day, today), u'Looking…')
        tefillah = self.tefillah.shulgo_values[max(0, self.tefillah.get_active())]
        worker = threading.Thread(target=self._ask, args=(
            self._asked, place, self.day, tefillah,
            self.tray.settings.get(u'travel-mode', u'drive')))
        worker.setDaemon(True)
        worker.start()

    def _ask(self, number, place, day, tefillah, mode):
        u"""Runs OFF the main loop. Touches no widget, then hands the answer back."""
        answer = self.tray.api.next(place[0], place[1], tefillah=tefillah, mode=mode, date=day)
        gobject.idle_add(self._answer, number, answer, day, tefillah, mode)

    def _answer(self, number, answer, day, tefillah, mode):
        # Another day was picked while this one was on its way, or the window has gone.
        if number != self._asked:
            return False

        today = today_iso()
        label = day_label(day, today)
        if not answer.get(u'ok'):
            self._say(label, answer.get(u'message') or u'ShulGo couldn’t answer.')
        elif (answer.get(u'meta') or {}).get(u'date') != day:
            # An older ShulGo doesn't know &date= and answers with the next hour. Never call that Tuesday.
            self._say(label, u'ShulGo couldn’t look that day up.')
        else:
            rows = planned_rows(answer.get(u'data') or [])
            self._fill(rows, mode)
            if rows:
                self._say(label, u'%s, %d listed' % (tefillah_label(tefillah), len(rows)))
            else:
                self._say(label, nothing_on(day, today, tefillah))

        return False

    # ---- showing it ------------------------------------------------------------------------

    def _say(self, title, detail):
        self.heading.set_markup(u'<b>%s</b>   %s' % (escape_markup(title), escape_markup(detail)))

    def _fill(self, rows, mode=u'drive'):
        self._shown = rows
        self.store.clear()
        for row in rows:
            self.store.append([
                minyan_time(row) or u'',
                minyan_where(row) or u'',
                u' · '.join([x for x in (miles(row.get(u'distance_miles')), travel(row, mode)) if x]),
                u' · '.join([x for x in (row.get(u'nusach'), minyan_note(row)) if x]),
            ])

    def _selected(self):
        where = self.list.get_selection().get_selected()[1]
        if where is None:
            return None

        return self._shown[self.store.get_path(where)[0]]

    def _on_selected(self, *ignored):
        row = self._selected()
        self.directions.set_sensitive(bool(row and minyan_destination(row)))
        self.shul.set_sensitive(bool(row and (row.get(u'shul') or {}).get(u'url')))

    def _on_directions(self, *ignored):
        row = self._selected()
        if row:
            self._open(maps_uri(minyan_destination(row)))

    def _on_shul(self, *ignored):
        row = self._selected()
        if row:
            self._open((row.get(u'shul') or {}).get(u'url'))

    def _open(self, uri):
        from .tray import _open

        if uri:
            _open(uri)

    def _on_close(self, *ignored):
        self.window.destroy()

    def _on_destroy(self, *ignored):
        self._asked += 1  # whatever is still on its way has nowhere to go

        return False
