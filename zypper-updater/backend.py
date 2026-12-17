"""Native Zypper query and interactive update commands for Noctalia."""

import fcntl
import json
from pathlib import Path
import shlex
import subprocess
import sys
from xml.etree import ElementTree


def list_zypper_updates():
    result = subprocess.run(
        ["zypper", "--non-interactive", "--no-cd", "--no-refresh", "--xmlout", "list-updates"],
        check=False,
        stdout=subprocess.PIPE,
    )
    root = ElementTree.fromstring(result.stdout)
    for message in root.findall("./message[@type='error']"):
        print(message.text or "", file=sys.stderr)
    if result.returncode:
        return result.returncode
    status = root.find("update-status")
    if status is None or root.findall("./message[@type='error']"):
        return 1

    packages = [
        [entry.attrib["name"], entry.attrib["edition"], entry.attrib["arch"]]
        for entry in status.findall("./update-list/update[@kind='package']")
    ]
    packages.sort(key=lambda entry: (entry[0].casefold(), entry[2]))
    print(json.dumps(packages, separators=(",", ":")))
    return 0


def run_package_commands(lock_dir, commands, check_target):
    with (Path(lock_dir) / "upgrade.lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return 1

        failed = False
        try:
            for command in commands:
                print(shlex.join(command), flush=True)
                try:
                    failed |= subprocess.run(command, check=False).returncode != 0
                except OSError as error:
                    failed = True
                    print(error, file=sys.stderr)
        except KeyboardInterrupt:
            return 130
        finally:
            recheck = ["noctalia", "msg", "plugin", "shirzu/zypper-updater:service", "all", "check"]
            if check_target:
                recheck.append(check_target)
            subprocess.run(recheck, check=False)

        return int(failed)


def upgrade(lock_dir, zypper_mode, flatpak_mode):
    commands = []
    if zypper_mode in {"dup", "update"}:
        commands.append(["sudo", "zypper", zypper_mode])
    if flatpak_mode == "yes":
        commands.append(["flatpak", "update"])
    return run_package_commands(lock_dir, commands, check_target=None)


def refresh_repositories(lock_dir):
    return run_package_commands(lock_dir, [["sudo", "zypper", "refresh"]], check_target="zypper")


if __name__ == "__main__":
    try:
        if sys.argv[1] == "query":
            sys.exit(list_zypper_updates())
        if sys.argv[1] == "upgrade":
            sys.exit(upgrade(*sys.argv[2:]))
        if sys.argv[1] == "refresh":
            sys.exit(refresh_repositories(*sys.argv[2:]))
    except (OSError, ValueError, KeyError, ElementTree.ParseError) as error:
        print(error, file=sys.stderr)
        sys.exit(1)
