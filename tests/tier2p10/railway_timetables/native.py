"""Send X11 input to the live Luanti client in the timetable fixture."""
from pathlib import Path
import sys
import time

from PIL import Image
from Xlib import X, XK, display
from Xlib.ext import xtest


output = Path(sys.argv[1])
link = display.Display()


def wait_for(stage):
    deadline = time.monotonic() + 30
    while time.monotonic() < deadline:
        if f"TIMETABLE NATIVE {stage}\n" in (output / "first.log").read_text():
            time.sleep(.4)
            return
        time.sleep(.05)
    raise RuntimeError(f"Native stage {stage} timed out")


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
    time.sleep(.045)


def click(position=None, button=1):
    if position:
        point = link.screen().root.translate_coords(window(), *position)
        xtest.fake_input(link, X.MotionNotify, x=point.x, y=point.y)
        link.sync()
        time.sleep(.08)
    xtest.fake_input(link, X.ButtonPress, button)
    link.sync()
    time.sleep(.08)
    xtest.fake_input(link, X.ButtonRelease, button)
    link.sync()


wait_for("station")
window().set_input_focus(X.RevertToParent, X.CurrentTime)
capture("station")
click((700, 304))
wait_for("editor")
capture("editor")
click((360, 250))
for character in "Native timetable":
    if character.isupper():
        shift = link.keysym_to_keycode(XK.string_to_keysym("Shift_L"))
        xtest.fake_input(link, X.KeyPress, shift)
        key(character.lower())
        xtest.fake_input(link, X.KeyRelease, shift)
    else:
        key(character if character != " " else "space")
click((844, 250))
wait_for("look_at_engine")
capture("aim")
click(button=3)
wait_for("locomotive")
capture("locomotive")
click((700, 515))
wait_for("route")
capture("route")
click((742, 356))
wait_for("start_ready")
capture("assigned")
click((334, 525))
