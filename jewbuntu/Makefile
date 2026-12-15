# ShulGo for GNOME — the top-bar widget and the ShulGo window, installed for everybody on the computer.
#
#   make install DESTDIR=/tmp/stage PREFIX=/usr
#
# What packaging/build-linux-widgets.sh stages for the .deb, the .rpm and the Arch package. install.sh beside this is
# the other way in: one person's home directory, no administrator. Nothing is compiled here, and nothing has to be run
# as root afterwards: dpkg's triggers, rpm's and pacman's hooks compile the settings schemas and rebuild the icon cache.
#
# The extension's id and the schemas are the names they have always been, so settings saved by an install.sh copy, or by
# Jewbuntu's own jewbuntu-shulgo package, carry straight over.

PREFIX  ?= /usr
DESTDIR ?=

UUID    = jewbuntu@shulgo.com
SHARE   = $(DESTDIR)$(PREFIX)/share
EXTDIR  = $(SHARE)/gnome-shell/extensions/$(UUID)
LIBDIR  = $(SHARE)/shulgo-gnome
ICONDIR = $(SHARE)/icons/hicolor
CORE    = ../shulgo-core

all:
	@echo "Nothing to build. Run: make install DESTDIR=... PREFIX=/usr"

install:
	install -d $(EXTDIR)/icons $(EXTDIR)/shulgo/core $(EXTDIR)/shulgo/gnome
	install -m 644 $(addprefix extension/$(UUID)/,metadata.json extension.js prefs.js stylesheet.css) $(EXTDIR)/
	install -m 644 extension/$(UUID)/icons/*.svg $(EXTDIR)/icons/
	install -m 644 $(CORE)/*.js $(EXTDIR)/shulgo/core/
	install -m 644 src/shulgo/gnome/*.js $(EXTDIR)/shulgo/gnome/

	install -d $(LIBDIR)/shulgo/core $(LIBDIR)/shulgo/gnome
	install -m 644 app/main.js app/style.css $(LIBDIR)/
	install -m 644 $(CORE)/*.js $(LIBDIR)/shulgo/core/
	install -m 644 src/shulgo/gnome/*.js $(LIBDIR)/shulgo/gnome/

	install -d $(DESTDIR)$(PREFIX)/bin
	printf '#!/bin/sh\nexec gjs -m $(PREFIX)/share/shulgo-gnome/main.js "$$@"\n' > $(DESTDIR)$(PREFIX)/bin/shulgo
	chmod 755 $(DESTDIR)$(PREFIX)/bin/shulgo

	install -d $(SHARE)/glib-2.0/schemas $(SHARE)/applications
	install -m 644 schemas/*.gschema.xml $(SHARE)/glib-2.0/schemas/
	install -m 644 app/com.shulgo.ShulGo.desktop $(SHARE)/applications/

	install -d $(ICONDIR)/scalable/apps $(ICONDIR)/symbolic/apps
	install -m 644 app/com.shulgo.ShulGo.svg $(ICONDIR)/scalable/apps/
	install -m 644 extension/$(UUID)/icons/shulgo-symbolic.svg $(ICONDIR)/symbolic/apps/com.shulgo.ShulGo-symbolic.svg

	install -d $(SHARE)/doc/shulgo-gnome
	install -m 644 README.md $(SHARE)/doc/shulgo-gnome/README.md

.PHONY: all install
