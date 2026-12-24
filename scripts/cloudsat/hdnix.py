"""CloudSat hourly workstation lifecycle. Only up and down mutate provider state."""

import argparse
import datetime as dt
import fcntl
import ipaddress
import json
import os
import re
import socket
import subprocess as sp
import sys
import time
from pathlib import Path
from urllib import error, request

USER = "alextserepov"
STATE = Path(os.getenv("XDG_STATE_HOME", Path.home() / ".local/state")) / "hdnix"
FILE = STATE / "server.json"
TOKEN = os.environ.pop("CLOUDSAT_TOKEN", "")
PLAN = os.getenv("CLOUDSAT_PLAN", "cloud-32g")
REGION = os.getenv("CLOUDSAT_REGION", "fra1")
IMAGE = "nixos-26.05"


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def api(path, method="GET", body=None):
    headers = {"Content-Type": "application/json"}
    if path.startswith("/servers"):
        require(TOKEN and TOKEN.isascii() and TOKEN.isprintable(), "Set CLOUDSAT_TOKEN")
        headers["Authorization"] = "Bearer " + TOKEN
    req = request.Request(
        "https://cloudsat.io/api/v1" + path,
        json.dumps(body).encode() if body else None,
        headers,
        method=method,
    )
    try:
        # Never forward a bearer token through redirects.
        with request.build_opener(NoRedirect).open(req, timeout=30) as response:
            return json.load(response)
    except error.HTTPError as exc:
        raise SystemExit(f"CloudSat {method} {path} failed (HTTP {exc.code})") from None


