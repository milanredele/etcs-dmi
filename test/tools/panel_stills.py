#!/usr/bin/env python3
"""The DMI's picture on the ESP32-P4 kit's panel as still pictures, enlarged
3:2 by the nearest DMI pixel (as the box does) and by area, to compare by eye:

    test/tools/panel_stills.py [name ...]    # into obj/panel-stills/

Needs the host's build (gprbuild -P etcsdmi.gpr). A name is a golden of
test/golden (any of them; without names, PICTURES below): its frame is
test/golden/<name>.actual, written by `DUMP=1 obj/dmi_test` (run here when
one is missing or not the golden's), and checked against the golden's
SHA-256. The panel's frame is ESP32P4_Panel's own, line by line
(`obj/esp32p4_panel_test --pictures`, which also checks it against a second
derivation); nothing is enlarged here. For each name:

    <name>-panel-nearest.png, -panel-area.png    720 x 1280, as the panel has it
    <name>-driver-nearest.png, -driver-area.png  1280 x 720, as the driver sees it
    <name>-crop-1.png, -crop-2.png               two parts three times larger,
                                                 not smoothed: nearest left, area right

and index.html, which shows them in pairs (no script, nothing fetched)."""
import hashlib, html, os, shutil, struct, subprocess, sys, zlib

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
GOLDEN = os.path.join(ROOT, "test", "golden")
OUT = os.path.join(ROOT, "obj", "panel-stills")
PANEL_TEST = os.path.join(ROOT, "obj", "esp32p4_panel_test")
PW, PH = 720, 1280          # the panel
CW, CH = 200, 150           # a crop, in the panel's pixels
ZOOM, GAP = 3, 12

# name: what it shows, then two crops (what, the DMI pixel at their top left)
PICTURES = {
    "planning_fs": ("Full Supervision: the speed dial and the planning area",
                    ("the dial's figures, scale and hook", 180, 20),
                    ("the planning area's distances and symbols", 334, 15)),
    "px_dial_180_ovs": ("Overspeed: the orange pointer and arc",
                        ("the pointer and the dial's figures", 90, 60),
                        ("the arc and its hook", 170, 20)),
    "px_dial_250_ints": ("Intervention: the red pointer and arc",
                         ("the speed in the pointer", 130, 130),
                         ("the arc and its hook", 170, 20)),
    "px_dial_400_tsm": ("Target speed monitoring: the yellow and the grey arc",
                        ("the dial's figures and scale", 60, 90),
                        ("the distance bar and the arc", 0, 70)),
    "startup_train_data_filled": ("Train data entry: the keyboard and the echo texts",
                                  ("the input fields", 460, 15),
                                  ("the keyboard's borders", 334, 215)),
    "main_window": ("The Main window: a menu's buttons",
                    ("the buttons' texts", 334, 60),
                    ("the buttons' borders", 440, 110)),
    "messages_full": ("A full list of text messages",
                      ("the messages", 54, 365),
                      ("the scroll buttons", 250, 365)),
    "ss_mode_os": ("On Sight: the mode's symbol and text messages",
                   ("the text messages", 54, 365),
                   ("the mode's symbol", 240, 240)),
    "evc_link_lost": ("The link to the on-board lost: the failure's symbol, "
                      "no pointer",
                      ("the dial without its pointer", 90, 60),
                      ("the failure's symbol", 240, 240)),
}


def chunk(tag, data):
    return (struct.pack(">I", len(data)) + tag + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff))


