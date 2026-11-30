"""Draws the Dars app icon (same as the website's favicon: teal rounded square, white "د", orange dot)
and saves it as windows/runner/resources/app_icon.ico. Run from my_tutor_app/ (needs Pillow)."""
import sys
from PIL import Image, ImageDraw, ImageFont

S = 256
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
d = ImageDraw.Draw(img)
k = S / 64
d.rounded_rectangle([0, 0, S - 1, S - 1], radius=int(19 * k), fill="#0E8F7E")
font = ImageFont.truetype("assets/fonts/Cairo-ExtraBold.ttf", int(38 * k))
d.text((32 * k, 45 * k), "د", font=font, fill="white", anchor="ms")
d.ellipse([(48 - 5) * k, (16 - 5) * k, (48 + 5) * k, (16 + 5) * k], fill="#F5A524")
out = sys.argv[1] if len(sys.argv) > 1 else "windows/runner/resources/app_icon.ico"
img.save(out, sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
print("icon:", out)
