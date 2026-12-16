"""Exercise the stock Luanti inventory GUI through X11, without captures."""

from pathlib import Path
import time
import sys

from Xlib import X, XK, display
from Xlib.ext import xtest


log = Path(sys.argv[1]) / "server.log"
link = display.Display()


def wait_for(stage):
    deadline = time.monotonic() + 16
    while time.monotonic() < deadline:
        if f"MINECART STEP {stage}\n" in log.read_text():
            return
        time.sleep(.045)
    raise RuntimeError(f"Native stage {stage} timed out")


def click(button=1, pos=None, shift=False):
    if pos:
        absolute = link.screen().root.translate_coords(window, *pos)
        xtest.fake_input(link, X.MotionNotify, x=absolute.x, y=absolute.y)
        link.sync()
        time.sleep(.045)
    if shift:
        xtest.fake_input(link, X.KeyPress, link.keysym_to_keycode(XK.string_to_keysym("Shift_L")))
    xtest.fake_input(link, X.ButtonPress, button)
    link.sync()
    time.sleep(.07)
    xtest.fake_input(link, X.ButtonRelease, button)
    if shift:
        xtest.fake_input(link, X.KeyRelease, link.keysym_to_keycode(XK.string_to_keysym("Shift_L")))
    link.sync()
    time.sleep(.15)


def key(name):
    code = link.keysym_to_keycode(XK.string_to_keysym(name))
    xtest.fake_input(link, X.KeyPress, code)
    link.sync()
    time.sleep(.08)
    xtest.fake_input(link, X.KeyRelease, code)
    link.sync()
    time.sleep(.35)


wait_for("CRAFT_T1")
time.sleep(.5)
window = next(win for win in link.screen().root.query_tree().children
              if any(name in str(win.get_wm_class()).lower() for name in ("luanti", "minetest")))
window.set_input_focus(X.RevertToParent, X.CurrentTime)
key("i")
for current, following in (("CRAFT_T1", "CRAFT_T2"), ("CRAFT_T2", "CRAFT_PLACE"), ("CRAFT_PLACE", "PLACE")):
    wait_for(current)
    time.sleep(.28)
    click(pos=(700, 248))
    click(pos=(318, 474))
    wait_for(following)
key("Escape")
click(3)
wait_for("OPEN")
time.sleep(.35)
click(3)
time.sleep(.45)

# Centers of the native inventory lists at this client's fixed resolution.
p1, p2, p3 = (320, 355), (386, 355), (452, 355)
c1, c3, c8 = (320, 280), (452, 280), (782, 280)
click(3, p1)
click(pos=c3)
wait_for("SPLIT")
click(pos=p2, shift=True)
wait_for("SHIFT_IN")
click(pos=p3)
click(pos=c1)
wait_for("SWAP")
key("Escape")
click(3)
click(pos=c3)
click(pos=c8)
wait_for("MOVE")
click(pos=c8, shift=True)
wait_for("SHIFT_OUT")
click(pos=c1, shift=True)
wait_for("FULL_PLAYER")
time.sleep(.12)
click(pos=c1, shift=True)
wait_for("ROLLBACK")
key("Escape")
key("q")
wait_for("DROPPED")
click(3)
wait_for("COUPLED")
time.sleep(.35)
click(3)
click(pos=(448 if "UNCOUPLE_FRONT" in log.read_text() else 652, 411))
wait_for("RETRIEVE")
time.sleep(.35)
click(3)
for y in (202, 189, 215):
    if "MINECART PASS" in log.read_text():
        break
    click(pos=(746, y))
