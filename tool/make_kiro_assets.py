"""Draw the Mugen Pro mark (Kiro's, in mint with an M) into the launcher-icon, native-splash and status-bar PNGs.

    python -I tool/make_kiro_assets.py assets/logo

A second argument names the Android res directory the status-bar icon goes
to; without one it is android/app/src/main/res of this repository.

The geometry is the one KiroMark paints (lib/widget/ui/kiro_mark.dart), from
the 88 x 54 view box of docs/design/kiro-stitch/splash/code.html:

    sun      a half-disc of radius 28 centred on (44, 44), flat edge down
             (the SVG's two cubics are the usual approximation of that arc)
    M        M35 44 V28 H39.4 L44 35.6 L48.6 28 H53 V44 H48.8 V35.2
             L45.1 41.2 H42.9 L39.2 35.2 V44 Z  (Kiro had a K here)
    horizon  a 80 x 1.5 bar at (4, 45), corner radius 0.75

A mark "N px wide" is the whole 88-unit box scaled to N px. The ink does not
fill that box (it has 16 empty units above the sun and 7.5 under the
horizon), so each image centres the ink, not the box.

Each image is drawn at 4x and reduced, which is what gives the clean edges.

Written:
    kiro_icon.png              1024 x 1024, charcoal, mark 620 px wide.
                               Launcher icon (iOS, web, Android before 8).
    kiro_icon_foreground.png   1024 x 1024, transparent, mark 440 px wide.
                               Android adaptive-icon foreground, used with a
                               0% inset: the ink's diagonal is 428 px, inside
                               the 626 px safe circle (66 of 108 dp).
    kiro_splash.png            512 x 512, transparent, mark 352 px wide.
                               Native splash image (a 4x image: 88 dp wide).
    kiro_splash_android12.png  1152 x 1152, transparent, mark 352 px wide.
                               Android 12+ splash icon without a background:
                               the system shows the middle 768 px circle.
                               A 4x image, so the mark is 88 dp wide, the
                               width the Flutter splash draws it at.

    <res>/drawable-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_stat_kiro.png
                               24 dp (24, 36, 48, 72, 96 px), white on
                               transparent. The small icon of a notification:
                               Android keeps only its alpha, which is why the
                               launcher icon cannot do this job (it is an
                               adaptive icon with a solid background, so it
                               would be a filled shape, and Android 8.0
                               crashes on one). The sun with the K cut out of
                               it; the horizon is brought in to 64 units and
                               thickened to 4 with a 2.5 gap, because at this
                               size the design's 1.5-unit bar is under half a
                               dp. The drawing fills 22 of the 24 dp.
"""

import os
import sys

from PIL import Image, ImageDraw

MINT = (0x3E, 0xB4, 0x89, 0xFF)
CHARCOAL = (0x1D, 0x1D, 0x1F, 0xFF)
OFF_WHITE = (0xF5, 0xF5, 0xF7, 0xFF)
CLEAR = (0, 0, 0, 0)

VIEW_BOX_WIDTH = 88.0
SUN_CENTRE = (44.0, 44.0)
SUN_RADIUS = 28.0
K = [  # The M of Mugen Pro (the name K is kept from Kiro's script).
    (35, 44), (35, 28), (39.4, 28), (44, 35.6), (48.6, 28), (53, 28),
    (53, 44), (48.8, 44), (48.8, 35.2), (45.1, 41.2), (42.9, 41.2),
    (39.2, 35.2), (39.2, 44),
]
HORIZON = (4.0, 45.0, 84.0, 46.5)
HORIZON_RADIUS = 0.75

# The box the three shapes cover.
INK = (4.0, 16.0, 84.0, 46.5)

SUPERSAMPLE = 4

# The status-bar icon: the same sun and K over a shorter, thicker horizon.
STATUS_HORIZON = (12.0, 46.5, 76.0, 50.5)
STATUS_INK = (12.0, 16.0, 76.0, 50.5)
STATUS_DP = 24
STATUS_CONTENT_DP = 22
STATUS_SUPERSAMPLE = 16
STATUS_NAME = "ic_stat_kiro.png"
STATUS_DENSITIES = [
    ("mdpi", 24), ("hdpi", 36), ("xhdpi", 48), ("xxhdpi", 72), ("xxxhdpi", 96),
]
DEFAULT_RES_DIR = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
    "android", "app", "src", "main", "res",
)


