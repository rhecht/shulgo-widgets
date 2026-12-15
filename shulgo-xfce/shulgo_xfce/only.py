"""One ShulGo at a time, for each person.

A lock on a file rather than a D-Bus name: it needs no session bus, it works the same on every desktop, and the kernel
lets go of it however the program ends, so a crash never leaves ShulGo unable to start.
"""

import fcntl
import os
import signal

from . import config


def _path():
    return os.path.join(os.path.dirname(config.cache_path()), 'shulgo-xfce.lock')


class Only:
    def __init__(self, path=None):
        path = path or _path()
        self.first = True
        self._file = None
        try:
            os.makedirs(os.path.dirname(path), exist_ok=True)
            self._file = open(path, 'a+', encoding='ascii')
            fcntl.flock(self._file, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            self.first = False

            return
        except OSError:
            # Nowhere to write, or a home directory that can't lock. Two icons is better than none.
            return
        self._file.seek(0)
        self._file.truncate()
        self._file.write(str(os.getpid()))
        self._file.flush()

    def ask_to_show(self):
        """Tell the copy that has the lock to open its window. Only ever the process that wrote the file."""
        try:
            self._file.seek(0)
            os.kill(int(self._file.read().strip()), signal.SIGUSR1)
        except (OSError, ValueError):
            pass
