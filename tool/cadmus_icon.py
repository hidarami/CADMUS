"""Cadmus pen mark in the same 100-unit coordinates as the launch painter."""
from PIL import Image, ImageDraw


PAPER = (255, 255, 255, 255)
INK = (0, 0, 0, 255)


def _mask_c(size, scale):
    def point(x, y):
        return tuple(round(size * (.5 + (v - 50) * scale / 100)) for v in (x, y))

    outline = [(76, 34)]

    def curve(x1, y1, x2, y2, x3, y3):
        x0, y0 = outline[-1]
        for i in range(1, 49):
            t = i / 48
            u = 1 - t
            outline.append(tuple(u**3*a + 3*u*u*t*b + 3*u*t*t*c + t**3*d
                                 for a, b, c, d in ((x0, x1, x2, x3), (y0, y1, y2, y3))))

    curve(72, 12, 19, 8, 18, 50)
    curve(17, 81, 50, 91, 69, 73)
    outline.extend([(76, 71), (82, 49), (61, 57), (57, 68)])
    curve(42, 78, 33, 64, 34, 48)
    curve(35, 23, 58, 16, 66, 33)
    curve(67, 42, 77, 42, 76, 34)
    mask = Image.new('L', (size, size), 0)
    draw = ImageDraw.Draw(mask)
    draw.polygon([point(*p) for p in outline], fill=255)
    draw.line([point(69, 63), point(83, 48)], fill=0, width=max(1, round(size * .019 * scale)))
    draw.ellipse([point(65.9, 59.9), point(72.1, 66.1)], fill=0)
    return mask


def draw_c(size, bg=None, scale=1.0, color=INK, rounded=0.0, ss=4):
    S=size*ss
    img=Image.new('RGBA',(S,S),(0,0,0,0))
    if bg is not None:
        d=ImageDraw.Draw(img)
        if rounded>0: d.rounded_rectangle([0,0,S-1,S-1],radius=int(S*rounded),fill=bg)
        else: d.rectangle([0,0,S,S],fill=bg)
    glyph=Image.new('RGBA',(S,S),color)
    img.paste(glyph,(0,0),_mask_c(S,scale))
    return img.resize((size,size),Image.LANCZOS)

if __name__=='__main__':
    draw_c(512, bg=PAPER).save('build/icon-preview.png')