def write_png(path, rows, width):
    """rows: each width * 3 bytes, red first"""
    raw = b"".join(b"\0" + bytes(r) for r in rows)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n"
                + chunk(b"IHDR", struct.pack(">IIBBBBB", width, len(rows),
                                             8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def read_ppm(path):
    """The panel's frame as rows of pixels, each three bytes"""
    data = open(path, "rb").read()
    head = b"P6\n%d %d\n255\n" % (PW, PH)
    if not data.startswith(head) or len(data) != len(head) + PW * PH * 3:
        sys.exit(f"{path}: not a {PW} x {PH} PPM file")
    data = data[len(head):]
    return [[data[(y * PW + x) * 3:(y * PW + x) * 3 + 3] for x in range(PW)]
            for y in range(PH)]


def turned_back(panel):
    """The panel's picture as the driver sees it: the placement's clockwise
    quarter turn has the DMI's top edge at the panel's right edge, so the
    panel's last column is the first row"""
    return [[panel[y][x] for y in range(PH)] for x in range(PW - 1, -1, -1)]


def crop_pair(nearest, area, x, y, path):
    """The same part of both pictures from the DMI pixel (x, y) on, each
    panel pixel ZOOM x ZOOM, a white gap between"""
    left = min(160 + x * 3 // 2, PH - CW)   # the picture starts at 160
    top = min(y * 3 // 2, PW - CH)
    rows = []
    for r in range(top, top + CH):
        row = b"".join(p * ZOOM for p in nearest[r][left:left + CW])
        row += b"\xff\xff\xff" * GAP
        row += b"".join(p * ZOOM for p in area[r][left:left + CW])
        rows += [row] * ZOOM
    write_png(path, rows, 2 * CW * ZOOM + GAP)


def golden(name):
    try:
        with open(os.path.join(GOLDEN, name + ".sha256")) as f:
            return f.read().split()[0]
    except OSError:
        sys.exit(f"{name}: no golden of that name in test/golden")


def is_golden(name):
    try:
        with open(os.path.join(GOLDEN, name + ".actual"), "rb") as f:
            return hashlib.sha256(f.read()).hexdigest() == golden(name)
    except OSError:
        return False


def make(name):
    work = os.path.join(OUT, "work", name)
    os.makedirs(work)
    run = subprocess.run([PANEL_TEST, "--pictures",
                          os.path.join(GOLDEN, name + ".actual"), work],
                         capture_output=True, text=True)
    if run.returncode != 0:
        sys.exit(f"{name}: obj/esp32p4_panel_test failed\n{run.stdout}")
    seen = {}
    for kind, ppm in (("nearest", "panel_3to2.ppm"),
                      ("area", "panel_3to2_area.ppm")):
        panel = read_ppm(os.path.join(work, ppm))
        seen[kind] = turned_back(panel)
        write_png(os.path.join(OUT, f"{name}-panel-{kind}.png"),
                  [b"".join(r) for r in panel], PW)
        write_png(os.path.join(OUT, f"{name}-driver-{kind}.png"),
                  [b"".join(r) for r in seen[kind]], PH)
    for i, (_, x, y) in enumerate(crops(name), 1):
        crop_pair(seen["nearest"], seen["area"], x, y,
                  os.path.join(OUT, f"{name}-crop-{i}.png"))
    print(f"{name}: written")


def crops(name):
    return PICTURES[name][1:] if name in PICTURES else (
        ("the left part", 100, 100), ("the right part", 334, 15))


def index(names):
    page = ["""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<title>The panel's picture: nearest pixel and by area</title>
<style>
body { font: 15px/1.5 sans-serif; margin: 24px; background: #ddd; color: #111 }
img { display: block; image-rendering: pixelated }
figure { margin: 0 0 16px } figcaption { margin: 0 0 4px }
.pair { display: flex; gap: 16px } .pair figure { flex: none }
</style></head><body>
<h1>The DMI's picture on the 720 x 1280 panel</h1>
<p>Nearest: each panel pixel has the colour of the DMI pixel under its centre
(as the box draws today). By area: each panel pixel is the mean of the DMI
pixels it covers. One image pixel is one CSS pixel: on a display with a pixel
ratio of 2 set the browser's zoom to 50 % to see one screen pixel for each.
The panel's own pixel is 0.121 mm, so on most screens the picture is larger
here than on the glass.</p>
<ul>"""]
    page += [f'<li><a href="#{n}">{html.escape(title(n))}</a></li>' for n in names]
    page.append("</ul>")
    for n in names:
        page.append(f'<h2 id="{n}">{html.escape(title(n))} '
                    f"<small>({n})</small></h2>")
        for i, (what, _, _) in enumerate(crops(n), 1):
            page.append(f"<figure><figcaption>Three times larger, "
                        f"{html.escape(what)}: nearest left, by area right"
                        f'</figcaption><img src="{n}-crop-{i}.png" alt="">'
                        "</figure>")
        page.append('<div class="pair">')
        for kind, text in (("nearest", "Nearest"), ("area", "By area")):
            page.append(f"<figure><figcaption>{text}, as the driver sees it; "
                        f'<a href="{n}-panel-{kind}.png">as the panel has it'
                        f"</a></figcaption>"
                        f'<img src="{n}-driver-{kind}.png" '
                        f'width="{PH}" height="{PW}" alt=""></figure>')
        page.append("</div>")
    page.append("</body></html>\n")
    with open(os.path.join(OUT, "index.html"), "w", encoding="utf-8") as f:
        f.write("\n".join(page))


def title(name):
    return PICTURES[name][0] if name in PICTURES else name


def main():
    names = sys.argv[1:] or list(PICTURES)
    if any(n.startswith("-") for n in names):
        sys.exit(__doc__)
    for n in names:
        golden(n)
    if not os.access(PANEL_TEST, os.X_OK):
        sys.exit("no obj/esp32p4_panel_test: build the host project first "
                 "(gprbuild -P etcsdmi.gpr)")
    if not all(is_golden(n) for n in names):
        print("writing the DMI's frames (DUMP=1 obj/dmi_test)")
        subprocess.run([os.path.join(ROOT, "obj", "dmi_test")], cwd=ROOT,
                       env=dict(os.environ, DUMP="1"),
                       stdout=subprocess.DEVNULL)
    for n in names:
        if not is_golden(n):
            sys.exit(f"test/golden/{n}.actual is not the golden's frame")
    shutil.rmtree(OUT, ignore_errors=True)
    os.makedirs(OUT)
    for n in names:
        make(n)
    shutil.rmtree(os.path.join(OUT, "work"))
    index(names)
    print(f"open {os.path.join(OUT, 'index.html')}")


main()
