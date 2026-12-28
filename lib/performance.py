"""Read-only hardware inventory and conservative Ubuntu Server tuning."""
import argparse
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile
import time
import tomllib

MIB = 1024**2
GIB = 1024**3
MARK = "# managed by linux-setup"
CONFIG = Path(__file__).resolve().parents[1] / "machine.toml"


def output(*args):
    if not shutil.which(args[0]):
        return ""
    return subprocess.run(args, text=True, capture_output=True, timeout=15).stdout.strip()


def read(path):
    try:
        return Path(path).read_text().strip()
    except OSError:
        return ""


def settings(path):
    with open(path, "rb") as stream:
        server = tomllib.load(stream).get("server", {})
    result = {}
    groups = {
        "storage": {"trim": "auto", "disk_health": "auto"},
        "memory": {"zram": "auto", "zram_percent": 50, "zram_max_gb": 4},
        "network": {"congestion_control": "system"},
        "logging": {"journal_max_size": "auto", "retention_days": 30, "docker_logs": False},
        "maintenance": {"clean_package_cache": True},
        "monitoring": {"disk_warning_percent": 80, "disk_critical_percent": 90},
    }
    for section, defaults in groups.items():
        overrides = server.get(section, {})
        for key, default in defaults.items():
            value = overrides.get(key, default)
            if key in ("trim", "disk_health", "zram"):
                valid = value == "auto" or type(value) is bool
            elif key == "congestion_control":
                valid = value in ("system", "bbr")
            elif key == "journal_max_size":
                valid = value == "auto" or type(value) is int and 16 <= value <= 65536
            elif type(default) is bool:
                valid = type(value) is bool
            else:
                valid = type(value) is int and 1 <= value <= 3650
            if not valid:
                raise ValueError(f"Invalid server.{section}.{key}")
            result[key] = value
    if not result["disk_warning_percent"] < result["disk_critical_percent"] <= 100:
        raise ValueError("Expected warning < critical <= 100")
    if result["zram_percent"] > 100 or result["zram_max_gb"] > 64:
        raise ValueError("ZRAM may use up to 100% of RAM with a 64 GiB limit")
    return result


def hardware():
    devices = json.loads(output("lsblk", "-bJ", "-o",
                                "NAME,TYPE,SIZE,FSTYPE,DISC-MAX,MOUNTPOINTS,ROTA"))["blockdevices"]
    def flatten(rows):
        for row in rows:
            yield row
            yield from flatten(row.get("children", []))

    rows = list(flatten(devices))
    disks = [r for r in rows if r["type"] == "disk" and not r["name"].startswith("zram")]
    trim = any(r["fstype"] in {"ext4", "xfs", "btrfs", "f2fs"} and
               any(r["mountpoints"] or []) and int(r["disc-max"] or 0) > 0 for r in rows)
    ram = int(read("/proc/meminfo").splitlines()[0].split()[1]) // 1024
    virt = output("systemd-detect-virt") or "unknown"
    return dict(disks=disks, trim=trim, ram=ram, virt=virt,
                zswap=read("/sys/module/zswap/parameters/enabled") in {"Y", "1"},
                zram=any(Path("/sys/block").glob("zram*")),
                journal_disk=shutil.disk_usage("/var/log").total,
                bbr="bbr" in read("/proc/sys/net/ipv4/tcp_available_congestion_control").split())


def capacity(cfg):
    worst = 0
    mounts = output("findmnt", "-lnJ", "-t", "ext4,xfs,btrfs,zfs,f2fs,ext3", "-o", "TARGET,FSTYPE")
    rows = json.loads(mounts)["filesystems"] if mounts else []
    if not any(row["target"] == "/" for row in rows):
        rows.append({"target": "/", "fstype": output("findmnt", "-no", "FSTYPE", "/")})
    for row in rows:
        path = row["target"]
        usage = shutil.disk_usage(path)
        pct = 100 * usage.used / max(1, usage.used + usage.free)
        level = int(pct >= cfg["disk_warning_percent"]) + int(pct >= cfg["disk_critical_percent"])
        worst = max(worst, level)
        print(f"{['OK', 'WARNING', 'CRITICAL'][level]} {path} ({row['fstype']}) "
              f"{pct:.1f}% used, {usage.free/GIB:.1f} GiB available")
    return worst


def storage(cfg, hw, privileged):
    for disk in hw["disks"]:
        kind = "rotational" if disk["rota"] else "non-rotational"
        print(f"{disk['name']} {disk['size']/GIB:.1f} GiB {kind}")
    print("Mounted discard support:", hw["trim"], " fstrim.timer:",
          output("systemctl", "is-active", "fstrim.timer") or "unknown")
    print("SMART monitoring:", output("systemctl", "is-active", "smartd.service") or "unknown")
    status = capacity(cfg)
    if privileged:
        for tool in ("pvs", "vgs", "lvs"):
            if shutil.which(tool):
                subprocess.run(["sudo", tool, "--readonly"], check=True)
        if hw["virt"] == "none" and shutil.which("smartctl"):
            for disk in hw["disks"]:
                subprocess.run(["sudo", "smartctl", "-H", "/dev/" + disk["name"]], check=True)
    else:
        print("Use storage check --privileged for LVM and disk health where tools are installed.")
    return status


