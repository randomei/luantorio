"""Query a fresh local Codex app-server for the repository skill."""

import argparse
import json
import os
from pathlib import Path
import selectors
import subprocess
import tempfile
from time import monotonic

SKILL = "luantorio-multiblock-modeler"
ROOT = Path(__file__).resolve().parents[2]


def discover(root, disabled, work):
    cmd = ["codex", "app-server", "--stdio", "-c", f"sqlite_home={json.dumps(str(work / 'state'))}",
           "-c", f"log_dir={json.dumps(str(work / 'logs'))}"]
    if disabled:
        cmd += ["-c", f'skills.config=[{{name="{SKILL}",enabled=false}}]']
    with tempfile.TemporaryFile() as errors, subprocess.Popen(
            cmd, cwd=root, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=errors) as server:
        with selectors.DefaultSelector() as selector:
            selector.register(server.stdout, selectors.EVENT_READ)
            buffer = b""

            def send(payload):
                server.stdin.write(json.dumps(payload).encode() + b"\n")
                server.stdin.flush()

            def response(request_id):
                nonlocal buffer
                deadline = monotonic() + 15
                while monotonic() < deadline:
                    while b"\n" in buffer:
                        line, buffer = buffer.split(b"\n", 1)
                        event = json.loads(line)
                        if event.get("id") == request_id:
                            if "error" in event:
                                raise RuntimeError(str(event["error"]))
                            return event["result"]
                    if selector.select(timeout=1):
                        data = os.read(server.stdout.fileno(), 65536)
                        if not data:
                            break
                        buffer += data
                errors.seek(0)
                raise RuntimeError(f"No response to {request_id}: {errors.read(1500).decode(errors='replace')}")

            try:
                send({"id": 0, "method": "initialize",
                      "params": {"clientInfo": {"name": "luantorio-modeler-eval", "version": "1.0"}}})
                response(0)
                send({"method": "initialized", "params": {}})
                send({"id": 1, "method": "skills/list", "params": {"cwds": [str(root)], "forceReload": True}})
                return [skill for group in response(1)["data"] for skill in group.get("skills", ())
                        if skill.get("name") == SKILL]
            finally:
                server.terminate()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--disabled", action="store_true", help="apply the per-run skill toggle")
    parser.add_argument("--cwd", type=Path, default=ROOT)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="luantorio-skill-discovery-") as work:
        result = discover(args.cwd.resolve(), args.disabled, Path(work))
    print(json.dumps(result, indent=2))
    if len(result) != 1 or result[0].get("scope") != "repo" or result[0].get("enabled") != (not args.disabled):
        raise SystemExit("Expected one repo-scoped skill with the requested enabled state")


if __name__ == "__main__":
    main()
