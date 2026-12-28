import contextlib
import datetime as dt
import importlib.util
import io
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location(
    "server_network", Path(__file__).resolve().parents[1] / "lib/modules/server-network.py"
)
network = importlib.util.module_from_spec(spec)
spec.loader.exec_module(network)


class ServerNetworkTests(unittest.TestCase):
    def test_scoped_bindings(self):
        own = {network.address("100.70.0.3"), network.address("fd7a:115c:a1e0::3")}
        for host in ("127.0.0.53", "::1", "[::ffff:127.0.0.1]", "100.70.0.3", "[fd7a:115c:a1e0::3]"):
            self.assertTrue(network.is_private_binding(host, own))
        for host in ("0.0.0.0", "::", "*", "100.70.0.4", "192.168.1.12"):
            self.assertFalse(network.is_private_binding(host, own))

    def test_hosts_and_docker(self):
        listeners = (
            "tcp LISTEN 0 128 0.0.0.0:22 0.0.0.0:*\n"
            "tcp LISTEN 0 128 [::]:443 [::]:*\n"
            "udp UNCONN 0 0 100.70.0.3:5353 0.0.0.0:*\n"
        )

        def command(*args):
            if args[:2] == ("tailscale", "ip"):
                return "100.70.0.3\n"
            if args[:2] == ("sudo", "ss"):
                return listeners
            if "ps" in args:
                return "service1\n"
            if "inspect" in args:
                return '{"22/tcp":[{"HostIp":"0.0.0.0","HostPort":"22"}],"53/udp":null}'
            if "info" in args:
                return "inactive\n"
            raise AssertionError(args)

        with tempfile.TemporaryDirectory() as path:
            config = Path(path) / "host.toml"
            config.write_text('[server.exposure]\nallowed_ports = ["tcp/443"]\n')
            with patch.object(network, "output", side_effect=command):
                with contextlib.redirect_stdout(io.StringIO()) as stdout:
                    self.assertEqual(network.exposure(config, True, True, True), 1)
                self.assertEqual(stdout.getvalue().strip(), "Review unexpected tcp/22 on 0.0.0.0 (service1).")
                with contextlib.redirect_stdout(io.StringIO()):
                    self.assertEqual(network.exposure(config, True, True, False), 0)
                    self.assertEqual(network.exposure(config, True, False, True), 0)
            config.write_text('[server.exposure]\nallowed_ports = ["tcp/22"]\n')
            with self.assertRaises(ValueError):
                network.port_policy(config)

    def test_recovery_reports_real_pin_and_expiry(self):
        now = dt.datetime(2026, 12, 27, tzinfo=dt.timezone.utc)
        healthy = {"BackendState": "Running", "TailscaleIPs": ["100.70.0.3", "fd7a:115c:a1e0::3"],
                   "Self": {"Online": True, "KeyExpiry": "0001-01-01T00:00:00Z"}}
        self.assertEqual(network.recovery_findings(healthy, "100.70.0.3", now), [])
        changed = network.recovery_findings(healthy, "100.70.0.4", now)
        self.assertIn("100.70.0.3", changed[0])
        unhealthy = {"BackendState": "NeedsLogin", "Self": {"KeyExpiry": "2026-12-29T00:00:00Z"}}
        self.assertEqual(len(network.recovery_findings(unhealthy, None, now)), 3)


if __name__ == "__main__":
    unittest.main()