def performance(hw):
    print(f"Virtualization: {hw['virt']}   RAM: {hw['ram']} MiB   ZRAM: {hw['zram']}   zswap: {hw['zswap']}")
    print(output("swapon", "--show") or "No active swap")
    for disk in hw["disks"]:
        print(disk["name"], "I/O scheduler:", read(f"/sys/block/{disk['name']}/queue/scheduler"))
    print("TCP congestion control:", read("/proc/sys/net/ipv4/tcp_congestion_control"))
    print("Available:", read("/proc/sys/net/ipv4/tcp_available_congestion_control"))
    print(output("journalctl", "--disk-usage"))
    print("Clock synchronized:", output("timedatectl", "show", "-p", "NTPSynchronized", "--value") or "unknown")


def journal_limit(size):
    return 250 if size < 25*GIB else 500 if size < 100*GIB else 1024 if size < 500*GIB else 2048


def benchmark(directory):
    if shutil.disk_usage(directory).free < GIB:
        raise ValueError("Need at least 1 GiB free for benchmark")
    chunk = os.urandom(MIB)
    with tempfile.TemporaryFile(dir=directory) as stream:
        start = time.monotonic()
        for _ in range(64):
            stream.write(chunk)
        stream.flush()
        os.fsync(stream.fileno())
        print(f"64 MiB sequential write including fsync: {64/(time.monotonic()-start):.1f} MiB/s")


def tuning(cfg, hw, enable_zram=False, enable_bbr=False):
    """Build the same action list for preview and installation."""
    files, packages, units, notes = {}, [], [], []
    limit = cfg["journal_max_size"]
    if limit == "auto":
        limit = journal_limit(hw["journal_disk"])
    files["/etc/systemd/journald.conf.d/90-linux-setup.conf"] = (
        f"{MARK}\n[Journal]\nSystemMaxUse={limit}M\nRuntimeMaxUse={min(limit, 128)}M\n"
        f"MaxRetentionSec={cfg['retention_days']}day\nCompress=yes\n")
    if cfg["clean_package_cache"]:
        files["/etc/apt/apt.conf.d/90-linux-setup-cache"] = (
            '// managed by linux-setup\nAPT::Periodic::AutocleanInterval "7";\n')
    if cfg["trim"] and hw["trim"]:
        units.append("fstrim.timer")
    if cfg["disk_health"] and hw["virt"] == "none" and hw["disks"]:
        packages.append("smartmontools")
        units.append("smartmontools.service")
    if enable_zram or cfg["zram"] is True:
        if hw["zram"] or hw["zswap"]:
            notes.append("Keeping existing ZRAM/zswap. No second compression layer.")
        else:
            packages.append("systemd-zram-generator")
            files["/etc/systemd/zram-generator.conf.d/90-linux-setup.conf"] = (
                f"{MARK}\n[zram0]\nzram-size = min(ram * {cfg['zram_percent']} / 100, "
                f"{cfg['zram_max_gb'] * 1024})\nswap-priority = 100\n")
            notes.append("ZRAM takes effect on next boot. Existing swap stays in place.")
    elif cfg["zram"] == "auto" and hw["ram"] <= 8192 and not (hw["zram"] or hw["zswap"]):
        notes.append("Small server. Consider optimize --zram for compressed swap.")
    if enable_bbr or cfg["congestion_control"] == "bbr":
        if hw["bbr"]:
            files["/etc/sysctl.d/90-linux-setup-bbr.conf"] = (
                f"{MARK}\nnet.ipv4.tcp_congestion_control = bbr\n")
            notes.append("BBR selected for the next boot.")
        else:
            notes.append("BBR unavailable in the running kernel. Keeping current TCP settings.")
    return files, packages, units, notes


def docker_config(raw):
    config = json.loads(raw)
    if not isinstance(config, dict):
        raise ValueError("Expected an object in Docker daemon.json")
    if config.get("log-driver", "local") not in ("json-file", "local"):
        raise ValueError("Custom Docker logging driver present. Review manually.")
    options = config.setdefault("log-opts", {})
    if not isinstance(options, dict) or set(options) - {"max-size", "max-file", "compress"}:
        raise ValueError("Custom Docker logging options present. Review manually.")
    config["log-driver"] = "local"
    options.update({"max-size": "10m", "max-file": "3"})
    return json.dumps(config, indent=2) + "\n"


