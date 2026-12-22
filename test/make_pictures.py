"""Makes a folder of generated pictures and a ready preview cache for them: make_pictures.py PICTURE_FOLDER CACHE_FOLDER COUNT"""
import hashlib
import os
import sys
import urllib.parse
from concurrent.futures import ProcessPoolExecutor

from PIL import Image, PngImagePlugin

pictures, cache, count = sys.argv[1], os.path.join(sys.argv[2], "thumbnails"), int(sys.argv[3])
sizes = {"normal": 128, "large": 256, "x-large": 512}
os.makedirs(pictures, exist_ok=True)
for name in sizes:
    os.makedirs(os.path.join(cache, name), exist_ok=True)


def make(i):
    path = os.path.join(pictures, f"picture{i:04}.png")
    image = Image.effect_noise((256, 256), 80).convert("RGB")
    image.paste((i % 256, i * 7 % 256, i * 13 % 256), (40, 40, 216, 216))
    image.save(path, compress_level=1)
    uri = "file://" + urllib.parse.quote(path)
    info = PngImagePlugin.PngInfo()     # see the freedesktop.org Thumbnail Managing Standard
    info.add_text("Thumb::URI", uri)
    info.add_text("Thumb::MTime", str(int(os.stat(path).st_mtime)))
    info.add_text("Software", "GNOME::ThumbnailFactory")
    for name, size in sizes.items():
        file = os.path.join(cache, name, hashlib.md5(uri.encode()).hexdigest() + ".png")
        image.resize((size, size)).save(file, pnginfo=info, compress_level=1)


if __name__ == "__main__":
    with ProcessPoolExecutor(4) as pool:
        list(pool.map(make, range(count), chunksize=50))
