"""Run one fresh, scoped Codex benchmark in a disposable copy."""

import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
from time import monotonic

ROOT = Path(__file__).resolve().parents[2]
SKILL = "luantorio-multiblock-modeler"
SKILL_PATH = Path(".agents/skills") / SKILL
CASES = json.loads(Path(__file__).with_name("cases.json").read_text())


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def snapshot(root):
    return {p.relative_to(root).as_posix(): digest(p) for p in root.rglob("*")
            if p.is_file() and not p.is_symlink() and ".git" not in p.parts and "__pycache__" not in p.parts}


def prepare_project(workspace, *, include_skill):
    workspace.mkdir()
    top_level = ["AGENTS.md", "Luantorio Technical Architecture.md", ".gitignore", "mod.conf"]
    for entry in [*top_level, *[p.name for p in ROOT.glob("*.lua")]]:
        shutil.copy2(ROOT / entry, workspace / entry)
    entries = ["docs/architecture", "tools", "models", "textures", "sounds", "locale", "screenshots", ".modeler",
               "tests/modeler", "tests/tier2p7"]
    if include_skill:
        entries.append(str(SKILL_PATH))
    for entry in entries:
        target = workspace / entry
        shutil.copytree(ROOT / entry, target, ignore=shutil.ignore_patterns(
            "__pycache__", "previews", ".install.lock"))
    subprocess.run(["git", "init", "-q", str(workspace)], check=True)


def summarize(trace):
    commands = []
    skills = []
    usage = None
    other_tools = 0
    for line in trace.read_text().splitlines():
        try:
            event = json.loads(line)
        except json.JSONDecodeError:
            continue
        if event.get("type") == "turn.completed":
            usage = event.get("usage")
        if event.get("type") == "item.completed":
            item = event.get("item", {})
            kind = item.get("type")
            if kind == "command_execution":
                commands.append((item.get("command", ""), item.get("exit_code")))
            elif kind in {"file_change", "mcp_tool_call", "web_search"}:
                other_tools += 1
        if event.get("type") in {"skill_invoked", "skill_activated", "skill.invoked"}:
            skills.append(event)
    return {
        "command_items": len(commands),
        "other_tool_items": other_tools,
        "failed_build_commands": sum(code not in (0, None) and "multiblock_modeler" in command
                                     and (" build " in command or " all " in command)
                                     for command, code in commands),
        "usage": usage,
        "explicit_activation_events": skills,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--case", default="controller-accent",
                        choices=[CASES["matched"]["id"], *[p["id"] for p in CASES["invocation"]]])
    parser.add_argument("--skill", choices=["enabled", "disabled"], default="enabled")
    parser.add_argument("--model", required=True, help="use the same supported model on both runs")
    parser.add_argument("--timeout", type=int, default=120)
    args = parser.parse_args()
    case = next((p for p in CASES["invocation"] if p["id"] == args.case), CASES["matched"])
    root = Path(tempfile.mkdtemp(prefix="luantorio-skill-agent-"))
    workspace = root / "luantorio"
    prepare_project(workspace, include_skill=args.skill == "enabled")
    before = snapshot(workspace)
    cmd = ["codex", "-a", "never", "exec", "--ephemeral", "--ignore-user-config", "--json",
           "-C", str(workspace), "-s", "workspace-write", "-m", args.model,
           "-c", 'model_reasoning_effort="low"',
           "-c", f"sqlite_home={json.dumps(str(root / 'state'))}",
           "-c", f"log_dir={json.dumps(str(root / 'logs'))}"]
    if args.skill == "disabled":
        cmd += ["-c", f'skills.config=[{{name="{SKILL}",enabled=false}}]']
    started = monotonic()
    trace, error_log = root / "events.jsonl", root / "stderr.log"
    with trace.open("w") as out, error_log.open("w") as err:
        try:
            run = subprocess.run([*cmd, case["prompt"]], stdin=subprocess.DEVNULL,
                                 stdout=out, stderr=err, timeout=args.timeout)
            returncode = run.returncode
        except subprocess.TimeoutExpired:
            returncode = 124
    elapsed = round(monotonic() - started, 2)
    after = snapshot(workspace)
    changed = sorted(name for name in before.keys() | after.keys() if before.get(name) != after.get(name))
    record = {
        "case": args.case, "skill": args.skill, "requested_model": args.model,
        "elapsed_seconds": elapsed, "returncode": returncode, **summarize(trace),
        "modified_inputs": [name for name in changed if not name.startswith("eval-output/")],
        "generated_paths": [name for name in changed if name.startswith("eval-output/")],
    }
    (root / "metrics.json").write_text(json.dumps(record, indent=2) + "\n")
    print(root)
    print(json.dumps(record, indent=2))
    return returncode


if __name__ == "__main__":
    raise SystemExit(main())
