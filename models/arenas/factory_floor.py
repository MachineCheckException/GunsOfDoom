"""Paint the foundry hall in world coordinates, including window shadows."""
from PIL import Image, ImageChops, ImageDraw, ImageFilter

BONE = "#c5c6b7"
IRON = "#41484d"
LIME = "#dbc568"
COOL = "#53757a"


def draw(brush, rect, line, stripes):
    # Crossing rails and the gaps for the old pit wheels.
    for y in [-1.12, 1.12]:
        rect(brush, -26.4, y - .11, 52.8, .22, "#37383c")
        rect(brush, -26.4, y - .02, 52.8, .092, "#9fa2a3")
        rect(brush, -26.4, y + .064, 52.8, .018, "#dcdacc")
        for i in range(-26, 27):
            rect(brush, i, y - .16, .15, .32, IRON)
            rect(brush, i + .05, y - .04, .06, .08, "#937155")
    for y in [-2.32, 2.32]:
        rect(brush, -26.4, y, 52.8, .13, LIME)
        for i in range(-25, 26, 2):
            rect(brush, i, y + .17, .9, .063, BONE)
    # The repeated blue maintenance code runs through both service doors.
    for sign in (-1, 1):
        for x in (11.7, 23.3, 25.95):
            rect(brush, sign * x, -17.9, .083, 35.8, BONE)
        for y in [-14.4, -7.2, 0, 7.2, 14.4]:
            rect(brush, 27.1 if sign == 1 else -31.8, y - 2.87, 4.7, .125, LIME)
            rect(brush, 27.1 if sign == 1 else -31.8, y + 2.79, 4.7, .125, LIME)
        for y in [-6.4, 6.01]:
            x = 12.95 if sign == 1 else -19.2
            rect(brush, x, y, 6.25, .48, IRON)
            stripes(brush, x + .08, y + .05, 14, LIME, .42, .38)
        x = sign * 6.3
        rect(brush, x - 1.55, 2.6, 3.1, 9.6, COOL)
        rect(brush, x - 1.55, 2.6, .11, 9.6, BONE)
        rect(brush, x + 1.44, 2.6, .11, 9.6, BONE)
        for i in range(3):
            y = 4.3 + i * 2.96
            for d in (-1, 1):
                line(brush, (x, y + .4), (x + .63 * d, y - .15), BONE, .16)
        x = 6.04 if sign == 1 else -9.93
        stripes(brush, x, -4.92, 9, LIME, .41, .47)
        for y in [13.51, 13.88, 14.25, 14.62, 14.99, 15.36, 15.73, 16.1, 16.47]:
            rect(brush, 14.73 if sign == 1 else -17.19, y, 2.46, .22, BONE)
    # The marked working area around the A valve.
    for y in [9.97, 15.09]:
        rect(brush, -2.64, y, 5.28, .13, "#70cec8")
    for x in [-2.64, 2.51]:
        rect(brush, x, 9.97, .13, 5.25, "#70cec8")
    for d in [-1, 1]:
        line(brush, (0, 13.88), (d * 1.07, 11.28), BONE, .32)
    rect(brush, -.65, 12.14, 1.3, .26, BONE)


def daylight(base, point):
    # Bake shafts from the sawtooth glazing, allowing a full crew on older GPUs.
    light = Image.new("L", base.size, 0)
    brush = ImageDraw.Draw(light)
    for start in [-23.8, -15.8, -7.8, .2, 8.2, 16.2]:
        for col in range(4):
            for row in range(3):
                y = -8.4 + row * 4.76
                x = start + col * 1.45 + row * 1.6
                brush.polygon([point(x, y), point(x + 1.33, y),
                               point(x + 2.88, y + 4.51), point(x + 1.56, y + 4.51)],
                              fill=200 + ((col * 2 + row) % 4) * 15)
    for x in range(-22, 23, 8):
        brush.line((point(x, -6.9), point(x + 6.6, 5.8)), fill=0, width=8)
        brush.line((point(x, -6.9), point(x - 2.1, 5.8)), fill=0, width=6)
    for x in range(-31, 32, 8):
        for y in [10.6, 15.4]:
            brush.ellipse([point(x - 2.1, y + 1.74), point(x + 2.1, y - 1.74)], fill=100)
    bright = ImageChops.multiply(base, Image.new("RGB", base.size, (255, 242, 219)))
    bright = bright.point(lambda v: min(255, v * 1.28))
    shade = ImageChops.multiply(base, Image.new("RGB", base.size, (153, 165, 181)))
    return Image.composite(bright, shade, light.filter(ImageFilter.GaussianBlur(2.4)))
