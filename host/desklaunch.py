#!/usr/bin/env python3
"""Open a desktop session after an authorized Android tile requests it."""
import argparse
from collections import deque
from dataclasses import dataclass
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
from threading import Thread
import time
import uuid

AUTHORITY = "content://dev.desklaunch.android.bridge"
WORKSPACE = "dev.desklaunch.android/.WorkspaceActivity"
TOOL_PATHS = (
    Path(__file__).resolve().parent,
    Path.home() / "Library/Android/sdk/platform-tools",
    Path.home() / "AppData/Local/Android/Sdk/platform-tools",
    Path("/opt/homebrew/bin"), Path("/usr/local/bin"), Path("/opt/local/bin"),
)
DISPLAY_LINE = re.compile(r"New display: .*?\(id=(\d+)\)")
REQUEST = re.compile(r"\brequest=([a-f0-9-]{36})\b")
STATE = re.compile(r"\bstate=(idle|pending|active)\b")


def binary(name):
    executable = name + ".exe" if os.name == "nt" else name
    for folder in TOOL_PATHS:
        path = folder / executable
        if path.is_file() and os.access(path, os.X_OK):
            return str(path)
    return shutil.which(executable)


def run(tool, args, timeout=4):
    try:
        return subprocess.run(
            [tool, *args], text=True, encoding="utf-8", errors="replace",
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=timeout,
            creationflags=subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0,
        )
    except (OSError, subprocess.TimeoutExpired):
        return subprocess.CompletedProcess([tool, *args], 1, "Command unavailable or timed out.")


@dataclass
class Session:
    serial: str
    request: str
    process: subprocess.Popen
    lines: deque
    workspace: bool
    started: float
    display: str | None = None
    last_check: float = 0
    last_ok: float = 0


