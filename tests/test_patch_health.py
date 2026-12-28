import datetime as dt
import importlib.util
import pathlib
import subprocess
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location(
    "patch_health", pathlib.Path(__file__).resolve().parents[1] / "lib/modules/patch-health.py"
)
health = importlib.util.module_from_spec(spec)
spec.loader.exec_module(health)


class PatchHealthTests(unittest.TestCase):
    def test_midnight_grace_period(self):
        day = dt.date(2026, 12, 25)
        self.assertEqual(health.maintenance_date(dt.datetime.combine(day, dt.time(1, 59))),
                         day - dt.timedelta(days=1))
        self.assertEqual(health.maintenance_date(dt.datetime.combine(day, dt.time(2))), day)

    def test_requires_fresh_upgrade_and_index(self):
        expected = dt.date(2026, 12, 25)
        current = dt.datetime(2026, 12, 25, 0, 3)
        prior_evening = dt.datetime(2026, 12, 24, 23, 45)
        stale = prior_evening - dt.timedelta(days=1)
        self.assertTrue(health.patch_current(current, prior_evening, expected))
        self.assertFalse(health.patch_current(prior_evening, prior_evening, expected))
        self.assertFalse(health.patch_current(None, prior_evening, expected))
        self.assertFalse(health.patch_current(current, stale, expected))
        self.assertFalse(health.patch_current(current, None, expected))

    def test_token_hidden_from_command_and_failure_path_selected(self):
        url = "https://hc-ping.com/00000000-0000-0000-0000-000000000000"
        with patch.object(health.subprocess, "run", return_value=subprocess.CompletedProcess([], 0)) as run:
            self.assertEqual(health.ping(url, False), 0)
            args, kwargs = run.call_args
            self.assertNotIn(url, str(args))
            self.assertIn(url + "/fail", kwargs["input"])
            self.assertEqual(health.ping(url, True), 0)
            self.assertNotIn("/fail", run.call_args.kwargs["input"])
            with self.assertRaises(ValueError):
                health.ping(url + '"\nurl = "https://example.org/', False)


if __name__ == "__main__":
    unittest.main()
