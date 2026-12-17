"""Drive placement, buffer controls and timetable status in the X11 client."""
from pathlib import Path
import sys
import time

from PIL import Image
from Xlib import X, XK, display
from Xlib.ext import xtest


output = Path(sys.argv[1])
link = display.Display()


def stage(name):
    until = time.monotonic() + 30
    while time.monotonic() < until:
        if f"FREIGHT NATIVE {name}\n" in (output / "first.log").read_text():
            time.sleep(.65)
            return
        time.sleep(.05)
    raise RuntimeError(f"Native stage {name} timed out")


def window():
    return next(
        win for win in link.screen().root.query_tree().children
        if any(name in str(win.get_wm_class()).lower() for name in ("luanti", "minetest"))
    )


def capture(name):
    win = window()
    box = win.get_geometry()
    pixels = win.get_image(0, 0, box.width, box.height, X.ZPixmap, 0xffffffff)
    Image.frombytes("RGB", (box.width, box.height), pixels.data, "raw", "BGRX").save(output / (name + ".png"))


def key(name):
    code = link.keysym_to_keycode(XK.string_to_keysym(name))
    xtest.fake_input(link, X.KeyPress, code)
    xtest.fake_input(link, X.KeyRelease, code)
    link.sync()
    time.sleep(.15)


def click(position=None, button=1):
    if position:
        point = link.screen().root.translate_coords(window(), *position)
        xtest.fake_input(link, X.MotionNotify, x=point.x, y=point.y)
        link.sync()
        time.sleep(.1)
    xtest.fake_input(link, X.ButtonPress, button)
    link.sync()
    time.sleep(.1)
    xtest.fake_input(link, X.ButtonRelease, button)
    link.sync()


if sys.argv[2] == "setup":
    for role in ("loader", "unloader"):
        stage("place_" + role)
        window().set_input_focus(X.RevertToParent, X.CurrentTime)
        key("1")
        capture("aim_" + role)
        click(button=3)
        stage("placed_" + role)
        capture("placed_" + role)
        click(button=3)
        if role == "loader":
            stage("controls")
            capture("buffer")
            click((727, 316))
            time.sleep(.5)
            capture("selected")
            click((727, 279))
            stage("deposited")
            capture("deposited")
            click((320, 296))
            stage("withdrew")
            key("Escape")
        else:
            time.sleep(.8)
            capture("unloader")
            key("Escape")
else:
    stage("locomotive")
    window().set_input_focus(X.RevertToParent, X.CurrentTime)
    capture("aim_locomotive")
    click(button=3)
    time.sleep(.9)
    capture("locomotive")
    click((700, 515))
    stage("reason")
    capture("wait_reason")
    key("Escape")
