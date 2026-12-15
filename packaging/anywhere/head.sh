#!/bin/sh
# ShulGo @VERSION@ for any Linux. The program itself follows this script, packed.
#
#   sh @NAME@                 install (or update), and start it
#   sh @NAME@ --uninstall     take it out again (or use "Uninstall ShulGo" in your menu)
#   sh @NAME@ --help          everything else
#
# It goes into your own home folder. Nothing here needs an administrator.
set -eu
room=$(mktemp -d "${TMPDIR:-/tmp}/shulgo.XXXXXX")
trap 'rm -rf "$room"' EXIT INT TERM
tail -n +@LINES@ "$0" | gzip -dc | tar -xf - -C "$room" || { echo 'ShulGo: this file is incomplete. Download it again.' >&2; exit 1; }
sh "$room/setup.sh" "$@"
exit $?
