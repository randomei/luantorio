"""Run native Luanti interaction checks and save actual client screenshots."""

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
repo = fixture.parents[1]
root = Path(sys.argv[1]).resolve()
world = root / "world"
mods = world / "worldmods"
mods.mkdir(parents=True)
(mods / "luantorio").symlink_to(repo)
test_mod = mods / "drill_test"
test_mod.mkdir()
shutil.copyfile(fixture / "init.lua", test_mod / "init.lua")
(test_mod / "mod.conf").write_text("name = drill_test\ndepends = luantorio, default\n")
(world / "world.mt").write_text(
    "gameid = minetest\nbackend = sqlite3\nplayer_backend = sqlite3\nauth_backend = sqlite3\nmod_storage_backend = sqlite3\n"
)
config = """bind_address = 127.0.0.1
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
disallow_empty_password = false
"""
full_charge = os.getenv("LUANTI_TEST_FULL_CHARGE") == "1"
empty_only = os.getenv("LUANTI_TEST_EMPTY_ONLY") == "1"
(root / "server.conf").write_text(
    config + f"drill_test_full = {str(full_charge).lower()}\n"
    + f"drill_test_empty_only = {str(empty_only).lower()}\n"
)
port = os.getenv("LUANTI_TEST_PORT", "30593")
server_log = root / "server.log"
processes = []


def run_server():
    process = sp.Popen(["luantiserver", "--world", str(world), "--config", str(root / "server.conf"),
                        "--port", port, "--logfile", "", "--color", "never"],
                       stdout=server_log.open("ab"), stderr=sp.STDOUT)
    processes.append(process)
    return process


def run_client(lang):
    path = root / f"{lang}.conf"
    path.write_text(config + f"language = {lang}\n")
    locale = "ru_RU.UTF-8" if lang == "ru" else "en_US.UTF-8"
    client = sp.Popen(["luanti", "--go", "--address", "127.0.0.1", "--port", port,
                       "--name", f"drill_{lang}", "--config", str(path), "--logfile", "", "--color", "never"],
                      env=env | {"LANG": locale, "LC_ALL": locale, "LANGUAGE": lang},
                      stdout=(root / f"{lang}.log").open("ab"), stderr=sp.STDOUT)
    processes.append(client)
    return client


def wait_for(needle, timeout=16):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        end = server_log.read_text()
        if needle in end: return
        if server.poll() is not None: break
        time.sleep(0.06)
    raise RuntimeError(f"Missing {needle!r}\n{end[-5000:]}")


def key(symbol, down):
    code = link.keysym_to_keycode(XK.string_to_keysym(symbol))
    xtest.fake_input(link, X.KeyPress if down else X.KeyRelease, code)
    link.sync()


def tap(symbol):
    key(symbol, True)
    time.sleep(.025)
    key(symbol, False)


def command(stage):
    tap("t")
    time.sleep(.13)
    for letter in "/drill_test " + stage:
        if letter == "_":
            key("Shift_L", True)
            tap("minus")
            key("Shift_L", False)
        else:
            tap({" ": "space", "/": "slash"}.get(letter, letter))
    tap("Return")
    if stage not in ("direct", "selector_check", "walk_check"):
        wait_for("TIER2P9.1 STAGE " + stage)
        time.sleep(.12)


def button(number, duration=.10):
    xtest.fake_input(link, X.ButtonPress, number)
    link.sync()
    time.sleep(duration)
    xtest.fake_input(link, X.ButtonRelease, number)
    link.sync()


def click(x, y, number=1, shift=False):
    xtest.fake_input(link, X.MotionNotify, x=x, y=y)
    link.sync()
    time.sleep(.07)
    if shift: key("Shift_L", True)
    button(number)
    if shift: key("Shift_L", False)


def capture(name):
    time.sleep(.22)
    matches = [
        win for win in link.screen().root.query_tree().children
        if "luanti" in str(win.get_wm_class()).lower() or "minetest" in str(win.get_wm_class()).lower()
    ]
    assert len(matches) == 1
    win = matches[0]
    box = win.get_geometry()
    pixels = win.get_image(0, 0, box.width, box.height, X.ZPixmap, 0xffffffff)
    Image.frombytes("RGB", (box.width, box.height), pixels.data, "raw", "BGRX").save(root / (name + ".png"))
    print(name, flush=True)


