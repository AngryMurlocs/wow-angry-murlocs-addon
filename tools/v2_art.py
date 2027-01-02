"""Builds Media/V2/*.tga from the 2.0 design. Not part of the package.

Run from the repo root: python tools/v2_art.py
Needs Pillow. Shapes are drawn at 4x and scaled down; the small
control signs are white and get their colour in the game, the picture icons come from
v2_icons.py with their own colours.
"""
import math, re
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter
from v2_icons import PICTURES, picture

OUT = "Media/V2/"
SS = 4

def save(img, name, size):
    img.resize(size, Image.LANCZOS).save(OUT + name + ".tga", orientation=1)

def dashed(d, pts, fill, width, dash, gap):
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        n = math.hypot(x1 - x0, y1 - y0)
        t = 0
        while t < n:
            e = min(t + dash, n)
            d.line([(x0 + (x1 - x0) * t / n, y0 + (y1 - y0) * t / n),
                    (x0 + (x1 - x0) * e / n, y0 + (y1 - y0) * e / n)], fill=fill, width=width)
            t += dash + gap

def stroke(d, pts, fill, width):
    width = round(width)
    d.line(pts, fill=fill, width=width, joint="curve")
    r = width / 2
    for x, y in pts:
        d.ellipse([x - r, y - r, x + r, y + r], fill=fill)

