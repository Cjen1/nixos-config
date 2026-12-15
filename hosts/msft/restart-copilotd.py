"""Restart only the expected fleet daemon, leaving its supervisor in charge."""

import base64
import os
from pathlib import Path
import signal
import socket
import subprocess
import sys
import time


def daemon(alias):
    matches = []
    for proc in Path("/proc").glob("[0-9]*"):
        try:
            if proc.stat().st_uid != os.getuid() or proc.joinpath("comm").read_text().strip() != "copilotd":
                continue
            args = (proc / "cmdline").read_bytes().decode().split("\0")
            if alias == "WSL":
                if "--standalone" in args and (proc / "exe").resolve() == (Path.home() / ".local/bin/copilotd").resolve():
                    matches.append(proc)
            elif "--relay" in args and "--environment-name" in args and args[args.index("--environment-name") + 1] == alias:
                matches.append(proc)
        except (FileNotFoundError, ProcessLookupError):
            continue
    if len(matches) > 1:
        sys.exit(f"{alias}: multiple matching daemons; refusing to restart")
    return matches[0] if matches else None


def ready(proc):
    try:
        sockets = set()
        for fd in (proc / "fd").iterdir():
            try:
                sockets.add(os.readlink(fd))
            except FileNotFoundError:
                continue  # A client disconnected while we enumerated descriptors.
        for row in Path("/proc/net/tcp").read_text().splitlines()[1:]:
            fields = row.split()
            if fields[3] != "0A" or f"socket:[{fields[9]}]" not in sockets:
                continue
            port = int(fields[1].split(":")[1], 16)
            key = base64.b64encode(os.urandom(16)).decode()
            with socket.create_connection(("127.0.0.1", port), timeout=2) as client:
                client.sendall((
                    f"GET / HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nUpgrade: websocket\r\n"
                    f"Connection: Upgrade\r\nSec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n"
                ).encode())
                return client.makefile("rb").readline().startswith(b"HTTP/1.1 101 ")
    except (FileNotFoundError, ProcessLookupError, ConnectionError, TimeoutError):
        return False
    return False


def restart(alias, revision):
    checkout = Path.cwd() if alias == "WSL" else Path.home() / "nixos-config"
    if subprocess.check_output(["git", "-C", checkout, "rev-parse", "HEAD"], text=True).strip() != revision:
        sys.exit(f"{alias}: checkout changed during deploy")
    old = daemon(alias)
    launcher = Path.home() / ".local/state/copilotd-restart/start.sh"
    legacy = alias == "cs1" and launcher.is_file()
    if old is None and not legacy:
        sys.exit(f"{alias}: expected a running supervised daemon")
    if old is not None:
        if not legacy and alias != "WSL":
            parent = (old / "stat").read_text().split()[3]
            if b"/start_copilotd.sh\0" not in Path(f"/proc/{parent}/cmdline").read_bytes():
                sys.exit(f"{alias}: unexpected supervisor")
        os.kill(int(old.name), signal.SIGTERM)
    deadline = time.monotonic() + 90
    while time.monotonic() < deadline:
        current = daemon(alias)
        if legacy and current is None:
            subprocess.run(["tmux", "new-session", "-d", "-s", "copilotd", "-c",
                            "/workspaces/CCF", f"exec bash {launcher}"], check=True)
            legacy = False
        if current and current != old and ready(current):
            print(f"{alias}: copilotd {current.name} ready")
            return
        time.sleep(1)
    sys.exit(f"{alias}: no responsive replacement within 90s")


if __name__ == "__main__":
    restart(*sys.argv[1:])
