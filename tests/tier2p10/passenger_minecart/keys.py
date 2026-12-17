"""Exercise passenger controls and independent look through an X11 Luanti client."""
from pathlib import Path
import sys
import time

from Xlib import X, XK, display
from Xlib.ext import xtest


log = Path(sys.argv[1])
pid = int(sys.argv[2])
link = display.Display()


def wait_for(stage):
    deadline = time.monotonic() + 20
    while time.monotonic() < deadline:
        if f"PASSENGER {stage}\n" in log.read_text():
            return
        time.sleep(.045)
    raise RuntimeError(f"Native stage {stage} timed out")


def key(name, pressed):
    code = link.keysym_to_keycode(XK.string_to_keysym(name))
    xtest.fake_input(link, X.KeyPress if pressed else X.KeyRelease, code)
    link.sync()


def press(*names, duration=.18):
    for name in names:
        key(name, True)
    time.sleep(duration)
    for name in reversed(names):
        key(name, False)
    time.sleep(.25)


wait_for("CONTROL_READY")
atom = link.intern_atom("_NET_WM_PID")
root = link.screen().root
window = next(window for window in root.query_tree().children
              if (value := window.get_full_property(atom, X.AnyPropertyType)) and value.value[0] == pid)
window.configure(stack_mode=X.Above)
window.set_input_focus(X.RevertToParent, X.CurrentTime)
link.sync()
time.sleep(.4)
xtest.fake_input(link, X.ButtonPress, 3)
time.sleep(.12)
xtest.fake_input(link, X.ButtonRelease, 3)
link.sync()
wait_for("CONTROL_CLICK_MENU")
center = root.translate_coords(window, 360, 240)
time.sleep(.25)
# Center of the Locomotive button with the fixture's 720×480 client.
xtest.fake_input(link, X.MotionNotify, x=center.x + 153, y=center.y + 89)
link.sync()
time.sleep(.12)
xtest.fake_input(link, X.ButtonPress, 1)
link.sync()
time.sleep(.12)
xtest.fake_input(link, X.ButtonRelease, 1)
link.sync()
wait_for("CONTROL_LOCOMOTIVE_MENU")
press("Escape")
press("Shift_L")
press("space")
press("e", "space", duration=.22)
xtest.fake_input(link, X.MotionNotify, x=center.x + 98, y=center.y)
link.sync()
time.sleep(.25)
press("e")
wait_for("CONTROL_MENU")
press("Escape")
press("e", "space", duration=.68)
wait_for("PASS native camera, Aux1 menu, single-key and short-chord rejection, and held-chord exit")
