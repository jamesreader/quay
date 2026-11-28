#!/usr/bin/env python3
# Virtual absolute pointer: vptr.py W H "move x y" "glide x1 y1 x2 y2 n" "down" "up" "click" "rclick" "key N" "sleep s"
import fcntl, os, struct, sys, time
UI_SET_EVBIT, UI_SET_KEYBIT, UI_SET_ABSBIT, UI_DEV_CREATE, UI_DEV_DESTROY = 0x40045564, 0x40045565, 0x40045567, 0x5501, 0x5502
W, H = float(sys.argv[1]), float(sys.argv[2]); M = 65535
fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
for ev in (1, 3): fcntl.ioctl(fd, UI_SET_EVBIT, ev)
for k in (0x110, 0x111, *range(1, 128)): fcntl.ioctl(fd, UI_SET_KEYBIT, k)  # buttons + the main keyboard
for a in (0, 1): fcntl.ioctl(fd, UI_SET_ABSBIT, a)
mx = [0] * 64; mx[0] = M; mx[1] = M
os.write(fd, struct.pack("80sHHHHI", b"quay-test-pointer", 3, 1, 1, 1, 0) + struct.pack("64i", *mx) + struct.pack("64i", *([0] * 64)) * 3)
fcntl.ioctl(fd, UI_DEV_CREATE); time.sleep(1.0)
def e(t, c, v): os.write(fd, struct.pack("llHHi", 0, 0, t, c, v))
def mv(x, y): e(3, 0, int(x / W * M)); e(3, 1, int(y / H * M)); e(0, 0, 0)
def btn(b, v): e(1, b, v); e(0, 0, 0)
for cmd in sys.argv[3:]:
    a = cmd.split()
    if a[0] == "move": mv(float(a[1]), float(a[2]))
    elif a[0] == "glide":
        x1, y1, x2, y2, n = map(float, a[1:6])
        for i in range(int(n) + 1): mv(x1 + (x2 - x1) * i / n, y1 + (y2 - y1) * i / n); time.sleep(0.02)
    elif a[0] == "down": btn(0x110, 1)
    elif a[0] == "up": btn(0x110, 0)
    elif a[0] == "click": btn(0x110, 1); time.sleep(0.05); btn(0x110, 0)
    elif a[0] == "rclick": btn(0x111, 1); time.sleep(0.05); btn(0x111, 0)
    elif a[0] == "key": k = int(a[1]); btn(k, 1); time.sleep(0.08); btn(k, 0)
    elif a[0] == "sleep": time.sleep(float(a[1]))
    time.sleep(0.05)
fcntl.ioctl(fd, UI_DEV_DESTROY); os.close(fd)