class Listener:
    def __init__(self, options):
        self.options = options
        self.adb = options.adb or binary("adb")
        self.scrcpy = options.scrcpy or binary("scrcpy")
        if not self.adb or not self.scrcpy:
            raise ValueError("DeskLaunch needs adb and scrcpy 5.2. See the setup guide.")
        version = run(self.scrcpy, ["--version"]).stdout
        if (match := re.search(r"scrcpy (\d+)\.(\d+)", version)) is None or tuple(map(int, match.groups())) < (5, 2):
            raise ValueError("Install scrcpy 5.2 or newer.")
        self.owner = uuid.uuid4().hex
        self.session = None
        self.previous_status = None

    def report(self, message):
        if self.previous_status != message:
            print(message, flush=True)
            self.previous_status = message

    def devices(self):
        result = run(self.adb, ["devices", "-l"])
        devices = []
        for line in result.stdout.splitlines():
            parts = line.split()
            if len(parts) >= 2 and parts[1] == "device":
                if not self.options.device or self.options.device == parts[0]:
                    devices.append(parts[0])
        return sorted(devices, key=lambda serial: ":" in serial or "._adb-tls-connect" in serial)

    def call(self, serial, method, request=None):
        args = ["-s", serial, "shell", "content", "call", "--uri", AUTHORITY, "--method", method]
        if request:
            args += ["--arg", request + ":" + self.owner]
        return run(self.adb, args, timeout=3).stdout

    def start(self, serial, request):
        if "accepted=true" not in self.call(serial, "claim", request):
            return
        response = run(self.adb, ["-s", serial, "shell", "getprop", "ro.build.version.sdk"])
        try:
            android = int(response.stdout.strip())
        except ValueError:
            android = 0
        workspace = self.options.mode == "workspace" or (self.options.mode == "auto" and android < 37)
        args = [
            "--serial", serial, "--window-title", "DeskLaunch",
            "--no-audio", "--no-clipboard-autosync", "--keyboard=uhid",
            "--max-fps=60", "--video-bit-rate=6M", "--video-buffer=20",
        ]
        if self.options.mode != "mirror":
            args.append("--new-display=1600x900/180")
            if not workspace and android >= 37:
                args.append("--vd-desktop-mode")
        environment = os.environ.copy()
        environment["ADB"] = self.adb
        try:
            child = subprocess.Popen(
                [self.scrcpy, *args], env=environment, text=True, encoding="utf-8",
                errors="replace", stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            )
        except OSError as error:
            self.call(serial, "release", request)
            self.report(f"Could not start scrcpy: {error}")
            return
        lines = deque(maxlen=100)

        def read_engine():
            for line in child.stdout:
                lines.append(line.rstrip())
                if self.options.verbose:
                    print(line.rstrip(), flush=True)

        Thread(target=read_engine, daemon=True).start()
        self.session = Session(serial, request, child, lines, workspace, time.monotonic(), last_ok=time.monotonic())
        self.report("Opening the Android window.")

    def stop(self, reason="Desktop closed. Tap DeskLaunch to open it again."):
        session = self.session
        if session is None:
            return
        self.session = None
        if session.process.poll() is None:
            if os.name == "nt":
                session.process.terminate()
            else:
                session.process.send_signal(signal.SIGINT)
            try:
                session.process.wait(timeout=3)
            except subprocess.TimeoutExpired:
                session.process.kill()
        self.call(session.serial, "release", session.request)
        self.report(reason)

    def step(self):
        session = self.session
        if session is not None:
            if session.process.poll() is not None:
                error = next((line for line in reversed(tuple(session.lines)) if "ERROR" in line), None)
                self.stop(error or "Desktop closed. Tap DeskLaunch to start again.")
                return
            if session.display is None:
                for line in tuple(session.lines):
                    match = DISPLAY_LINE.search(line)
                    if match:
                        session.display = match.group(1)
                        if session.workspace:
                            result = run(self.adb, ["-s", session.serial, "shell", "am", "start",
                                                    "--display", session.display, "-n", WORKSPACE])
                            if result.returncode or "Error:" in result.stdout:
                                self.report("Workspace launcher unavailable. Use the Android display launcher if it appears.")
                            else:
                                self.report("Android app workspace open.")
                        else:
                            self.report("Android desktop open. Tap the phone tile again to stop.")
                        break
                if self.options.mode != "mirror" and session.display is None and time.monotonic() - session.started > 25:
                    self.stop("The phone did not create a virtual display. Try the mirror fallback.")
                    return
            if time.monotonic() - session.last_check > 2:
                session.last_check = time.monotonic()
                status = self.call(session.serial, "heartbeat", session.request)
                if "accepted=true" in status:
                    session.last_ok = time.monotonic()
                elif "accepted=false" in status or time.monotonic() - session.last_ok > 12:
                    self.stop()
            return

        devices = self.devices()
        if not devices:
            self.report("Waiting for an authorized Android device over Wi-Fi or USB.")
            return
        found = False
        for serial in devices:
            status = self.call(serial, "status")
            state, request = STATE.search(status), REQUEST.search(status)
            if state:
                found = True
                if state.group(1) == "pending" and request:
                    self.start(serial, request.group(1))
                    return
        self.report("Ready. Tap DeskLaunch in Android Quick Settings." if found else "Connected. Install and open the DeskLaunch Android app.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mode", choices=["auto", "workspace", "desktop", "mirror"], default="auto")
    parser.add_argument("--verbose", action="store_true", help="Show mirror engine diagnostics.")
    parser.add_argument("--device", help="Restrict requests to one adb serial or Wi-Fi address.")
    parser.add_argument("--adb", help="Path to adb or adb.exe.")
    parser.add_argument("--scrcpy", help="Path to scrcpy or scrcpy.exe.")
    options = parser.parse_args()
    try:
        listener = Listener(options)
    except ValueError as error:
        print(error, file=sys.stderr)
        return 2
    def quit_listener(_signal, _frame):
        raise KeyboardInterrupt

    signal.signal(signal.SIGTERM, quit_listener)
    try:
        while True:
            listener.step()
            time.sleep(0.7 if listener.session else 1.4)
    except KeyboardInterrupt:
        return 0
    finally:
        listener.stop("DeskLaunch listener stopped.")


if __name__ == "__main__":
    raise SystemExit(main())