class NoRedirect(request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def servers(payload):
    rows = payload.get("servers") if isinstance(payload, dict) else payload
    require(isinstance(rows, list), "Unexpected server list. Check the console.")
    return rows


def save(state):
    tmp = FILE.with_suffix(".tmp")
    tmp.write_text(json.dumps(state) + "\n")
    tmp.replace(FILE)


def current(state):
    sid = state.get("id", "")
    require(
        re.fullmatch(r"srv_[a-zA-Z0-9]{8}", sid),
        "Creation unresolved. Reconcile server ID in the console before retrying.",
    )
    data = api("/servers/" + sid)
    server = data.get("server", data)
    require(
        server["id"] == sid
        and server["name"] == "hdnix"
        and server["billing_cycle"] == "hourly"
        and all(server[k] == state[k] for k in ("plan", "region", "image")),
        "CloudSat identity mismatch",
    )
    if server.get("ipv4"):
        addr = str(ipaddress.IPv4Address(server["ipv4"]))
        require(state.get("address", addr) == addr, "Address changed. Verify in console.")
        state["address"] = addr
        save(state)
    return server


def reachable(addr):
    if addr:
        try:
            with socket.create_connection((addr, 22), timeout=4) as conn:
                return conn.recv(128).startswith(b"SSH-")
        except OSError:
            pass
    return False


def up():
    if not FILE.exists():
        key = int(os.environ["CLOUDSAT_SSH_KEY_ID"])
        require(key > 0 and TOKEN, "Set CLOUDSAT_TOKEN and a positive CLOUDSAT_SSH_KEY_ID")
        for group, ident in (("plans", PLAN), ("regions", REGION), ("images", IMAGE)):
            item = next((i for i in api("/" + group)[group] if i["id"] == ident), None)
            require(item and item.get("available", True), f"Unavailable {ident}")
            if group == "plans":
                require(
                    (item["vcpu"], item["ram_mb"], item["disk_gb"]) == (12, 32768, 750),
                    "Unexpected plan size",
                )
                rate = float(item["hourly_usd"]) * 1.11
        require(
            all(s["name"] != "hdnix" for s in servers(api("/servers"))),
            "hdnix already exists. Reconcile local state.",
        )
        state = {"plan": PLAN, "region": REGION, "image": IMAGE}
        body = dict(state, hostname="hdnix", nested=True, cycle="hourly", ssh_keys=[key])
        require(input(f"Create {body} at ~${rate:.5f}/h? Type create: ") == "create", "Cancelled")
        # Never retry a charge after an ambiguous response.
        state["rate"] = rate
        save(state)
        created = servers(api("/servers", "POST", body))
        require(len(created) == 1, "Check console before retrying")
        state["id"] = created[0]["id"]
        save(state)
    state = json.loads(FILE.read_text())
    for _ in range(120):
        server = current(state)
        print(server["id"], server["status"], state.get("address", ""), flush=True)
        if server["status"] == "running" and reachable(state.get("address")):
            print("SSH ready. Verify the host fingerprint and prepare /etc/hdnix before deploy.")
            return
        require(server["status"] in ("provisioning", "running"), "Check console")
        time.sleep(5)
    raise SystemExit("SSH timeout. Billing may continue. Re-run up to resume.")


def status(state, server):
    created = dt.datetime.fromisoformat(server["created_at"])
    hours = (dt.datetime.now(dt.UTC) - created).total_seconds() / 3600
    print(
        server["id"],
        state.get("address", "pending"),
        server["status"],
        f"{hours:.2f}h ~${hours * state['rate']:.2f}",
        "SSH:",
        reachable(state.get("address")),
    )


def down(state, server):
    status(state, server)
    sid = state["id"]
    print("Deletion destroys uncommitted work, disks and snapshots. Verify backups first.")
    require(input("Type delete " + sid + " to confirm: ") == "delete " + sid, "Cancelled")
    current(state)
    api("/servers/" + sid, "DELETE")
    for _ in range(60):
        time.sleep(5)
        if all(s["id"] != sid for s in servers(api("/servers"))):
            FILE.unlink()
            print("Deletion verified")
            return
    raise SystemExit("Deletion unverified. Check billing and console. State retained.")


def connect(ssh):
    print("Forwarding 127.0.0.1:5901. Open vnc://localhost:5901. Ctrl-C to disconnect.", flush=True)
    with sp.Popen(
        [
            *ssh[:-1],
            "-o",
            "ExitOnForwardFailure=yes",
            "-N",
            "-L",
            "127.0.0.1:5901:127.0.0.1:5900",
            ssh[-1],
        ]
    ) as proc:
        try:
            if sys.platform == "darwin":
                for _ in range(40):
                    time.sleep(0.25)
                    require(proc.poll() is None, "SSH tunnel failed")
                    try:
                        with socket.create_connection(("127.0.0.1", 5901), timeout=1) as sock:
                            if sock.recv(12).startswith(b"RFB "):
                                sp.run(["/usr/bin/open", "vnc://localhost:5901"], check=False)
                                break
                    except OSError:
                        pass
            raise SystemExit(proc.wait())
        finally:
            if proc.poll() is None:
                proc.terminate()


def deploy(ssh, sid):
    # Only committed host sources. No secrets directory or local working files.
    print(
        "Deploying committed HEAD",
        sp.check_output(["git", "rev-parse", "HEAD"], text=True).strip(),
        flush=True,
    )
    archive = sp.check_output(
        [
            "git",
            "archive",
            "HEAD",
            "flake.nix",
            "flake.lock",
            "home",
            "hosts/hdnix",
            "modules/nixos",
            "scripts/cloudsat",
        ]
    )
    path = (
        sp.check_output(
            ssh
            + [
                f"""
        set -eu
        test "$(cat /etc/hdnix/server-id)" = {sid}
        test "$(uname -m)" = x86_64
        test -f /etc/NIXOS
        test "$(hostname)" = hdnix
        d=$(mktemp -d)
        tar -xf - -C "$d"
        cp /etc/hdnix/hardware-configuration.nix /etc/hdnix/platform.nix "$d/hosts/hdnix/"
        echo "$d"
    """
            ],
            input=archive,
        )
        .decode()
        .strip()
    )
    require(re.fullmatch(r"/tmp/[a-zA-Z0-9.]+", path), "Invalid staging directory")
    sp.run(
        [
            *ssh[:-1],
            "-t",
            ssh[-1],
            f"""
        set -eu
        cd {path}
        sudo nixos-rebuild switch --flake .#hdnix
        test "$(hostname)" = hdnix
        systemctl --user daemon-reload
        systemctl --user start headless-sway.service
        timeout 30 bash -c 'until ss -ltn | grep -Fq "127.0.0.1:5900 "; do sleep 1; done'
        systemctl --user is-active headless-sway.service wayvnc.service
        /run/current-system/sw/bin/hdnix-check
    """,
        ],
        check=True,
    )


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["up", "status", "connect", "deploy", "down"])
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    if args.dry_run:
        print(
            args.action,
            FILE.read_text()
            if FILE.exists()
            else f"hdnix {PLAN} {REGION} {IMAGE} hourly nested=true",
        )
        return
    os.umask(0o077)
    STATE.mkdir(parents=True, exist_ok=True)
    with (STATE / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        if args.action == "up":
            return up()
        require(FILE.exists(), "No local hdnix state")
        state = json.loads(FILE.read_text())
        server = current(state)
        if args.action == "status":
            return status(state, server)
        if args.action == "down":
            return down(state, server)
        require(server["status"] == "running" and server["ipv4"], "Server not ready")
        ssh = [
            "ssh",
            "-o",
            "StrictHostKeyChecking=yes",
            "-o",
            "ForwardAgent=no",
            USER + "@" + state["address"],
        ]
        if args.action == "deploy":
            return deploy(ssh, state["id"])
    connect(ssh)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        raise SystemExit(130)
    except BlockingIOError:
        raise SystemExit("Another hdnix operation is in progress") from None
    except (OSError, ValueError, KeyError, TypeError, sp.CalledProcessError) as exc:
        raise SystemExit(
            f"{type(exc).__name__}. Check settings, state and CloudSat console."
        ) from None
