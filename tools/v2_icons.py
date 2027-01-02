"""The picture icons of the 2.0 design: cream leather with a black edge, like the
lettering on the guild banner. Used by v2_art.py, not part of the package.

Each icon is a list of parts from back to front: (path, colour[, turn in degrees]),
on a 48x48 grid. Colour INK cuts a black detail into the parts below.
"""
import math, re
from PIL import Image, ImageChops, ImageDraw, ImageFilter

S, N = 16, 48 * 16
INK, CREAM, TAN, BROWN = "#14100e", "#f6e8cc", "#e2cb9c", "#c9ad7c"

def _gear():
    pts = []
    for k in range(8):
        for turn, r in ((-15, 14.5), (-10, 20.5), (10, 20.5), (15, 14.5)):
            a = math.radians(k * 45 + turn)
            pts.append("%.2f %.2f" % (24 + r * math.cos(a), 24 + r * math.sin(a)))
    return "M" + " L".join(pts) + "Z"

PICTURES = {
    "Start": [("M11 23 L24 12 L37 23 V42 H11Z", CREAM), ("M24 4 L46 23 L40 29 L24 15 L8 29 L2 23Z", CREAM),
              ("M20 42 V33 C20 28 28 28 28 33 V42Z", INK)],
    "Gilde": [("M24 41 C24 30 28 27 34 27 C41 27 46 31 46 41Z", BROWN), ("O34 16 8.5", BROWN),
              ("M2 45 C2 33 8 29 18 29 C28 29 34 33 34 45Z", CREAM), ("O18 16 11", CREAM)],
    "Werkstatt": [("M21 16 H27 V46 H21Z", TAN, 42), ("M8 3 H33 L41 9 V19 H8Z", CREAM, 42),
                  ("M13 3 H15.6 V19 H13Z", INK, 42)],
    "Wanted": [("M21 1 H27 V47 H21Z", CREAM), ("M1 21 V27 H47 V21Z", CREAM), ("O24 24 17.5", CREAM),
               ("O24 24 11", CREAM), ("O24 24 5", CREAM)],
    "Bank": [("M4 22 C4 11 9 7 16 7 H32 C39 7 44 11 44 22Z", TAN), ("M4 22 H44 V41 H4Z", "#dcc597"),
             ("M10 8.5 L15 7 V41 H10Z", CREAM), ("M33 7 L38 8.5 V41 H33Z", CREAM), ("M4 20.8 H44 V23.4 H4Z", INK),
             ("M19 18 H29 V30 H19Z", CREAM), ("O24 23 2", INK), ("M23 23 H25 V28 H23Z", INK)],
    "Optionen": [(_gear(), CREAM), ("O24 24 6.5", INK)],
    "Auf": [("M24 3 L44 23 H33 V44 H15 V23 H4Z", CREAM)],
    "Tod": [("M24 3 C37 3 44 11 44 21 C44 28 41 32 36 34 V44 H12 V34 C7 32 4 28 4 21 C4 11 11 3 24 3Z", CREAM),
            ("O16 21 5", INK), ("O32 21 5", INK), ("M24 26 L27 32 H21Z", INK), ("M18.8 37 H21 V44 H18.8Z", INK),
            ("M27 37 H29.2 V44 H27Z", INK)],
    "Glocke": [("O24 40 5", TAN), ("O24 6 4", TAN),
               ("M24 6 C34 6 38 13 38 21 C38 29 40 32 44 37 H4 C8 32 10 29 10 21 C10 13 14 6 24 6Z", CREAM),
               ("M8.5 29.5 H39.5 L40.3 31.8 H7.7Z", INK)],
    "Karte": [("M3 9 L17 4 V39 L3 44Z", CREAM), ("M17 4 L31 9 V44 L17 39Z", TAN), ("M31 9 L45 4 V39 L31 44Z", CREAM),
              ("M8 30 L11 28 L13 31 L10 33Z", INK), ("M21 25 L25 26 L24.5 29 L20.5 28Z", INK),
              ("M34 15 L36.4 13 L38.5 16 L40.8 13 L43 15 L40.4 18.5 L43 22 L40.8 24 L38.5 21 L36.4 24 L34 22 L36.7 18.5Z", INK)],
    "Sprechen": [("M14 32 H27 L14 45Z", CREAM), ("M10 5 H38 C43 5 46 8 46 13 V27 C46 32 43 35 38 35 H10 C5 35 2 32 2 27 V13 C2 8 5 5 10 5Z", CREAM),
                 ("O14 20 3", INK), ("O24 20 3", INK), ("O34 20 3", INK)],
    "Tank": [("M24 2 L42 8 V23 C42 34 34 42 24 46 C14 42 6 34 6 23 V8Z", TAN),
             ("M24 9 L35 13 V23 C35 31 30 36 24 39 C18 36 13 31 13 23 V13Z", CREAM)],
    "Heiler": [("M17 4 H31 V17 H44 V31 H31 V44 H17 V31 H4 V17 H17Z", CREAM)],
    "Schaden": [("M20.8 34 H27.2 V45 H20.8Z", TAN, 45), ("M24 -6 L29 1 V31 H19 V1Z", CREAM, 45),
                ("M23.2 3 H24.8 V29 H23.2Z", INK, 45), ("M12 29 H36 V35 H12Z", CREAM, 45), ("O24 47 4", CREAM, 45)],
}

