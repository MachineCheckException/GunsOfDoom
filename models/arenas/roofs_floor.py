"""Rooftop concrete, high-contrast drop markings and deck lights."""
from PIL import Image, ImageChops, ImageDraw, ImageFilter

BONE = "#fff4d6"
LIT = "#ff733d"
VOID = "#182634"


def draw(brush, rect, line, stripes):
    for flank in [-1, 1]:
        for y in [-7.8, 1.65]:
            x = 9 if flank == 1 else -9.83
            rect(brush, x, y, .83, 6.15, VOID)
            for k in range(10):
                a = y + .14 + .58 * k
                line(brush, (x + .06, a + .31), (x + .75, a), LIT, .24)
        for y in [-10.2, 0, 10.2]:
            x = 23.88 if flank == 1 else -27.91
            for sign in [-1, 1]:
                rect(brush, x, y + 3.05 * sign, 4.03, .112, BONE)
        x = flank * 18.21
        rect(brush, x, -14.96, .14, 29.92, "#e1c892")
        for y in [-13.84, -2.52, 8.86]:
            for n in range(6):
                rect(brush, x - .72, y + n * .52, 1.55, .243, BONE)
    rect(brush, -9, -1.65, 18, 3.3, "#607490")
    for x in range(-9, 9):
        rect(brush, x, -1.62, .041, 3.24, VOID)
        rect(brush, x + .24, -.075, .52, .15, BONE)
    for y in [-1.65, .98, 7.8]:
        rect(brush, -9, y, 18, .67, VOID)
        stripes(brush, -9, y, 32, LIT, .55, .63)
    for y in [-.88, .8]:
        rect(brush, -9, y, 18, .073, "#faf5de")
    for y in [-13.18, -11.12]:
        for x in [-17.2, 5.26]:
            rect(brush, x, y, 11.92, .124, "#67d2bf")
    for y in [9.56, 11.91]:
        for x in [-17.02, 3.1]:
            rect(brush, x, y, 13.96, .09, "#b8bec9")
    for x in [-.81, .59]:
        rect(brush, x, 9.56, .26, 2.28, BONE)
    rect(brush, -.65, 10.58, 1.31, .26, BONE)


def evening(base, point):
    night = ImageChops.multiply(base, Image.new("RGB", base.size, (126, 158, 194)))
    lights = Image.new("L", base.size, 0)
    draw = ImageDraw.Draw(lights)
    for x in [-26, -19, 19, 26]:
        for y in [-13, -7, -3, 3, 7, 13]:
            draw.ellipse([point(x - 1.88, y + 2.15), point(x + 1.88, y - 2.15)], fill=190)
    for x in range(-16, 17, 4):
        draw.ellipse([point(x - 2.24, -8.76), point(x + 2.24, -13.34)], fill=232)
    draw.ellipse([point(-4, 14.72), point(4, 7.8)], fill=162)
    draw.rectangle((point(-9, 1.64), point(9, -1.64)), fill=175)
    base = Image.composite(base, night, lights.filter(ImageFilter.GaussianBlur(24)))
    brush = ImageDraw.Draw(base)
    brush.ellipse([point(-1.89, 12.59), point(1.89, 8.81)], outline=BONE, width=5)
    for x in range(-9, 10, 2):
        for y in [-1.64, 1.64, 7.87]:
            brush.line([point(x - .38, y), point(x + .38, y)], fill=LIT, width=4)
    for x in [-9.09, 9.09]:
        for y in [-7, -5, -3, 3, 5, 7]:
            brush.line([point(x, y - .36), point(x, y + .36)], fill=LIT, width=4)
    return base
