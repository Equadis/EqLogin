"""python tests/test_dll.py  (after tools\\build-dll.cmd). Test keys only."""
import os
import shutil
import subprocess
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


class KeyDll(unittest.TestCase):
    def setUp(self):
        self.game = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.game, True)
        self.host = shutil.copy(os.path.join(ROOT, "build", "dll_host.exe"), self.game)
        self.dll = shutil.copy(os.path.join(ROOT, "dist", "EqLogin.dll"), self.game)
        self.file = os.path.join(self.game, "CustomData", "EqLoginKey.txt")

    def run_game(self, variable=None, cwd=None):
        env = {k: v for k, v in os.environ.items() if k.upper() != "WOW_ENCRYPTION_KEY"}
        if variable:
            env["WOW_ENCRYPTION_KEY"] = variable
        return subprocess.check_output([self.host, self.dll], env=env, cwd=cwd, text=True).strip()

    def stored(self):
        with open(self.file, encoding="ascii") as f:
            return f.read()

    def test_first_run_makes_a_key_and_later_runs_reuse_it(self):
        first = self.run_game()
        self.assertRegex(first, "^[0-9a-f]{64}$")
        self.assertEqual(self.stored(), first)
        self.assertEqual(self.run_game(cwd=tempfile.gettempdir()), first)

    def test_a_players_own_variable_seeds_the_file_then_the_file_wins(self):
        self.assertEqual(self.run_game("test-key-own"), "test-key-own")
        self.assertEqual(self.run_game(), "test-key-own")
        self.assertEqual(self.run_game("test-key-other"), "test-key-own")

    def test_two_computers_differ(self):
        first = self.run_game()
        os.remove(self.file)
        self.assertNotEqual(self.run_game(), first)

    def test_an_empty_file_is_left_alone(self):
        os.makedirs(os.path.dirname(self.file))
        open(self.file, "w").close()
        self.assertEqual(self.run_game(), "")
        self.assertEqual(self.stored(), "")


if __name__ == "__main__":
    unittest.main()