def banner():
    s = SS
    img = Image.new("RGBA", (264 * s, 812 * s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    p = lambda x, y: ((x + 12) * s, y * s)
    shape = [p(6, 16), p(234, 16), p(234, 722), p(120, 802), p(6, 722)]
    d.polygon(shape, fill="#a3161b")
    d.rectangle([p(6, 16), p(234, 40)], fill="#6d0d12")
    stroke(d, shape + shape[:1], "#14100e", 12 * s)
    dashed(d, shape + shape[:1], "#d9bd8b", int(1.5 * s), 7 * s, 5 * s)
    d.rounded_rectangle([p(-10, 4), p(250, 24)], 5 * s, fill="#5b3420")
    d.rounded_rectangle([p(-10, 4), p(250, 11)], 3.5 * s, fill="#855233")
    for x, y in ((6, 50), (234, 50), (120, 800)):
        (cx, cy), r = p(x, y), 4 * s
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill="#8a6328")
        d.ellipse([cx - r * 0.7, cy - r * 0.8, cx + r * 0.5, cy + r * 0.4], fill="#d9b15e")
    for x in (18, 77, 137, 196):
        d.rectangle([p(x, 0), p(x + 26, 42)], fill="#14100e")
        dashed(d, [p(x + 4, 5), p(x + 4, 38), p(x + 22, 38), p(x + 22, 5)], "#d9bd8b", int(1.5 * s), 5 * s, 4 * s)
    save(img, "Banner", (512, 1024))

def head():
    img = Image.open("docs/design-v2/logo-head.webp").convert("RGBA")
    img = img.crop(img.getchannel("A").point(lambda a: 255 if a > 40 else 0).getbbox())
    print("head aspect (used in UI/Window.lua)", img.width / img.height)
    save(img, "Head", (256, 256))
    face = img
    # Minimap button: shown at 18 to 36 pixels, so a small square texture, a thicker dark
    # outline and stronger colours. The margin survives button bags that crop 5 percent.
    h = 560
    small = img.resize((round(h * img.width / img.height), h), Image.LANCZOS)
    small = ImageEnhance.Brightness(ImageEnhance.Color(small).enhance(1.2)).enhance(1.2)
    out = Image.new("RGBA", (640, 640), (20, 16, 14, 0))
    out.paste(small, ((640 - small.width) // 2, (640 - h) // 2), small)
    edge = Image.new("RGBA", out.size, "#14100e")
    edge.putalpha(out.getchannel("A").point(lambda a: 255 if a > 128 else 0).filter(ImageFilter.MaxFilter(21)))
    edge.alpha_composite(out)
    save(edge, "Minikopf", (64, 64))
    return face

def lettering():
    """The name as on the guild banner: cream leather with a dark edge."""
    shape = Image.open("docs/design-v2/schriftzug.png").convert("L")
    pad = 24
    mask = Image.new("L", (shape.width + 2 * pad, shape.height + 2 * pad), 0)
    mask.paste(shape, (pad, pad))
    print("lettering aspect (used in UI/Window.lua)", mask.width / mask.height)
    img = Image.new("RGBA", mask.size, "#14100e")
    img.putalpha(mask.filter(ImageFilter.MaxFilter(25)).filter(ImageFilter.GaussianBlur(2)))
    low = Image.new("RGBA", mask.size, "#c9ad7c")
    low.putalpha(mask)
    img.alpha_composite(low)
    top = Image.new("RGBA", mask.size, "#f6e8cc")
    top.putalpha(mask.crop((0, 7, mask.width, mask.height + 7)).filter(ImageFilter.GaussianBlur(1)))
    face = Image.new("RGBA", mask.size, (0, 0, 0, 0))
    face.paste(top, (0, 0), mask)
    img.alpha_composite(face)
    save(img, "Schriftzug", (512, 256))

def horde():
    """The sign at the tip of the guild banner: black leather with a seam."""
    def curve(a, b, c):
        return [tuple((1 - t) ** 2 * p + 2 * t * (1 - t) * q + t * t * r for p, q, r in zip(a, b, c))
                for t in (k / 16 for k in range(17))]
    right = [(0, 75), (178, 212), (269, 170), (263, 262), (367, 395)]
    right += curve((367, 395), (210, 445), (256, 545)) + [(281, 560), (381, 500), (281, 700)]
    right += curve((281, 700), (110, 560), (106, 790)) + [(125, 842), (166, 840), (41, 1068)]
    inner = [(34, 850)] + curve((34, 780), (50, 700), (120, 610)) + curve((120, 610), (230, 470), (120, 320)) + [(0, 255)]
    half = right + inner
    shape = Image.new("L", (1200, 1200), 0)
    d = ImageDraw.Draw(shape)
    for side in (1, -1):
        d.polygon([(600 + side * x, y + 28) for x, y in half], fill=255)
    d.polygon([(600, 406), (689, 500), (600, 613), (511, 500)], fill=255)
    seam = Image.new("RGBA", shape.size, "#d9bd8b")
    outer, innr = shape.filter(ImageFilter.MinFilter(25)), shape.filter(ImageFilter.MinFilter(37))
    from PIL import ImageChops
    seam.putalpha(ImageChops.subtract(outer, innr).point(lambda a: a * 6 // 10))
    img = Image.new("RGBA", shape.size, "#14100e")
    img.putalpha(shape)
    img.alpha_composite(seam)
    save(img, "Horde", (256, 256))

def rounded(name, radius):
    img = Image.new("RGBA", (32 * 8, 32 * 8), (255, 255, 255, 0))
    ImageDraw.Draw(img).rounded_rectangle([0, 0, 255, 255], radius * 8, fill="white")
    save(img, name, (32, 32))

ICONS = {
    "Suche": "C11 11 7 M16 16L21 21",
    "Zu": "M5 5L19 19 M19 5L5 19",
    "Play": "M7 4L19 12L7 20V4",
    "Runter": "M6 9L12 15L18 9",
    "Rechts": "M9 6L15 12L9 18",
    "Haken": "M4 12L10 18L20 6",
}

def icon(name, path):
    s = 16
    img = Image.new("RGBA", (24 * s, 24 * s), (255, 255, 255, 0))
    d = ImageDraw.Draw(img)
    tok = re.findall(r"[A-Z]|-?[\d.]+", path)
    i, cmd, pts = 0, None, []
    num = lambda: float(tok[i])
    def flush():
        if len(pts) > 1:
            stroke(d, [(x * s, y * s) for x, y in pts], "white", 2.8 * s)
    while i < len(tok):
        if tok[i].isalpha():
            cmd = tok[i]; i += 1
            if cmd == "Z":
                pts.append(pts[0]); continue
        if cmd == "M":
            flush(); pts = [(float(tok[i]), float(tok[i + 1]))]; i += 2
        elif cmd == "L":
            pts.append((float(tok[i]), float(tok[i + 1]))); i += 2
        elif cmd == "H":
            pts.append((float(tok[i]), pts[-1][1])); i += 1
        elif cmd == "V":
            pts.append((pts[-1][0], float(tok[i]))); i += 1
        elif cmd == "C" and not pts:  # circle: C x y r at the start of a path
            x, y, r = map(float, tok[i:i + 3]); i += 3
            stroke(d, [((x + r * math.cos(a / 32 * math.pi)) * s, (y + r * math.sin(a / 32 * math.pi)) * s)
                       for a in range(65)], "white", 2.8 * s)
        elif cmd == "C":
            x0, y0 = pts[-1]
            x1, y1, x2, y2, x3, y3 = map(float, tok[i:i + 6]); i += 6
            for k in range(1, 25):
                t = k / 24; u = 1 - t
                pts.append((u**3 * x0 + 3 * u * u * t * x1 + 3 * u * t * t * x2 + t**3 * x3,
                            u**3 * y0 + 3 * u * u * t * y1 + 3 * u * t * t * y2 + t**3 * y3))
    flush()
    # keep the colour white where transparent, so scaled edges stay clean
    alpha = img.getchannel("A")
    img = Image.new("RGBA", img.size, "white"); img.putalpha(alpha)
    save(img, "Icon" + name, (64, 64))

def wanted():
    s = 8
    img = Image.new("RGBA", (116 * s, 110 * s), "#4a3020")
    shape = Image.new("L", img.size, 0)
    d = ImageDraw.Draw(shape)
    d.rounded_rectangle([12 * s, 70 * s, 104 * s, 180 * s], 40 * s, fill=255)
    img.putalpha(shape)
    d = ImageDraw.Draw(img)
    d.ellipse([35 * s, 14 * s, 81 * s, 74 * s], fill="#6b4a33")
    arc = [(58 + 9 * math.cos(a / 24 * math.pi), 36 + 9 * math.sin(a / 24 * math.pi)) for a in range(-24, 7)]
    stroke(d, [(x * s, y * s) for x, y in arc + [(58, 48), (58, 53)]], "#ecd6a8", 5 * s)
    d.ellipse([55 * s, 59 * s, 61 * s, 65 * s], fill="#ecd6a8")
    save(img, "Gesucht", (128, 128))

def flag(face):
    """The guild banner in small for the notifications: only the head, in one picture so it stays sharp."""
    s = 8
    p = lambda x, y: (x * s, y * s)
    img = Image.new("RGBA", (112 * s, 150 * s), (20, 16, 14, 0))
    d = ImageDraw.Draw(img)
    shape = [p(13, 12), p(99, 12), p(99, 112), p(56, 142), p(13, 112)]
    d.polygon(shape, fill="#a3161b")
    d.rectangle([p(13, 12), p(99, 22)], fill="#6d0d12")
    stroke(d, shape + shape[:1], "#14100e", 8 * s)
    dashed(d, shape + shape[:1], "#d9bd8b", int(1.4 * s), 5 * s, 4 * s)
    d.rounded_rectangle([p(1, 4), p(111, 17)], 3.5 * s, fill="#5b3420")
    d.rounded_rectangle([p(1, 4), p(111, 9)], 2.5 * s, fill="#855233")
    for x, y in ((13, 27), (99, 27), (56, 140)):
        (cx, cy), r = p(x, y), 2.6 * s
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill="#8a6328")
        d.ellipse([cx - r * 0.7, cy - r * 0.8, cx + r * 0.5, cy + r * 0.4], fill="#d9b15e")
    for x in (17, 39, 61, 83):
        d.rectangle([p(x, 1), p(x + 12, 23)], fill="#14100e")
        dashed(d, [p(x + 2.5, 4), p(x + 2.5, 20), p(x + 9.5, 20), p(x + 9.5, 4)], "#d9bd8b", s, 3 * s, 2.5 * s)
    img.alpha_composite(face.resize((70 * s, 88 * s), Image.LANCZOS), (21 * s, 30 * s))
    save(img, "Fahne", (256, 256))

def spot():
    """Tour: bright frame around the lit place and the tip of the speech bubble."""
    s = 8
    img = Image.new("RGBA", (32 * s, 32 * s), (255, 255, 255, 0))
    ImageDraw.Draw(img).rounded_rectangle([0, 0, 32 * s - 1, 32 * s - 1], 10 * s, outline="white", width=4 * s)
    save(img, "Rahmen", (32, 32))
    img = Image.new("RGBA", (64 * s, 64 * s), (255, 255, 255, 0))
    ImageDraw.Draw(img).polygon([(32 * s, 0), (64 * s, 32 * s), (32 * s, 64 * s), (0, 32 * s)], fill="white")
    save(img, "Raute", (64, 64))

def show():
    """Opening show: rays and a soft glow behind the banner, white, coloured in the game."""
    import numpy as np
    y, x = np.mgrid[0:1024, 0:1024] - 511.5
    far, angle = np.hypot(x, y) / 512, np.arctan2(y, x)
    fade = np.clip(1 - far, 0, 1) * np.clip(far * 5, 0, 1)
    wedge = np.clip(np.cos(angle * 14) * 3 + 0.5, 0, 1)
    for name, alpha, size in (("Strahlen", wedge * fade, 512), ("Schein", np.clip(1 - far, 0, 1) ** 2, 256)):
        img = Image.new("RGBA", (1024, 1024), "white")
        img.putalpha(Image.fromarray((alpha * 255).astype("uint8")))
        save(img, name, (size, size))

def land():
    """Settings: a piece of made-up country behind the sample pins."""
    import random
    rnd = random.Random(7)
    w, h = 1024, 256
    def noise(cells):
        small = Image.new("L", (cells * 4, cells))
        small.putdata([rnd.randrange(256) for _ in range(cells * 4 * cells)])
        return small.resize((w, h), Image.BICUBIC)
    shape = Image.blend(noise(3), noise(9), 0.22)
    ramp = [(66, "#4f7f86"), (74, "#6f9a94"), (80, "#cdb987"), (128, "#a39a63"), (178, "#8f9257"), (256, "#9c8a5b")]
    img = Image.new("RGB", (w, h))
    px, src = img.load(), shape.load()
    from PIL import ImageColor
    colors = [next(ImageColor.getrgb(c) for top, c in ramp if v < top) for v in range(256)]
    for y in range(h):
        for x in range(w):
            px[x, y] = colors[src[x, y]]
    d = ImageDraw.Draw(img)
    for _ in range(170):
        x, y = rnd.randrange(w), rnd.randrange(h)
        if 128 < src[x, y] < 178:
            d.polygon([(x, y - 9), (x + 5, y + 3), (x - 5, y + 3)], fill="#55663a")
    dashed(d, [(0, 190), (150, 150), (330, 175), (520, 120), (720, 150), (880, 95), (1023, 120)], "#e4d3a4", 4, 14, 9)
    save(img.convert("RGBA"), "Landkarte", (512, 128))

show(); land(); spot(); wanted(); banner(); flag(head()); lettering(); horde(); rounded("Round", 8); rounded("Pill", 16)
for n, p in ICONS.items():
    icon(n, p)
for n in PICTURES:
    save(picture(n), "Icon" + n, (64, 64))