try:
    with (root / "display").open("wb") as fd:
        x = sp.Popen([os.getenv("LUANTI_TEST_XVFB", "Xvfb"), "-displayfd", str(fd.fileno()),
                      "-nolisten", "tcp", "-screen", "0", "1280x900x24"],
                     pass_fds=(fd.fileno(),), stdout=sp.DEVNULL, stderr=(root / "xvfb.log").open("wb"))
    processes.append(x)
    for _ in range(60):
        number = (root / "display").read_text().strip()
        if number: break
        if x.poll() is not None: raise RuntimeError((root / "xvfb.log").read_text())
        time.sleep(.1)
    env = os.environ | {"DISPLAY": f":{number}", "GDK_BACKEND": "x11", "SDL_VIDEODRIVER": "x11",
                        "LUANTI_USER_PATH": str(root / "client"), "LIBGL_ALWAYS_SOFTWARE": "1"}
    env.pop("WAYLAND_DISPLAY", None)
    link = display.Display(f":{number}")
    server = run_server()
    wait_for(f"127.0.0.1:{port}")
    languages = os.getenv("LUANTI_CAPTURE_LANG", "en,ru").split(",")
    for lang in languages:
        name = f"drill_{lang}"
        client = run_client(lang)
        wait_for(f"TIER2P9.1 READY {name}", 30)
        time.sleep(.7)
        tap("1")
        if lang == "en" and not empty_only:
            for tier in (1, 2):
                command(f"craft_{tier}")
                click(716, 356, shift=tier > 1)
                wait_for(f"TIER2P9.1 CRAFT PASS T{tier}")
                tap("Escape")
            for stage in ("diamond_stone", "t1_stone", "t2_stone", "t3_stone",
                          "diamond_dirt", "t1_dirt", "t2_dirt", "t3_dirt", "t1_tunnel",
                          "t2_wide", "t2_horizontal", "t3_tunnel", "floor", "ceiling", "no_fuel"):
                command(stage)
                if stage in ("t1_stone", "t2_stone", "t3_stone"): capture("drill-" + stage[:2])
                button(1, .95 if stage != "t1_tunnel" else 1.05)
                wait_for("TIER2P9.1 DIG " + stage)
                if stage in ("t1_tunnel", "t2_wide", "t2_horizontal", "t3_tunnel", "floor", "ceiling", "no_fuel"):
                    if stage != "no_fuel":
                        wait_for("TIER2P9.1 PATTERN PASS " + stage)
                    capture("drill-" + stage.replace("_", "-"))
            command("t1_walk")
            key("w", True)
            button(1, 1.65)
            key("w", False)
            command("walk_check")
            wait_for("TIER2P9.1 WALK PASS")
            for stage in ("no_energy", "exhausted"):
                command(stage)
                button(1, .9)
                capture("drill-" + stage.replace("_", "-"))
            command("direct")
            wait_for("TIER2P9.1 DIRECT PASS", 45)
        if lang == "en":
            for stage in ("empty_charger_3", "empty_maintenance"):
                command(stage)
                button(3)
                time.sleep(.25)
                if stage == "empty_charger_3":
                    click(398, 492, shift=True)
                wait_for("TIER2P9.1 EMPTY DRILL PASS " + stage)
                tap("Escape")
                time.sleep(.45)
        command("selector")
        button(3)
        capture("drill-head-selector-" + lang)
        if lang == "en":
            click(841, 223)
            click(721, 380)
            click(819, 468)
            capture("drill-head-replacement")
        tap("Escape")
        if lang == "en":
            command("selector_check")
            wait_for("TIER2P9.1 REPLACEMENT PASS")
        command("station")
        if lang == "en": capture("drill-charging-station-block")
        button(3)
        time.sleep(1.05)
        capture("drill-charging-station-" + lang)
        if lang == "en":
            click(677, 283, shift=True)
            time.sleep(.25)
            click(467, 492, shift=True)
            click(672, 492, shift=True)
            time.sleep(.25)
            click(424, 395)
            wait_for("TIER2P9.1 STATION MANUAL PASS")
        if lang == languages[-1]:
            tap("Escape")
            time.sleep(.45)
            command("persist_prepare")
        client.terminate()
        client.wait(timeout=5)
    if full_charge:
        wait_for("TIER2P9.1 CHARGING PASS T3", 140)
    if not empty_only:
        wait_for("TIER2P9.1 COAL PLANT TRANSFORMER PASS")
    server.terminate()
    server.wait(timeout=6)
    server = run_server()
    time.sleep(1)
    client = run_client(languages[-1])
    wait_for("TIER2P9.1 RESTART PASS", 30)
finally:
    for process in reversed(processes):
        if process.poll() is None: process.terminate()
    for process in reversed(processes):
        try:
            process.wait(timeout=5)
        except sp.TimeoutExpired:
            process.kill()
