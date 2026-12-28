"""Audit host listeners, local Docker port bindings, and Tailscale recovery state."""
import argparse
import datetime as dt
import ipaddress
import json
from pathlib import Path
import re
import subprocess
import sys
import tomllib

SSH_POLICY = "/etc/ssh/sshd_config.d/00-linux-setup.conf"
DOCKER = ("sudo", "docker", "--host", "unix:///var/run/docker.sock")


def output(*args):
    return subprocess.check_output(args, text=True, timeout=30)


def port_policy(config):
    with open(config, "rb") as stream:
        values = tomllib.load(stream).get("server", {}).get("exposure", {}).get("allowed_ports", [])
    if not isinstance(values, list):
        raise ValueError("Expected an array for server.exposure.allowed_ports.")
    allowed = set()
    for entry in values:
        if not isinstance(entry, str) or not re.fullmatch(r"(tcp|udp)/[0-9]{1,5}", entry):
            raise ValueError("Expected entries like tcp/443 or udp/443.")
        proto, port = entry.split("/")
        if not 1 <= int(port) <= 65535 or (proto == "tcp" and int(port) == 22):
            raise ValueError("Ports must be in 1–65535. TCP 22 is reserved for private SSH.")
        allowed.add((proto, int(port)))
    return allowed


def address(value):
    return ipaddress.ip_address(value.strip("[]").split("%", 1)[0])


def is_private_binding(host, tailscale_ips):
    try:
        addr = address(host)
    except ValueError:
        return False  # Includes wildcard bindings.
    if isinstance(addr, ipaddress.IPv6Address) and addr.ipv4_mapped:
        addr = addr.ipv4_mapped
    return addr.is_loopback or addr in tailscale_ips


def host_listeners(raw):
    for line in raw.splitlines():
        # ss -H -lntu -n gives protocol, state, queues, local and peer address.
        fields = line.split()
        host, port = fields[4].rsplit(":", 1)
        yield fields[0], host, int(port)


def docker_listeners(raw, container):
    for key, bindings in (json.loads(raw) or {}).items():
        _, proto = key.split("/")
        for binding in bindings or []:
            yield proto, binding["HostIp"], int(binding["HostPort"]), container


def exposure(config, private_ssh, docker, strict):
    allowed = port_policy(config)
    try:
        tailscale_ips = {address(line) for line in output("tailscale", "ip").splitlines()}
    except (OSError, subprocess.SubprocessError, ValueError):
        print("Tailscale addresses could not be verified. Treating bindings conservatively.")
        tailscale_ips = set()
    unexpected = set()
    listeners = [(proto, host, port, "host")
                 for proto, host, port in host_listeners(output("sudo", "ss", "-H", "-lntu"))]
    if docker:
        for container in output(*DOCKER, "ps", "-q").splitlines():
            bindings = output(*DOCKER, "inspect", "--type", "container", "--format",
                              "{{json .NetworkSettings.Ports}}", container)
            listeners.extend(docker_listeners(bindings, container))
        if output(*DOCKER, "info", "--format", "{{.Swarm.LocalNodeState}}").strip() == "active":
            print("Docker Swarm detected. Review ingress routing and published service ports separately.")
    for proto, host, port, source in listeners:
        if is_private_binding(host, tailscale_ips):
            continue
        if source == "host" and private_ssh and (proto, port) == ("tcp", 22):
            continue
        if (proto, port) not in allowed:
            unexpected.add((proto, host, port, source))
    for proto, host, port, source in sorted(unexpected):
        print(f"Review unexpected {proto}/{port} on {host or '*'} ({source}).")
    if not unexpected:
        print("No unexpected host listeners or inspected Docker port mappings.")
    return int(strict and bool(unexpected))


def recovery_findings(status, pinned, now):
    findings = []
    node = status.get("Self") or {}
    backend = status.get("BackendState")
    if backend != "Running" or node.get("Online") is False:
        findings.append(f"Tailscale is not online (backend {backend or 'unknown'}).")
    if node.get("Expired"):
        findings.append("The Tailscale device key expired.")
    elif node.get("KeyExpiry") and not node["KeyExpiry"].startswith("0001-01-01"):
        expiry = dt.datetime.fromisoformat(node["KeyExpiry"].replace("Z", "+00:00"))
        if expiry <= now + dt.timedelta(days=7):
            findings.append(f"Tailscale device key expiry: {expiry.isoformat()}.")
    current = {
        str(addr) for item in (status.get("TailscaleIPs") or node.get("TailscaleIPs") or [])
        if (addr := address(item)).version == 4
    }
    if not pinned or current != {pinned}:
        findings.append(f"SSH policy pins {pinned or 'no address'}. "
                        f"Tailscale IPv4: {', '.join(sorted(current)) or 'unavailable'}.")
    return findings


def recovery():
    status = json.loads(output("tailscale", "status", "--json"))
    try:
        policy = output("sudo", "cat", SSH_POLICY)
    except subprocess.CalledProcessError:
        policy = ""
    match = re.search(r"^Match LocalAddress \*,!([\d.]+)$", policy, re.M | re.I)
    findings = recovery_findings(status, match[1] if match else None, dt.datetime.now(dt.timezone.utc))
    for finding in findings:
        print(finding)
    if not findings:
        print("Tailscale is online and matches the managed SSH address.")
    if subprocess.run(["systemctl", "is-active", "--quiet", "linux-setup-ssh-rollback.timer",
                       "linux-setup-ssh-rollback.service"], check=False).returncode == 0:
        print("SSH recovery is armed. Keep the existing session and console available.")
    if findings:
        print("Use the provider or physical console to inspect Tailscale and recover SSH.")
    return int(bool(findings))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("command", choices=["exposure", "recovery"])
    parser.add_argument("--config", type=Path)
    parser.add_argument("--private-ssh", action="store_true")
    parser.add_argument("--docker", action="store_true")
    parser.add_argument("--strict", action="store_true")
    args = parser.parse_args()
    if args.command == "recovery":
        return recovery()
    return exposure(args.config, args.private_ssh, args.docker, args.strict)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, IndexError, KeyError, subprocess.SubprocessError) as error:
        sys.exit(f"Cannot complete server network audit: {error}")
