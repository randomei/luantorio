"""Cut and traverse three small tunnels with a real Luanti client."""

import os
from pathlib import Path
import shutil
import subprocess as sp
import sys
import time

from PIL import Image
from Xlib import X, XK, display
from Xlib.ext import xtest


fixture = Path(__file__).resolve().parent
repo = fixture.parents[2]
root = Path(sys.argv[1]).resolve()
world = root / "world"
mods = world / "worldmods"
mods.mkdir(parents=True)
(mods / "luantorio").symlink_to(repo)
test = mods / "tunnel_client"
test.mkdir()
shutil.copyfile(fixture / "client.lua", test / "init.lua")
(test / "mod.conf").write_text("name = tunnel_client\ndepends = luantorio, default\n")
(world / "world.mt").write_text(
    "gameid = minetest\nbackend = sqlite3\nmod_storage_backend = sqlite3\n"
    "player_backend = sqlite3\nauth_backend = sqlite3\n"
)
config = """bind_address = 127.0.0.1
server_announce = false
mg_name = singlenode
time_speed = 0
enable_clouds = false
enable_sound = false
screen_w = 1280
screen_h = 900
video_driver = opengl
vsync = false
fps_max = 60
enable_shaders = false
smooth_lighting = true
show_debug = false
active_block_mgmt_interval = 0.25
dedicated_server_step = 0.025
enable_damage = false
disallow_empty_password = false
"""
lang = os.getenv("LUANTI_CAPTURE_LANG", "en")
port = os.getenv("LUANTI_TEST_PORT", "30946")
config_file = root / "tunnel.conf"
config_file.write_text(config + f"language = {lang}\n")
processes = []
server_log = root / "server.log"


def wait(message, timeout=16):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        content = server_log.read_text()
        if message in content:
            return
        if server.poll() is not None:
            break
        time.sleep(.07)
    raise RuntimeError(f"Missing {message}\n{server_log.read_text()[-7000:]}")


def key(symbol, down):
    code = link.keysym_to_keycode(XK.string_to_keysym(symbol))
    xtest.fake_input(link, X.KeyPress if down else X.KeyRelease, code)
    link.sync()


def tap(symbol):
    key(symbol, True)
    time.sleep(.024)
    key(symbol, False)


def command(stage):
    tap("t")
    time.sleep(.13)
    for char in "/tunnel_fixture " + stage:
        if char == "_":
            key("Shift_L", True)
            tap("minus")
            key("Shift_L", False)
        else:
            tap({" ": "space", "/": "slash"}.get(char, char))
    tap("Return")


def button(number, duration=.11):
    xtest.fake_input(link, X.ButtonPress, number)
    link.sync()
    time.sleep(duration)
    xtest.fake_input(link, X.ButtonRelease, number)
    link.sync()


def click(x, y):
    xtest.fake_input(link, X.MotionNotify, x=x, y=y)
    link.sync()
    time.sleep(.07)
    button(1)


def capture(stage):
    wins = [win for win in link.screen().root.query_tree().children
            if "luanti" in str(win.get_wm_class()).lower()]
    assert len(wins) == 1
    win = wins[0]
    box = win.get_geometry()
    pixels = win.get_image(0, 0, box.width, box.height, X.ZPixmap, 0xffffffff)
    Image.frombytes("RGB", (box.width, box.height), pixels.data, "raw", "BGRX").save(root / (stage + ".png"))


try:
    with (root / "display").open("wb") as fd:
        x = sp.Popen([os.getenv("LUANTI_TEST_XVFB", "Xvfb"), "-displayfd", str(fd.fileno()),
                      "-nolisten", "tcp", "-screen", "0", "1280x900x24"], pass_fds=(fd.fileno(),),
                     stderr=(root / "xvfb.log").open("wb"))
    processes.append(x)
    for _ in range(60):
        number = (root / "display").read_text().strip()
        if number:
            break
        time.sleep(.1)
    env = os.environ | {"DISPLAY": f":{number}", "GDK_BACKEND":"x11", "SDL_VIDEODRIVER":"x11",
                        "LUANTI_USER_PATH":str(root / "client"), "LIBGL_ALWAYS_SOFTWARE":"1",
                        "LANG": "ru_RU.UTF-8" if lang == "ru" else "en_US.UTF-8", "LANGUAGE": lang}
    env["LC_ALL"] = env["LANG"]
    env.pop("WAYLAND_DISPLAY", None)
    link = display.Display(f":{number}")
    server = sp.Popen(["luantiserver", "--world",str(world),"--config",str(config_file),
                       "--port",port,"--logfile","","--color","never"],
                      stdout=server_log.open("wb"),stderr=sp.STDOUT)
    processes.append(server)
    wait(f"127.0.0.1:{port}")
    client = sp.Popen(["luanti","--go","--address","127.0.0.1","--port",port,
                       "--name",f"tunnel_{lang}","--config",str(config_file),"--logfile","","--color","never"],
                      env=env,stdout=(root / "client.log").open("wb"),stderr=sp.STDOUT)
    processes.append(client)
    wait("TUNNEL CLIENT ready")
    for mode in ("horizontal","up","down"):
        command(mode)
        for i in range(1,4):
            wait(f"TUNNEL CLIENT aim {mode} {i}")
            if i == 1:
                capture(mode + "-preview")
            button(1,.17)
            wait(f"TUNNEL CLIENT cut {mode} {i}")
            key("w",True)
            if mode == "up":
                key("space",True)
            time.sleep(.65)
            key("w",False)
            if mode == "up":
                key("space",False)
            time.sleep(.4)
            command("next")
            wait(f"TUNNEL CLIENT walk {mode} {i}")
        wait(f"TUNNEL CLIENT photo {mode}")
        capture(mode)
    command("maintenance")
    wait("TUNNEL CLIENT maintenance")
    time.sleep(.45)
    click(813,179)
    time.sleep(.35)
    capture("maintenance")
    click(640,222)
    wait("TUNNEL CLIENT selected")
    tap("Escape")
    time.sleep(.45)
    command("cleanup")
    wait("TUNNEL CLIENT invalid aim cleanup")
    command("unwield")
    wait("TUNNEL CLIENT cleanup")
    print(f"Native tunnel and HUD checks passed in {lang}")
finally:
    for proc in reversed(processes):
        if proc.poll() is None:
            proc.terminate()
    for proc in reversed(processes):
        try:
            proc.wait(timeout=5)
        except sp.TimeoutExpired:
            proc.kill()
