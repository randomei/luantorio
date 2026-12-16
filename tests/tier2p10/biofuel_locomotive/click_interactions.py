"""Drive the native X11 client created by run_interactions.sh."""
from pathlib import Path
import os
import sys
import time

from PIL import Image
from Xlib import X, XK, display
from Xlib.ext import xtest


output = Path(sys.argv[1])
link = display.Display()


def wait_for(stage):
    deadline = time.monotonic() + (35 if stage == "craft_locomotive" else 14)
    while time.monotonic() < deadline:
        if f"BIOFUEL CLICKS {stage}\n" in (output / "server.log").read_text():
            return
        time.sleep(0.035)
    raise RuntimeError(f"Native stage {stage} timed out")


def window():
    return next(
        win for win in link.screen().root.query_tree().children
        if any(name in str(win.get_wm_class()).lower() for name in ("luanti", "minetest"))
    )


def capture(name):
    if os.environ.get("BIOFUEL_CAPTURE") != "1":
        return
    win = window()
    box = win.get_geometry()
    pixels = win.get_image(0, 0, box.width, box.height, X.ZPixmap, 0xffffffff)
    Image.frombytes("RGB", (box.width, box.height), pixels.data, "raw", "BGRX").save(output / (name + ".png"))


def key(name):
    code = link.keysym_to_keycode(XK.string_to_keysym(name))
    xtest.fake_input(link, X.KeyPress, code)
    link.sync()
    time.sleep(.045)
    xtest.fake_input(link, X.KeyRelease, code)
    link.sync()


def click(button=1, pos=None):
    if pos:
        absolute = link.screen().root.translate_coords(window(), *pos)
        xtest.fake_input(link, X.MotionNotify, x=absolute.x, y=absolute.y)
        link.sync()
        time.sleep(.045)
    xtest.fake_input(link, X.ButtonPress, button)
    link.sync()
    time.sleep(.07)
    xtest.fake_input(link, X.ButtonRelease, button)
    link.sync()


coal = os.environ.get("RAIL_TEST_COAL_ENGINE") == "true"
wait_for("craft_locomotive" if coal else "craft_engine")
time.sleep(.4)
window().set_input_focus(X.RevertToParent, X.CurrentTime)
key("i")
time.sleep(.35)
if not coal:
    capture("craft_engine")
    click(pos=(700, 248))
    click(pos=(318, 474))
    wait_for("craft_locomotive")
    time.sleep(.25)
capture("craft_locomotive")
click(pos=(700, 248))
click(pos=(318, 474))
wait_for("crafted")
key("Escape")
time.sleep(.35)

wait_for("endpoint_a")
click(3)
wait_for("endpoint_b")
time.sleep(.35)
click(3)
time.sleep(.45)
capture("commission")
click(pos=(325, 525))
wait_for("commissioned")
key("Escape")
time.sleep(.35)
click(3)

wait_for("projection")
time.sleep(.45)
capture("projection")
click(3)
time.sleep(.4)
capture("operation")
click(pos=(666, 501))
click(pos=(326, 371))
click(pos=(326, 603))
click(pos=(315, 546))
wait_for("refueled_once")
click(pos=(315, 546))
wait_for("refueled_twice")
time.sleep(.25)
capture("refueled")
click(pos=(315, 501))
wait_for("moving")
click(pos=(431, 501))
wait_for("stopped")
click(pos=(548, 501))
wait_for("reversed")
click(pos=(440, 546))
wait_for("recovered")
click(pos=(580, 546))
time.sleep(.35)
capture("dispose")
click(pos=(337, 340))
wait_for("discarded")
click(pos=(580, 546))
wait_for("PASS")
