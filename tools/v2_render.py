"""Pictures of the 2.0 window from Tests/UIWindow_test.lua, for a look without the game.

  luajit Tests/UIWindow_test.lua <folder> && python tools/v2_render.py <folder>
"""
import glob, math, os, re, sys
from PIL import Image, ImageDraw, ImageFont

# "screen" as second argument: the whole screen instead of the window (Tests/UIIntro_test.lua)
SCREEN = len(sys.argv) > 2 and sys.argv[2] == "screen"
OX, OY = (0, 0) if SCREEN else (20, 54)
fonts, images = {}, {}

def font(path, size):
    path = path.replace("Interface\\AddOns\\AngryMurlocs\\", "").replace("\\", "/")
    if not os.path.exists(path):
        path = "C:/Windows/Fonts/arial.ttf"
    return fonts.setdefault((path, size), ImageFont.truetype(path, size))

def sliced(src, w, h, m):
    m2 = min(m, w // 2, h // 2)
    out = Image.new("RGBA", (w, h))
    s = src.width
    xs, xd = [0, m, s - m, s], [0, m2, w - m2, w]
    ys, yd = [0, m, s - m, s], [0, m2, h - m2, h]
    for i in range(3):
        for j in range(3):
            dw, dh = xd[i + 1] - xd[i], yd[j + 1] - yd[j]
            if dw > 0 and dh > 0 and xs[i + 1] > xs[i] and ys[j + 1] > ys[j]:
                out.paste(src.crop((xs[i], ys[j], xs[i + 1], ys[j + 1])).resize((dw, dh)), (xd[i], yd[j]))
            elif dw > 0 and dh > 0:
                out.paste(src.crop((15, 15, 17, 17)).resize((dw, dh)), (xd[i], yd[j]))
    return out

def plain(t):
    return re.sub(r"\|c[0-9a-f]{8}|\|r", "", t)

def wrap(f, text, width):
    lines, cur = [], ""
    for word in plain(text).split(" "):
        if cur and f.getlength(cur + " " + word) > width:
            lines.append(cur); cur = word
        else:
            cur = (cur + " " + word).strip()
    return lines + [cur]

for path in glob.glob(sys.argv[1] + "/*.tsv"):
    img = Image.new("RGBA", (1365, 768) if SCREEN else (1200, 850), "#2f5751")
    for row in open(path, encoding="utf-8").read().splitlines():
        kind, point, x, y, w, h, r, g, b, a, src, size, justify, wr, text, turn = row.split("\t")
        x, y, w, h = float(x) + OX, float(y) + OY, float(w), float(h)
        col = tuple(int(float(c) * 255) for c in (r, g, b, a))
        layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
        if kind == "texture":
            iw, ih = max(1, round(w)), max(1, round(h))
            name = src.split("\\")[-1]
            file = f"Media/V2/{name}.tga"
            if not os.path.exists(file):
                file = src.replace("Interface\\AddOns\\AngryMurlocs\\", "").replace("\\", "/") + ".tga"
            if os.path.exists(file):
                tex = Image.open(file).convert("RGBA")
                m = {"Round": 8, "Pill": 16, "Rahmen": 12}.get(name)
                tex = sliced(tex, iw, ih, m) if m else tex.resize((iw, ih), Image.LANCZOS)
            else:
                tex = Image.new("RGBA", (iw, ih), "white" if "WHITE" in src else "#7a5a9a")
            if float(turn):
                tex = tex.rotate(math.degrees(float(turn)), Image.BICUBIC)
            ch = [c.point(lambda v, k=k: v * k // 255) for c, k in zip(tex.split(), col)]
            layer.paste(Image.merge("RGBA", ch), (round(x), round(y)))
        else:
            f = font(src, int(size))
            lines = wrap(f, text, w) if wr == "1" and w else [plain(text)]
            if w and wr != "1":
                while f.getlength(lines[0]) > w and len(lines[0]) > 1:
                    lines[0] = lines[0].rstrip("…")[:-1] + "…"
            lh = int(size) * 1.25
            tw = w or max(f.getlength(t) for t in lines)
            th = lh * len(lines)
            fx = 0 if "LEFT" in point else 1 if "RIGHT" in point else .5
            fy = 0 if "TOP" in point else 1 if "BOTTOM" in point else .5
            if not w: x -= tw * fx
            y += (h - th) * fy
            d = ImageDraw.Draw(layer)
            for i, t in enumerate(lines):
                off = {"LEFT": 0, "RIGHT": tw - f.getlength(t), "CENTER": (tw - f.getlength(t)) / 2}[justify]
                d.text((x + off, y + lh * i + lh / 2), t, font=f, fill=col, anchor="lm")
        img = Image.alpha_composite(img, layer)
    img.convert("RGB").save(path[:-4] + ".png")
    print(path[:-4] + ".png")
