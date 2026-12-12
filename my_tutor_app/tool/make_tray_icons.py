"""Batch 2 (11.1): the Windows tray icons (assets/tray/): the Dars icon, and the same icon with a red dot
while there is something unread. Run from my_tutor_app/ (needs Pillow) by prepare_windows.sh; the .ico files are not kept in git."""
from PIL import Image, ImageDraw, ImageFont

def draw(kind):
    unread = kind == "unread"
    S = 256
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    k = S / 64
    d.rounded_rectangle([0, 0, S - 1, S - 1], radius=int(19 * k), fill="#0E8F7E")
    font = ImageFont.truetype("assets/fonts/Cairo-ExtraBold.ttf", int(38 * k))
    d.text((32 * k, 45 * k), "د", font=font, fill="white", anchor="ms")
    if kind == "call":  # Launch fixes: a call or lesson runs in the background
        d.ellipse([36 * k, 36 * k, 64 * k - 1, 64 * k - 1], fill="#22C55E", outline="white", width=int(3 * k))
    elif unread:
        d.ellipse([38 * k, 0, 64 * k - 1, 26 * k], fill="#E5484D", outline="white", width=int(3 * k))
    else:
        d.ellipse([(48 - 5) * k, (16 - 5) * k, (48 + 5) * k, (16 + 5) * k], fill="#F5A524")
    return img

for name, kind in (("tray", "plain"), ("tray_unread", "unread"), ("tray_call", "call")):
    out = f"assets/tray/{name}.ico"
    draw(kind).save(out, sizes=[(16, 16), (20, 20), (24, 24), (32, 32), (48, 48), (64, 64)])
    print("icon:", out)
