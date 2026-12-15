"""Exercise native Luanti interaction and capture actual forestry scenes."""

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
root = Path(sys.argv[1]).resolve()
world = root / "world"
mods = world / "worldmods"
mods.mkdir(parents=True)
(mods / "luantorio").symlink_to(fixture.parents[1])
visual = mods / "forestry_visual"
visual.mkdir()
shutil.copyfile(fixture / "visual.lua", visual / "init.lua")
(visual / "mod.conf").write_text("name = forestry_visual\ndepends = luantorio, default\n")
(world / "world.mt").write_text("gameid = minetest\nbackend = sqlite3\nplayer_backend = sqlite3\n"
                              "auth_backend = sqlite3\nmod_storage_backend = sqlite3\n")
lang = os.getenv("LUANTI_CAPTURE_LANG", "en")
port = os.getenv("LUANTI_TEST_PORT", "30567")
config = root / "test.conf"
config.write_text(f"""bind_address = 127.0.0.1
server_announce = false
mg_name = singlenode
time_speed = 0
enable_clouds = false
enable_sound = true
video_driver = opengl
screen_w = 1280
screen_h = 900
vsync = false
fps_max = 60
enable_shaders = false
smooth_lighting = true
show_debug = false
active_block_mgmt_interval = 0.25
dedicated_server_step = 0.025
creative_mode = false
enable_damage = false
language = {lang}
""")
processes = []
server_log = root / "server.log"


def wait_for(needle, timeout=16):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        log = server_log.read_text()
        if needle in log:
            return
        if server.poll() is not None:
            break
        time.sleep(.07)
    raise RuntimeError(f"Missing {needle!r}\n{log[-4500:]}")


def key(symbol, down):
    code = link.keysym_to_keycode(XK.string_to_keysym(symbol))
    xtest.fake_input(link, X.KeyPress if down else X.KeyRelease, code)
    link.sync()


def tap(symbol):
    key(symbol, True)
    time.sleep(.022)
    key(symbol, False)


def command(stage):
    tap("t")
    time.sleep(.12)
    for letter in "/forestry_scene " + stage:
        if letter == "_":
            key("Shift_L", True)
            tap("minus")
            key("Shift_L", False)
        else:
            tap({" ": "space", "/": "slash"}.get(letter, letter))
    tap("Return")
    wait_for(f"FORESTRY CLIENT forester {stage}")
    time.sleep(.32)


def click(button=1, duration=.10, where=None):
    if where:
        xtest.fake_input(link, X.MotionNotify, x=where[0], y=where[1])
    xtest.fake_input(link, X.ButtonPress, button)
    link.sync()
    time.sleep(duration)
    xtest.fake_input(link, X.ButtonRelease, button)
    link.sync()
    time.sleep(.25)


def screenshot(name):
    window = link.screen().root
    width, height = window.get_geometry().width, window.get_geometry().height
    pixels = window.get_image(0, 0, width, height, X.ZPixmap, 0xffffffff)
    view = Image.frombytes("RGB", (width, height), pixels.data, "raw", "BGRX")
    view.save(root / f"chainsaw-{name}.png")


def launch_server(mode):
    proc = sp.Popen(["luantiserver", "--world", str(world), "--config", str(config), "--port", port,
                     "--logfile", "", "--color", "never"], stdout=server_log.open(mode), stderr=sp.STDOUT)
    processes.append(proc)
    return proc


def launch_client(mode):
    proc = sp.Popen(["luanti", "--go", "--address", "127.0.0.1", "--port", port, "--name", "forester",
                     "--config", str(config), "--logfile", "", "--color", "never"], env=env,
                    stdout=(root / "client.log").open(mode), stderr=sp.STDOUT)
    processes.append(proc)
    return proc


try:
    with (root / "display").open("wb") as fd:
        xvfb = sp.Popen([os.getenv("LUANTI_TEST_XVFB", "Xvfb"), "-displayfd", str(fd.fileno()),
                         "-nolisten", "tcp", "-screen", "0", "1280x900x24"], pass_fds=(fd.fileno(),),
                        stdout=sp.DEVNULL, stderr=(root / "xvfb.log").open("wb"))
    processes.append(xvfb)
    for _ in range(50):
        number = (root / "display").read_text().strip()
        if number:
            break
        if xvfb.poll() is not None:
            raise RuntimeError((root / "xvfb.log").read_text()[-2000:])
        time.sleep(.1)
    link = display.Display(f":{number}")
    locale = "ru_RU.UTF-8" if lang == "ru" else "en_US.UTF-8"
    env = os.environ | {"DISPLAY": f":{number}", "SDL_VIDEODRIVER": "x11", "GDK_BACKEND": "x11",
                        "LIBGL_ALWAYS_SOFTWARE": "1", "LUANTI_USER_PATH": str(root / "client"),
                        "LANG": locale, "LC_ALL": locale, "LANGUAGE": lang}
    env.pop("WAYLAND_DISPLAY", None)
    server = launch_server("wb")
    wait_for(f"127.0.0.1:{port}")
    client = launch_client("wb")
    wait_for("FORESTRY CLIENT forester setup")
    time.sleep(1)
    for tier in range(1, 4):
        tap(str(tier))
        time.sleep(.38)
        screenshot("fuel-hud" if tier == 1 else f"t{tier}-hud")
    tap("i")
    time.sleep(.38)
    screenshot("inventory")
    tap("Escape")
    command("air")
    for attempt in range(3):
        click(button=3)
        if "FORESTRY CLIENT SHOW" in server_log.read_text():
            break
        time.sleep(.32)
    wait_for("FORESTRY CLIENT SHOW")
    screenshot("mode-selection")
    click(where=(494, 397))
    screenshot("single-block-mode")
    tap("Escape")
    command("mode")
    command("station")
    click(button=3)
    screenshot("charging-station")
    tap("Escape")
    command("setup")
    tap("3")
    command("before")
    screenshot("before-tree-harvest")
    command("cut")
    click(duration=.4)
    command("released")
    click(duration=4)
    wait_for("FORESTRY CLIENT forester first block still cutting")
    wait_for("FORESTRY CLIENT forester harvest complete")
    command("after")
    screenshot("after-tree-harvest")
    tap("i")
    time.sleep(.35)
    screenshot("collected-logs-and-leaves")
    tap("Escape")
    command("depleted")
    click(duration=1.35)
    screenshot("insufficient-energy")
    command("check")
    if lang == "en":
        for tier in range(1, 4):
            command(f"craft{tier}")
            click(where=(716, 356))
            wait_for(f"FORESTRY CLIENT CRAFT {tier}")
            tap("Escape")
        command("persist")
    command("stop")
    if lang == "en":
        server.wait(timeout=6)
        if client.poll() is None:
            client.terminate()
            client.wait(timeout=6)
        server = launch_server("ab")
        time.sleep(1)
        launch_client("ab")
        wait_for("FORESTRY CLIENT RESTART PASS")
except Exception:
    try:
        screenshot("debug")
    except Exception:
        pass
    raise
finally:
    for proc in reversed(processes):
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=3)
            except sp.TimeoutExpired:
                proc.kill()
