"""Store pictures: a caption over real screenshots. store_pics.py <folder with shots> <Rubik-Bold.ttf>
Several names in one row are placed two by two (only the part of the screen between cut[0] and cut[1] is taken)."""
import sys, os, glob, json
from PIL import Image, ImageDraw, ImageFont
D, F = sys.argv[1], sys.argv[2]
P = json.load(open("store/pics.json", encoding="utf-8"))
def card(im, s, x, y, w, rad):
    h = round(w * s.height / s.width); s = s.resize((w, h), Image.LANCZOS); m = Image.new("L", (w * 2, h * 2), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, w * 2, h * 2), rad * 2, fill=255); m = m.resize((w, h), Image.LANCZOS)
    ImageDraw.Draw(im).rounded_rectangle((x - 12, y - 12, x + w + 12, y + h + 12), rad + 12, fill="#0B0B0D"); im.paste(s, (x, y), m)
for dev, W, H, fs, ty, top in (("phone", 1320, 2868, 124, 270, 500), ("ipad", 2064, 2752, 124, 230, 440)):
    for l, loc in (("en", "en-US"), ("ru", "ru")):
        n = 0
        for f in glob.glob(f"store/{loc}/{dev}/*.jpg"): os.remove(f)
        for p in P:
            if dev not in p.get("dev", ["phone"]): continue
            os.makedirs(f"store/{loc}/{dev}", exist_ok=True); n += 1
            ss = [Image.open(f"{D}/{dev}_{x.format(l)}.png").convert("RGB") for x in p["shots"]]
            c = p.get("cut_" + dev) or p.get("cut")
            if c: ss = [s.crop((0, round(c[0] * s.height), s.width, round(c[1] * s.height))) for s in ss]
            x = p.get("cutx_" + dev)
            if x: ss = [s.crop((round(x[0] * s.width), 0, round(x[1] * s.width), s.height)) for s in ss]
            im = Image.new("RGB", (W, H), p["bg"]); d = ImageDraw.Draw(im); t = p[l]; z = fs; f = ImageFont.truetype(F, z)
            while max(d.textlength(x, font=f) for x in t.split("\n")) > W - 90: z -= 4; f = ImageFont.truetype(F, z)
            d.multiline_text((W / 2, ty), t, font=f, fill=p.get("fg", "white"), anchor="mm", align="center", spacing=20)
            cols = 2 if len(ss) == 4 else 1; rows = len(ss) // cols; gap = 56; r = max(s.height / s.width for s in ss)
            w = min((W - 110 - gap * (cols - 1)) // cols, int((H - top - 90 - gap * (rows - 1)) / rows / r)); h = round(w * r); y0 = top + max(0, (H - top - 90 - rows * h - gap * (rows - 1)) // 2)
            for i, s in enumerate(ss): card(im, s, (W - cols * w - gap * (cols - 1)) // 2 + i % cols * (w + gap), y0 + i // cols * (h + gap), w, 40 if len(ss) > 1 or c else 100 if dev == "phone" else 48)
            im.save(f"store/{loc}/{dev}/{n:02d}.jpg", quality=90)