def draw_mark(size, mark_width, background):
    """A size x size image with the mark, its ink centred."""
    big = size * SUPERSAMPLE
    scale = mark_width * SUPERSAMPLE / VIEW_BOX_WIDTH
    dx = big / 2 - scale * (INK[0] + INK[2]) / 2
    dy = big / 2 - scale * (INK[1] + INK[3]) / 2

    def x(u):
        return dx + u * scale

    def y(v):
        return dy + v * scale

    image = Image.new("RGBA", (big, big), background)
    draw = ImageDraw.Draw(image)

    cx, cy = SUN_CENTRE
    # Angles run clockwise from 3 o'clock, so 180 to 360 is the upper half.
    draw.chord(
        (x(cx - SUN_RADIUS), y(cy - SUN_RADIUS),
         x(cx + SUN_RADIUS), y(cy + SUN_RADIUS)),
        180, 360, fill=MINT,
    )
    draw.polygon([(x(u), y(v)) for u, v in K], fill=CHARCOAL)
    draw.rounded_rectangle(
        (x(HORIZON[0]), y(HORIZON[1]), x(HORIZON[2]), y(HORIZON[3])),
        radius=HORIZON_RADIUS * scale, fill=OFF_WHITE,
    )

    small = image.resize((size, size), Image.Resampling.LANCZOS)
    # An image on a solid background needs no alpha channel (iOS refuses one).
    return small.convert("RGB") if background[3] == 0xFF else small


def draw_status_icon(size):
    """A size x size white image whose alpha is the mark, the K cut out."""
    big = size * STATUS_SUPERSAMPLE
    ink_width = STATUS_INK[2] - STATUS_INK[0]
    scale = big * STATUS_CONTENT_DP / STATUS_DP / ink_width
    dx = big / 2 - scale * (STATUS_INK[0] + STATUS_INK[2]) / 2
    dy = big / 2 - scale * (STATUS_INK[1] + STATUS_INK[3]) / 2

    def x(u):
        return dx + u * scale

    def y(v):
        return dy + v * scale

    alpha = Image.new("L", (big, big), 0)
    draw = ImageDraw.Draw(alpha)

    # Pillow fills the right and bottom pixel of a box as well, so each box
    # stops one drawn pixel early: the 1 dp edge stays clear on every side.
    cx, cy = SUN_CENTRE
    draw.chord(
        (x(cx - SUN_RADIUS), y(cy - SUN_RADIUS),
         x(cx + SUN_RADIUS) - 1, y(cy + SUN_RADIUS) - 1),
        180, 360, fill=255,
    )
    draw.polygon([(x(u), y(v)) for u, v in K], fill=0)
    left, top, right, bottom = STATUS_HORIZON
    draw.rounded_rectangle(
        (x(left), y(top), x(right) - 1, y(bottom) - 1),
        radius=(bottom - top) / 2 * scale, fill=255,
    )

    # A box filter over whole blocks is each pixel's exact coverage, and
    # unlike Lanczos it leaves nothing outside the shape. The colour is white
    # everywhere, clear pixels included, so no edge is darkened.
    alpha = alpha.resize((size, size), Image.Resampling.BOX)
    icon = Image.new("RGBA", (size, size), (0xFF, 0xFF, 0xFF, 0))
    icon.putalpha(alpha)
    return icon


IMAGES = [
    ("kiro_icon.png", 1024, 620, CHARCOAL),
    ("kiro_icon_foreground.png", 1024, 440, CLEAR),
    ("kiro_splash.png", 512, 352, CLEAR),
    ("kiro_splash_android12.png", 1152, 352, CLEAR),
]


def main(argv):
    if len(argv) not in (2, 3):
        print("usage: python -I tool/make_kiro_assets.py <out_dir> [<res_dir>]")
        return 2
    out_dir = argv[1]
    res_dir = argv[2] if len(argv) == 3 else DEFAULT_RES_DIR
    for directory in (out_dir, res_dir):
        if not os.path.isdir(directory):
            print("not a directory: " + directory)
            return 2
    for name, size, mark_width, background in IMAGES:
        path = os.path.join(out_dir, name)
        draw_mark(size, mark_width, background).save(path, optimize=True)
        print("%s  %d x %d, mark %d px wide" % (path, size, size, mark_width))
    for density, size in STATUS_DENSITIES:
        folder = os.path.join(res_dir, "drawable-" + density)
        os.makedirs(folder, exist_ok=True)
        path = os.path.join(folder, STATUS_NAME)
        draw_status_icon(size).save(path, optimize=True)
        print("%s  %d x %d" % (path, size, size))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
