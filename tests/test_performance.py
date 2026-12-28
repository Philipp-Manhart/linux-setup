import argparse
import contextlib
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from lib import performance as p


class Tuning(unittest.TestCase):
    def setUp(self):
        self.cfg = p.settings(p.CONFIG)
        self.vm = dict(virt="kvm", disks=[{}], trim=False, zswap=False, zram=False,
                       ram=2048, journal_disk=20*p.GIB, bbr=False)
        self.args = argparse.Namespace(zram=False, docker_logs=False, bbr=False, dry_run=True)

    def test_vps(self):
        files, packages, units, notes = p.tuning(self.cfg, self.vm)
        self.assertFalse(packages or units)
        self.assertIn("--zram", str(notes))
        self.assertIn("250M", str(files))
        self.assertNotIn("zram0", str(files))
        self.assertNotIn("fstab", str(files))

    def test_physical(self):
        hw = dict(self.vm, virt="none", trim=True, ram=32000, journal_disk=700*p.GIB)
        files, packages, units, notes = p.tuning(self.cfg, hw)
        self.assertIn("smartmontools", packages)
        self.assertIn("fstrim.timer", units)
        self.assertIn("2048M", str(files))
        self.assertFalse(notes)

    def test_opt_ins(self):
        hw = dict(self.vm, bbr=True)
        files, packages, _, _ = p.tuning(self.cfg, hw, True, True)
        self.assertIn("min(ram * 50 / 100, 4096)", str(files))
        self.assertIn("systemd-zram-generator", packages)
        self.assertIn("congestion_control = bbr", str(files))
        for flag in ("zswap", "zram"):
            files, packages, _, _ = p.tuning(self.cfg, {**self.vm, flag: True}, True, True)
            self.assertFalse(packages)
            self.assertNotIn("zram0", str(files))
            self.assertNotIn("bbr", str(files))

    def test_no_writes_in_preview(self):
        with patch.object(p.subprocess, "run") as run, contextlib.redirect_stdout(io.StringIO()):
            p.optimize(self.cfg, dict(self.vm, virt="none", trim=True), self.args)
            run.assert_not_called()

    def test_docker(self):
        raw = p.docker_config('{"live-restore": true, "log-driver": "json-file"}')
        self.assertTrue(json.loads(raw)["live-restore"])
        self.assertEqual(json.loads(raw)["log-opts"]["max-file"], "3")
        self.assertEqual(p.docker_config(raw), raw)
        for bad in ('{"log-driver":"syslog"}', '{"log-opts":{"tag":"custom"}}', '[]'):
            with self.assertRaises(ValueError):
                p.docker_config(bad)

    def test_thresholds(self):
        with tempfile.TemporaryDirectory() as d:
            config = Path(d) / "settings.toml"
            config.write_text("[server.monitoring]\ndisk_warning_percent=91\n")
            with self.assertRaises(ValueError):
                p.settings(config)

    def test_existing_files(self):
        with tempfile.TemporaryDirectory() as d, patch.object(p.subprocess, "run") as run:
            name = Path(d) / "existing"
            name.write_text("custom")
            with self.assertRaises(ValueError):
                p.install_file(str(name), "different")
            self.assertFalse(p.install_file(str(name), "custom"))
            run.assert_not_called()

    def test_benchmark(self):
        with tempfile.TemporaryDirectory() as d:
            with patch.object(p.shutil, "disk_usage", return_value=argparse.Namespace(free=100)):
                with self.assertRaises(ValueError):
                    p.benchmark(d)
            with patch.object(p.shutil, "disk_usage", return_value=argparse.Namespace(free=p.GIB)):
                with contextlib.redirect_stdout(io.StringIO()):
                    p.benchmark(d)
            self.assertEqual(list(Path(d).iterdir()), [])


if __name__ == "__main__":
    unittest.main()
