import os
from pathlib import Path
import subprocess as sp
import time
import shutil
import sys
from PIL import Image
from Xlib import X, display
from Xlib.ext import xtest

fixture = Path(__file__).resolve().parent
repo = fixture.parents[1]
root = Path(sys.argv[1]).resolve()
root.mkdir()
mods = root / "world/worldmods"
mods.mkdir(parents=True)
(mods / "luantorio").symlink_to(repo)
visual = mods / "agriculture_visual"
visual.mkdir()
shutil.copyfile(fixture / "visual.lua", visual / "init.lua")
shutil.copyfile(fixture / "industry.lua", visual / "industry.lua")
(visual / "mod.conf").write_text("name = agriculture_visual\ndepends = luantorio, default, farming\n")
(root / "world/world.mt").write_text(
    "gameid = minetest\nbackend = sqlite3\nplayer_backend = sqlite3\nauth_backend = sqlite3\nmod_storage_backend = sqlite3\n")
(root / "server.conf").write_text("""bind_address = 127.0.0.1
server_announce = false
mg_name = singlenode
time_speed = 0
enable_clouds = false
enable_sound = false
video_driver = opengl
screen_w = 1280
screen_h = 900
vsync = false
fps_max = 30
enable_shaders = false
smooth_lighting = true
show_debug = false
node_highlighting = none
active_block_mgmt_interval = 0.25
creative_mode = false
enable_damage = false
disallow_empty_password = false
""")
xvfb = os.environ.get("LUANTI_TEST_XVFB", "Xvfb")
port = os.environ.get("LUANTI_TEST_PORT", "30918")
languages = (os.getenv("LUANTI_CAPTURE_LANG", "en"),)
processes = []
try:
    with (root / "display").open("wb") as fd:
        x = sp.Popen([xvfb, "-displayfd", str(fd.fileno()), "-nolisten", "tcp", "-screen", "0", "1280x900x24"],
                     pass_fds=(fd.fileno(),), stdout=sp.DEVNULL, stderr=(root / "xvfb.log").open("wb"))
    processes.append(x)
    for _ in range(50):
        number = (root / "display").read_text().strip()
        if number: break
        if x.poll() is not None: raise RuntimeError((root / "xvfb.log").read_text())
        time.sleep(0.1)
    os.environ["DISPLAY"] = f":{number}"
    os.environ.pop("WAYLAND_DISPLAY", None)
    os.environ["GDK_BACKEND"] = "x11"
    os.environ["SDL_VIDEODRIVER"] = "x11"
    link = display.Display()
    server = sp.Popen(["luantiserver", "--world", str(root / "world"), "--config", str(root / "server.conf"),
                       "--port", port, "--logfile", "", "--color", "never"],
                      stdout=(root / "server.log").open("wb"), stderr=sp.STDOUT)
    processes.append(server)
    def wait_for(needle, proc):
        for _ in range(220):
            if needle in (root / "server.log").read_text(): return
            if proc.poll() is not None or server.poll() is not None: break
            time.sleep(0.1)
        raise RuntimeError(f"Missing {needle}")
    wait_for(f"127.0.0.1:{port}", server)
    for lang in languages:
        config = root / f"{lang}.conf"
        config.write_text((root / "server.conf").read_text() + f"\nlanguage = {lang}\n")
        env = os.environ | {"LUANTI_USER_PATH": str(root / "client"), "LIBGL_ALWAYS_SOFTWARE": "1",
                            "LANG": ("ru_RU.UTF-8" if lang == "ru" else "en_US.UTF-8"),
                            "LC_ALL": ("ru_RU.UTF-8" if lang == "ru" else "en_US.UTF-8"), "LANGUAGE": lang}
        name = f"visual_{lang}"
        client = sp.Popen(["luanti", "--go", "--address", "127.0.0.1", "--port", port,
                           "--name", name, "--config", str(config), "--logfile", "", "--color", "never"],
                          env=env, stdout=(root / f"{lang}.log").open("wb"), stderr=sp.STDOUT)
        processes.append(client)
        stages = ["apply", "applied", "depleted", "materials", "plots", "tree", "harvested", "factory"]
        for stage in stages:
            wait_for(f"AGRICULTURE CLIENT {name} {stage}", client)
            if stage == "apply":
                xtest.fake_input(link, X.ButtonPress, 3)
                link.sync()
                time.sleep(.12)
                xtest.fake_input(link, X.ButtonRelease, 3)
                link.sync()
            if stage == "tree":
                xtest.fake_input(link, X.ButtonPress, 1)
                link.sync()
            if stage == "harvested":
                xtest.fake_input(link, X.ButtonRelease, 1)
                link.sync()
                continue
            time.sleep(.25)
            wins = [w for w in link.screen().root.query_tree().children
                    if "luanti" in str(w.get_wm_class()).lower() or "minetest" in str(w.get_wm_class()).lower()]
            assert len(wins) == 1
            win = wins[0]
            box = win.get_geometry()
            pixels = win.get_image(0, 0, box.width, box.height, X.ZPixmap, 0xffffffff)
            dest = root / (stage + ".png")
            Image.frombytes("RGB", (box.width, box.height), pixels.data, "raw", "BGRX").save(dest)
            print(dest.name, flush=True)
        client.terminate()
        client.wait(timeout=5)
finally:
    for proc in reversed(processes):
        if proc.poll() is None: proc.terminate()
    for proc in reversed(processes):
        try: proc.wait(timeout=5)
        except sp.TimeoutExpired: proc.kill()
