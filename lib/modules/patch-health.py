# managed by linux-setup
"""Report Ubuntu APT periodic health and optionally ping a monitoring check."""
import datetime as dt
import os
from pathlib import Path
import re
import subprocess
import sys

UPGRADE_STAMP = Path("/var/lib/apt/periodic/upgrade-stamp")
REFRESH_STAMP = Path("/var/lib/apt/periodic/update-stamp")
URL_PATTERN = re.compile(
    r"https://hc-ping\.com/[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}", re.I
)


def stamp_time(path):
    try:
        return dt.datetime.fromtimestamp(path.stat().st_mtime).astimezone()
    except FileNotFoundError:
        return None


def patch_current(upgraded, refreshed, today):
    return bool(upgraded and upgraded.date() >= today and refreshed and
                refreshed.date() >= today - dt.timedelta(days=1))


def maintenance_date(now):
    # Give the scheduled midnight run until 02:00 to finish.
    return (now - dt.timedelta(hours=2)).date()


def valid_url(url):
    return URL_PATTERN.fullmatch(url) is not None


def ping(url, healthy):
    if not valid_url(url):
        raise ValueError("Expected a Healthchecks.io UUID ping URL.")
    endpoint = url if healthy else url + "/fail"
    # Supply the URL on stdin so the token stays out of the process arguments.
    return subprocess.run(
        ["/usr/bin/curl", "--disable", "--fail", "--silent", "--max-time", "10",
         "--retry", "2", "--retry-max-time", "30", "--output", "/dev/null",
         "--config", "-"],
        input=f'url = "{endpoint}"\n', text=True, check=False,
    ).returncode


def main():
    if len(sys.argv) != 2 or sys.argv[1] not in ("report", "heartbeat"):
        raise ValueError("Use report or heartbeat.")
    today = maintenance_date(dt.datetime.now().astimezone())
    upgraded = stamp_time(UPGRADE_STAMP)
    refreshed = stamp_time(REFRESH_STAMP)
    healthy = patch_current(upgraded, refreshed, today)
    print("Last successful scheduled upgrade check:", upgraded or "no APT stamp")
    print("Last successful package index refresh:", refreshed or "no APT stamp")
    if not healthy:
        print(f"No successful maintenance recorded for the window starting {today}.")
    if Path("/run/reboot-required").exists():
        print("Restart required. Packages requesting a restart:")
        packages = Path("/run/reboot-required.pkgs")
        if packages.is_file():
            print(packages.read_text().strip())
    else:
        print("No Ubuntu restart request.")
    if sys.argv[1] == "heartbeat":
        credential = Path(os.environ["CREDENTIALS_DIRECTORY"]) / "ping-url"
        if ping(credential.read_text().strip(), healthy):
            print("Healthchecks.io delivery failed.", file=sys.stderr)
            return 1
        print("Heartbeat delivered:", "success" if healthy else "failure")
    return 0 if healthy else 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, KeyError) as error:
        # Keep credential locations and network tokens out of service logs.
        sys.exit(f"Unable to check patch health ({type(error).__name__}).")
