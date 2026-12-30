"""Shared architectural construction, local surface coordinates in metres."""
from forge import Part, X, Y, W, S, UP, axis, add, mul, shade

NIGHT = '253342'
STEEL = '495869'
ZINC = 'b7c9c9'
CREAM = 'f7edd1'
AMBER = 'ef9d30'
GLASS = '21475c'
RED = 'c85536'
TEAL = '287784'


def sides(bounds):
    x, y, z, xx, yy, zz = bounds
    return [
        Side((x, y, z), X, S, xx - x, zz - z),
        Side((xx, yy, z), W, Y, xx - x, zz - z),
        Side((xx, y, z), Y, X, yy - y, zz - z),
        Side((x, yy, z), S, W, yy - y, zz - z),
    ]


class Side:
    def __init__(self, base, u, n, width, height):
        self.base = base
        self.u, self.n = u, n
        self.w, self.h = width, height

    def pt(self, s, h, out=0.):
        return add(axis(self.base, self.u, UP, s, h), mul(self.n, out))

    def paint(self, part, s, h, width, height, color, out=.008, lit=False):
        part.patch(self.pt(s, h, out), self.u, UP, width, height, color, lit)

    def label(self, part, s, h, text, height, color, out=.018):
        part.text(self.pt(s, h, out), self.u, UP, text, height, color)

    def slab(self, part, s, h, width, height, color, depth=.05, out=0.):
        part.box(self.pt(s, h, out), self.pt(s + width, h + height, out + depth), color)

    def diagonal(self, part, s0, h0, s1, h1, color, width, out=.03):
        part.beam(self.pt(s0, h0, out), self.pt(s1, h1, out), width, color)


def warehouse_panel(p, side, color, inset=2.2):
    # Vertical shadow joints, toe board and a thin folded cap.
    w, h = side.w, side.h
    side.paint(p, 0, 0, w, h, color, .006)
    for k in range(1, round(w / inset)):
        x = w * k / round(w / inset)
        side.paint(p, x - .024, 0, .048, h, shade(color, .53), .009)
        side.paint(p, x + .008, 0, .02, h, shade(color, 1.2), .012)
    side.slab(p, 0, 0, w, .46, STEEL, .064)
    side.paint(p, 0, .46, w, .095, shade(color, 1.12), .013)
    side.slab(p, 0, h - .18, w, .18, NIGHT, .06)
    side.paint(p, 0, h - .05, w, .05, ZINC, .072)


def glazing(p, side, left, bottom, width, height, rows, cols, warm=False):
    side.paint(p, left, bottom, width, height, NIGHT, .05)
    dw, dh = width / cols, height / rows
    for i in range(cols):
        for j in range(rows):
            x = left + dw * i
            y = bottom + dh * j
            lit = warm and (j + i * 7) % 11 in [0, 3, 5]
            glass = 'ffc574' if lit else ['355366', '537181', '3b677a', '477184'][(j + i * 7) % 4]
            side.paint(p, x + .044, y + .048, dw - .09, dh - .096, glass, .063, lit)
            if not lit:
                side.paint(p, x + .044, y + dh * .7, dw - .09, dh * .3 - .048,
                           shade(glass, 1.18), .068)
    side.slab(p, left - .08, bottom - .08, width + .16, .08, ZINC, .14)


def hatch(p, side, s, h, w, height, color, code):
    side.slab(p, s - .10, h, w + .2, height + .18, NIGHT, .10)
    side.paint(p, s + .04, h, w - .08, height, color, .116)
    for i in range(1, int(height / .245)):
        side.paint(p, s + .04, h + i * .245, w - .08, .045, shade(color, .64), .121)
    side.slab(p, s - .17, h + height, w + .34, .18, STEEL, .25)
    side.paint(p, s + w * .5 - .65, h + height - .99, 1.3, .7, color, .128)
    side.label(p, s + w * .5 - .46, h + height - .91, code, .54, CREAM, .14)
    for sign in [0, w - .14]:
        side.paint(p, s + sign, h, .14, height, AMBER, .132)
    side.paint(p, s + w * .5 - .46, h + height + .05, .92, .078, 'fff3cc', .266, True)


def stack(p, bounds, color, code='', details=True):
    x, y, z, xx, yy, zz = bounds
    p.box((x, y, z), (xx, yy, zz), color)
    if not details:
        return
    for i, face in enumerate(sides(bounds)):
        width, height = face.w, face.h
        for offset in [0, width - .15]:
            face.slab(p, offset, 0, .15, height, shade(color, 1.14), .055)
            for h in [.036, height - .12]:
                face.paint(p, offset + .032, h, .084, .067, NIGHT, .063)
        for h in [0, height - .16]:
            face.slab(p, 0, h, width, .16, shade(color, .78), .052)
            face.paint(p, .16, h + .116, width - .32, .03, shade(color, 1.24), .067)
        if i < 2:
            ribs = max(3, round((width - .5) / .34))
            pitch = (width - .5) / ribs
            for j in range(ribs):
                k = .25 + j * pitch
                face.paint(p, k, .20, pitch * .48, height - .4, shade(color, .82), .008)
                face.paint(p, k, .20, pitch * .10, height - .4, shade(color, .6), .014)
                face.paint(p, k + pitch * .48, .2, pitch * .086, height - .4,
                           shade(color, 1.19), .014)
            if code:
                face.label(p, .42, height - .89, code, .48, CREAM, .03)
                face.paint(p, width - .68, height - .69, .34, .34, AMBER, .023)
                face.paint(p, width - .62, height - .64, .22, .06, NIGHT, .028)
                face.paint(p, width - .62, height - .53, .22, .06, NIGHT, .028)
        else:
            face.paint(p, width * .5 - .035, .18, .07, height - .36, NIGHT)
            for gate in [.2, .8]:
                k = width * gate
                face.slab(p, k, .14, .046, height - .28, ZINC, .056)
                face.slab(p, k - .054, .82, .158, .185, STEEL, .075)
                face.slab(p, k - .12, .87, .31, .06, ZINC, .048, .06)
                for h in [.39, 1.31, height - .56]:
                    face.slab(p, k - .045, h, .14, .065, NIGHT, .072)
            face.paint(p, .37 * width, height - .74, .52, .33, CREAM)
            for j in range(3):
                face.paint(p, .37 * width + .05, height - .68 + j * .09, .40, .037, STEEL, .02)


def floodlight(p, pos, color='f3e7ae'):
    x, y, z = pos
    p.pipe((x, y, z), (x, y, z + 8.6), .115, STEEL)
    p.cube((x, y, z + 8.4), (2.12, .28, .15), NIGHT)
    for dx in [-.79, 0, .79]:
        p.cube((x + dx, y, z + 8.9), (.7, .4, .77), NIGHT)
        for sign in [-1, 1]:
            u = X if sign < 0 else W
            p.patch((x + dx + sign * .29, y + sign * .207, z + 8.62), u, UP, .58, .54, color, True)