def _outlines(path, turn):
    tok = re.findall(r"[A-Z]|-?[\d.]+", path)
    i, cmd, cur, out = 0, None, [], []
    while i < len(tok):
        if tok[i].isalpha():
            cmd = tok[i]; i += 1
            if cmd == "Z":
                continue
        n = {"M": 2, "L": 2, "H": 1, "V": 1, "O": 3, "C": 6}[cmd]
        a = [float(v) for v in tok[i:i + n]]; i += n
        if cmd == "M":
            if cur: out.append(cur)
            cur, cmd = [(a[0], a[1])], "L"
        elif cmd == "L": cur.append((a[0], a[1]))
        elif cmd == "H": cur.append((a[0], cur[-1][1]))
        elif cmd == "V": cur.append((cur[-1][0], a[0]))
        elif cmd == "O":  # circle: x y r
            cur = [(a[0] + a[2] * math.cos(k / 48 * math.pi), a[1] + a[2] * math.sin(k / 48 * math.pi)) for k in range(97)]
        elif cmd == "C":
            p = cur[-1]
            for k in range(1, 21):
                t = k / 20; u = 1 - t
                cur.append(tuple(u**3 * p[j] + 3 * u * u * t * a[j] + 3 * u * t * t * a[2 + j] + t**3 * a[4 + j] for j in (0, 1)))
    out.append(cur)
    c, s = math.cos(math.radians(turn)), math.sin(math.radians(turn))
    return [[(24 + (x - 24) * c - (y - 24) * s, 24 + (x - 24) * s + (y - 24) * c) for x, y in q] for q in out]

# room around the grid, so turned parts and edges are never cut off
PAD = 12 * S

def _mask(path, turn):
    m = Image.new("L", (N + 2 * PAD, N + 2 * PAD), 0)
    d = ImageDraw.Draw(m)
    for q in _outlines(path, turn):
        d.polygon([(x * S + PAD, y * S + PAD) for x, y in q], fill=255)
    return m

def _grow(m, r):
    return m.filter(ImageFilter.GaussianBlur(r * 0.55)).point(lambda v: min(255, int(v * 9)) if v > 6 else 0)

def picture(name):
    """The finished icon, 48*16 pixels wide, its longer side filling the picture."""
    size = (N + 2 * PAD, N + 2 * PAD)
    shape, img = Image.new("L", size, 0), Image.new("RGBA", size, (0, 0, 0, 0))
    for part in PICTURES[name]:
        colour, m = part[1], _mask(part[0], part[2] if len(part) > 2 else 0)
        if colour == INK:
            img.paste(INK, (0, 0), ImageChops.multiply(m, shape))
            continue
        edge = ImageChops.multiply(ImageChops.subtract(_grow(m, 2 * S), m), shape)
        img.paste(colour, (0, 0), m)
        # darker at the lower right, like the lettering
        shade = ImageChops.subtract(m, ImageChops.offset(m, -int(2.2 * S), -int(2.2 * S)))
        img.paste(tuple(int(int(colour[j:j + 2], 16) * 0.76) for j in (1, 3, 5)) + (255,), (0, 0), shade)
        img.paste(INK, (0, 0), edge)
        shape = ImageChops.lighter(shape, m)
    out = Image.new("RGBA", size, INK)
    out.putalpha(_grow(shape, 2.6 * S))
    out.alpha_composite(img)
    out = out.crop(out.getchannel("A").getbbox())
    f = (N - 2 * S) / max(out.size)
    out = out.resize((round(out.width * f), round(out.height * f)), Image.LANCZOS)
    full = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    full.paste(out, ((N - out.width) // 2, (N - out.height) // 2))
    return full
