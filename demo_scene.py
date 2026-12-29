"""시험용 그림: 사람 모양을 그려서 카메라 장면과 레퍼런스 자리에 넣는다"""
import json, os, sys
from PIL import Image, ImageDraw, ImageFilter
def scene(w, h, bg, skin, dx=0):
    im = Image.new('RGB', (w, h), bg); d = ImageDraw.Draw(im); u = min(w, h)
    for i in range(8): d.rectangle((w*i//8, 0, w*i//8+u//60, h), fill=tuple(int(c*.8) for c in bg))
    x = w/2+dx*w; d.ellipse((x-u*.24, h*.2, x+u*.24, h*.2+u*.6), fill=(52, 38, 34)); d.rounded_rectangle((x-u*.34, h*.2+u*.55, x+u*.34, h*1.2), u//8, fill=(228, 222, 214)); d.ellipse((x-u*.17, h*.2+u*.08, x+u*.17, h*.2+u*.5), fill=skin)
    return im.filter(ImageFilter.GaussianBlur(u/300))
app, out = sys.argv[1:]; scene(1500, 2000, (150, 140, 120), (226, 184, 160)).save(out, quality=92); os.makedirs(app+'/refs/t', exist_ok=True); L = []
for i, (w, h, b, f) in enumerate([(900, 1200, (120, 150, 130), '셀카'), (1200, 900, (170, 140, 140), '카페'), (1000, 1000, (120, 130, 160), '전신'), (900, 1200, (90, 90, 100), '디카'), (900, 1200, (190, 180, 160), '거울샷')]):
    n = f'r{i+1:04d}'; im = scene(w, h, b, (230, 190, 170), .08); im.save(f'{app}/refs/{n}.jpg'); im.thumbnail((480, 640)); im.save(f'{app}/refs/t/{n}.jpg'); L.append(dict(id=n, folder=f, ratio=w/h))
json.dump(L, open(app+'/refs/index.json', 'w'), ensure_ascii=False)
