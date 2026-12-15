import os
import signal
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))

from shulgo_xfce.only import Only  # noqa: E402


class OneAtATime(unittest.TestCase):
    def setUp(self):
        self.path = os.path.join(tempfile.mkdtemp(), 'a', 'lock')

    def other(self, code):
        return subprocess.run([sys.executable, '-c', 'from shulgo_xfce.only import Only\no = Only(%r)\n%s' % (
            self.path, code)], cwd=os.path.dirname(HERE), stdout=subprocess.PIPE, check=True).stdout.decode().strip()

    def test_the_second_one_is_not_first_and_can_ask_the_first_to_show(self):
        asked = []
        before = signal.signal(signal.SIGUSR1, lambda *_: asked.append(True))
        try:
            first = Only(self.path)
            self.assertTrue(first.first)
            self.assertEqual('False', self.other('print(o.first); o.ask_to_show()'))
            self.assertEqual([True], asked)
        finally:
            signal.signal(signal.SIGUSR1, before)

    def test_it_is_free_again_once_the_first_has_gone_however_it_went(self):
        self.assertEqual('True', self.other('print(o.first, flush=True)'))
        self.assertTrue(Only(self.path).first)

    def test_a_place_it_cannot_write_does_not_stop_shulgo_from_starting(self):
        self.assertTrue(Only('/dev/null/no/lock').first)


if __name__ == '__main__':
    unittest.main()
