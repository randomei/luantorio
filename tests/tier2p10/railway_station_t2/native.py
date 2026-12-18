"""Exercise the station T2 through Luanti's X11 mouse input."""
from pathlib import Path
import sys
import time

from PIL import Image
from Xlib import X, display
from Xlib.ext import xtest


output = Path(sys.argv[1])
link = display.Display()


def stage(name):
    until = time.monotonic() + 28
    while time.monotonic() < until:
        if f"STATION T2 NATIVE {name}\n" in (output / "first.log").read_text():
            time.sleep(.55)
            return
        time.sleep(.08)
    raise RuntimeError(f"Native stage {name} timed out")


def window():
    return next(win for win in link.screen().root.query_tree().children
                if any(name in str(win.get_wm_class()).lower() for name in ("luanti", "minetest")))


def capture(name):
    win = window()
    box = win.get_geometry()
    pixels = win.get_image(0, 0, box.width, box.height, X.ZPixmap, 0xffffffff)
    Image.frombytes("RGB", (box.width, box.height), pixels.data, "raw", "BGRX").save(output / f"{name}.png")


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


stage("aim")
window().set_input_focus(X.RevertToParent, X.CurrentTime)
capture("station-aim")
click(button=3)
stage("controls")
capture("station-controls")
click((704, 319))
stage("canister")
capture("station-canister")
click((704, 364))
stage("disposal")
capture("station-disposal")
click((530, 424))
