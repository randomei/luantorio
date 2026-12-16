"""Capture the production projection using a local Luanti client and Xvfb."""

from pathlib import Path
import os
import shutil
import subprocess as sp
import sys
import time

fixture = Path(__file__).resolve().parent
repo = fixture.parents[2]
output = Path(sys.argv[1]).resolve()
output.mkdir(parents=True, exist_ok=False)
world = output / "world"
mods = world / "worldmods"
probe = mods / "biofuel_model_probe"
probe.mkdir(parents=True)
client_home = output / "client"
client_home.mkdir()
(mods / "luantorio").symlink_to(repo)
(probe / "mod.conf").write_text("name = biofuel_model_probe\ndepends = luantorio, carts\n")
shutil.copyfile(fixture / "model_native.lua", probe / "init.lua")
(world / "world.mt").write_text("gameid = minetest\nbackend = sqlite3\nmod_storage_backend = sqlite3\n")
server_conf = output / "server.conf"
server_conf.write_text("bind_address = 127.0.0.1\nserver_announce = false\nmg_name = singlenode\n"
                       "fixed_map_seed = 1149\ndedicated_server_step = .05\nactive_block_mgmt_interval = .2\n"
                       "enable_damage = false\ndefault_privs = interact, shout\n"
                       f"coal_locomotive_fixture = {os.getenv('RAIL_TEST_COAL_ENGINE', 'false')}\n")
client_conf = output / "client.conf"
client_conf.write_text("screen_w = 1100\nscreen_h = 720\nfov = 54\nvsync = false\nfps_max = 30\n"
                       "enable_sound = false\nshow_debug = false\n")
port = os.getenv("LUANTI_TEST_PORT", "30997")
processes = []


def start(args, log, **kwargs):
    with (output / log).open("wb") as stream:
        process = sp.Popen(args, stdout=stream, stderr=sp.STDOUT, **kwargs)
    processes.append(process)
    return process


try:
    with (output / "display").open("wb") as display_output:
        xvfb = start([os.getenv("XVFB", "Xvfb"), "-displayfd", str(display_output.fileno()),
                      "-screen", "0", "1100x720x24", "-ac"], "xvfb.log", pass_fds=(display_output.fileno(),))
    for _ in range(100):
        display = (output / "display").read_text().strip()
        if display:
            break
        if xvfb.poll() is not None:
            raise RuntimeError((output / "xvfb.log").read_text())
        time.sleep(0.1)
    else:
        raise RuntimeError("Xvfb did not open a display")
    env = os.environ | {"DISPLAY": f":{display}", "SDL_VIDEODRIVER": "x11", "LIBGL_ALWAYS_SOFTWARE": "1",
                        "LUANTI_USER_PATH": str(client_home)}
    env.pop("WAYLAND_DISPLAY", None)
    server = start([os.getenv("LUANTI_SERVER", "luantiserver"), "--world", str(world), "--config", str(server_conf),
                    "--port", port, "--logfile", "", "--color", "never"], "server.log")
    log = output / "server.log"
    with log.open() as stream:
        deadline = time.monotonic() + 45
        while time.monotonic() < deadline:
            line = stream.readline()
            if "listening on" in line:
                break
            if server.poll() is not None:
                raise RuntimeError(log.read_text())
            if not line:
                time.sleep(0.1)
        else:
            raise RuntimeError("Luanti did not start")
        client = start([os.getenv("LUANTI_CLIENT", "luanti"), "--go", "--address", "127.0.0.1", "--port", port,
                        "--name", "observer", "--config", str(client_conf), "--logfile", "", "--color", "never"],
                       "client.log", env=env)
        captures = []
        deadline = time.monotonic() + 45
        while time.monotonic() < deadline:
            line = stream.readline()
            if "BIOFUEL MODEL CAPTURE " in line:
                name = line.split()[-1]
                sp.run(["import", "-window", "root", str(output / f"{name}.png")], check=True, env=env)
                captures.append(name)
            if "BIOFUEL MODEL PASS" in line:
                break
            if not line and (server.poll() is not None or client.poll() is not None):
                raise RuntimeError(log.read_text() + (output / "client.log").read_text())
            if not line:
                time.sleep(0.05)
        else:
            raise RuntimeError("Timed out waiting for native projection captures")
    assert captures == ["level", "ascent", "crest", "descent", "bend"], captures
    assert server.wait(timeout=8) == 0
    print(f"Captured {', '.join(captures)} in {output}")
finally:
    for process in reversed(processes):
        if process.poll() is None:
            process.terminate()
            process.wait(timeout=8)