def install_file(name, content, docker=False):
    path = Path(name)
    if path.is_symlink():
        raise ValueError(f"Refusing symlink {name}")
    if path.exists():
        if not docker:
            old = path.read_text()
            if old == content:
                return False
            if not old.startswith((MARK + "\n", "// managed by linux-setup\n")):
                raise ValueError(f"Refusing to overwrite unmanaged {name}")
        backup = f"/var/backups/linux-setup/{time.time_ns()}{name}"
        subprocess.run(["sudo", "install", "-Dm600", name, backup], check=True)
        print("Saved previous settings in", backup)
    mode = "0600" if docker else "0644"
    subprocess.run(["sudo", "install", "-Dm", mode, "/dev/stdin", name],
                   input=content, text=True, check=True)
    return True


def optimize(cfg, hw, args):
    files, packages, units, notes = tuning(cfg, hw, args.zram, args.bbr)
    docker = args.docker_logs or cfg["docker_logs"]
    print("Preserve filesystem, partitions, mounts, existing swap and I/O schedulers.")
    for note in notes:
        print(note)
    for name, content in files.items():
        print(name, *content.splitlines()[1:], sep="  ")
    if packages:
        print("Install:", *packages)
    if units:
        print("Enable:", *units)
    if docker:
        print("Docker local logs, 3 × 10 MiB per new container after next daemon restart.")
    if args.dry_run:
        print("Preview only. No changes.")
        return
    osinfo = platform.freedesktop_os_release()
    if osinfo["ID"] != "ubuntu" or osinfo.get("VERSION_ID") not in ("24.04", "26.04"):
        raise ValueError("Changes require Ubuntu Server 24.04 or 26.04 LTS")
    if os.geteuid() == 0:
        raise ValueError("Run as a normal sudo user")
    if output("systemd-detect-virt", "--container") != "none":
        raise ValueError("Host tuning requires a physical machine or VM")
    daemon = "/etc/docker/daemon.json"
    if "/etc/systemd/zram-generator.conf.d/90-linux-setup.conf" in files:
        for directory in ("/etc/systemd", "/usr/lib/systemd", "/run/systemd"):
            existing = Path(directory).glob("zram-generator.conf.d/*.conf")
            if (Path(directory) / "zram-generator.conf").exists() or any(
                    path.name != "90-linux-setup.conf" for path in existing):
                raise ValueError("Existing ZRAM policy detected. Review before enabling ZRAM.")
    if docker:
        if not shutil.which("dockerd"):
            raise ValueError("Install Docker Engine before selecting --docker-logs")
        raw = "{}"
        if subprocess.run(["sudo", "test", "-f", daemon]).returncode == 0:
            raw = subprocess.check_output(["sudo", "cat", daemon], text=True)
        content = docker_config(raw)
        subprocess.run(["sudo", "dockerd", "--validate", "--config-file=/dev/stdin"],
                       input=content, text=True, check=True)
        if content != raw:
            install_file(daemon, content, docker=True)
    if packages:
        subprocess.run(["sudo", "apt-get", "install", "-y", *packages], check=True)
    if "smartmontools.service" in units:
        # Some releases ship smartd as the primary unit and an alias cannot be enabled.
        for candidate in ("smartmontools.service", "smartd.service"):
            primary = output("systemctl", "show", candidate, "-p", "Id", "--value")
            if primary in ("smartmontools.service", "smartd.service") and output(
                    "systemctl", "show", candidate, "-p", "LoadState", "--value") == "loaded":
                units[units.index("smartmontools.service")] = primary
                break
    journal_changed = False
    for name, content in files.items():
        if install_file(name, content) and "journald.conf.d" in name:
            journal_changed = True
    if journal_changed:
        subprocess.run(["sudo", "systemctl", "restart", "systemd-journald.service"], check=True)
    if units:
        subprocess.run(["sudo", "systemctl", "enable", "--now", *units], check=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--config", type=Path, default=CONFIG)
    commands = parser.add_subparsers(dest="command", required=True)
    storage_cmd = commands.add_parser("storage")
    storage_cmd.add_argument("action", choices=["check"])
    storage_cmd.add_argument("--privileged", action="store_true")
    commands.add_parser("performance").add_argument("action", choices=["check"])
    bench = commands.add_parser("benchmark")
    bench.add_argument("--directory", type=Path, default=Path.cwd())
    opt = commands.add_parser("optimize")
    for option in ("dry-run", "zram", "bbr", "docker-logs"):
        opt.add_argument("--" + option, action="store_true")
    args = parser.parse_args()
    if args.command == "benchmark":
        return benchmark(args.directory)
    cfg = settings(args.config)
    hw = hardware()
    if args.command == "storage":
        return storage(cfg, hw, args.privileged)
    if args.command == "performance":
        return performance(hw)
    return optimize(cfg, hw, args)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        sys.exit(f"linux-setup: {error}")
