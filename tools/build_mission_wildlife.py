"""Bake the original small wildlife models from above at 72 degrees (NumPy, Pillow)."""
from math import cos, sin, pi
from pathlib import Path
import numpy as np
from PIL import Image, ImageColor

SIZE = 64
ANGLE = 72 * pi / 180
SIDE = np.array([0, cos(ANGLE), sin(ANGLE)])
y, x = np.indices((SIZE, SIZE)) - SIZE / 2 + 0.5
plane = np.stack((x, y * sin(ANGLE), -y * cos(ANGLE)), axis=-1)
pixels = np.zeros((SIZE, SIZE, 4), dtype=np.uint8)
depth = np.zeros((SIZE, SIZE))


def part(center, axes, color, angle=0):
    """Orthographic front intersection, with the part rotated in the ground plane."""
    c, s = cos(angle), sin(angle)
    basis = np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]]) / axes
    ray = SIDE @ basis
    delta = (plane - center) @ basis
    a = ray @ ray
    b = delta @ ray
    discriminant = b**2 - a * ((delta**2).sum(axis=2) - 1)
    distance = (np.sqrt(np.maximum(discriminant, 0)) - b) / a
    mask = (discriminant >= 0) & (distance > depth)
    normal = (delta[mask] + distance[mask, None] * ray) @ basis.T
    normal /= np.linalg.norm(normal, axis=1, keepdims=True)
    value = 0.62 + 0.54 * np.maximum(0, normal @ [-0.44, -0.5, 0.74])
    value = np.round(value * 8) / 8
    pixels[mask, :3] = np.clip(value[:, None] * ImageColor.getrgb('#' + color), 0, 255)
    pixels[mask, 3] = 255
    depth[mask] = distance[mask]


def bird(species, flying, t):
    hen = species == 'hen'
    body, mantle, feather, neck = {
        'hen': ('ae6c39', 'cc9058', '553d32', 'ecd398'),
        'crow': ('222331', '47495b', '292d3a', '333845'),
        'finch': ('ac8154', '946543', '543c32', 'd4bb88'),
    }[species]
    bob = (1 - cos(t)) / 2 if not flying else 0
    z = 5 if flying else 9
    for side in (-1, 1):
        if not flying:
            part((side * sin(t) * 3, 4 * side, 1), (4, 1, 1), 'b48249' if hen else '26252a')
        for n in range(3):
            part((-13, side * n * 1.4, z + n * (3 if hen else 0)), (8, 1.6, 1.4), feather, -side * n * 0.09)
    part((0, 0, z), (12, 8 if hen else 6, 8), body)
    for side in (-1, 1):
        if flying:
            spread = 0.72 + 0.27 * cos(t)
            for n in range(9):
                reach = (21 + 4 * sin(n * 0.38) + n * 0.3) * spread
                part((n * 1.68 - 8, side * reach * 0.64, z + sin(t) * reach * 0.50),
                     (reach * 0.48, 1.86, 1.3), feather if n % 2 else neck,
                     side * (1.98 - n * 0.064))
            part((1, side * 8 * spread, z + sin(t) * 4 + 2), (7, 8 * spread, 3.2), mantle)
        else:
            part((-3, side * 4.3, z + 2), (10, 4, 4.2), mantle, side * 0.14)
            for n in range(3):
                part((-8 + n, side * (3.4 + n * 1.5), z + 4.1), (6.2, 0.90, 1.0), feather, side * 0.15)
    hx = 10 + bob * 3
    hz = z + (3 if flying else 8 - bob * 9)
    hy = sin(t) * (0 if flying else 2.4)
    part((hx, hy, hz), (5.6, 5, 5), neck)
    part((hx + 6, hy, hz), (4.8, 2.1, 1.5), 'd59b49' if hen else '302a28')
    for side in (-1, 1):
        part((hx + 2.7, hy + 3.7 * side, hz + 2.6), (1.16, 1, 1), '100f10')
    if hen:
        for i in range(3):
            part((hx + 2*i - 1, hy, hz + 5), (1.7, 1.65, 2.2), 'bd3924')


def mammal(squirrel, t):
    coat = 'a6542b' if squirrel else '746051'
    for side in (-1, 1):
        for end in (-1, 1):
            part((end * 7 + side * cos(t) * 4, side * 5, 1), (4, 1.65, 1), 'ac7c58')
    for i in range(17):
        u = i / 16
        if squirrel:
            center = (-10 - 12 * sin(u * pi), -9 * u + 3 * cos(t) * u, 5 + u * 24)
            width = 1.7 + 4.5 * sin(u * pi)
        else:
            center = (-9 - 21 * u, 4 * sin(t + u * 5) * u, 1)
            width = 1.45 - u
        part(center, (width, width, width), 'bd713a' if squirrel else 'a87c66')
    part((0, 0, 6), (12 + 2 * sin(t), 6.2, 6.4), coat)
    part((11, 0, 7), (7, 4.6, 4), coat)
    part((18, 0, 6), (2, 1.8, 1.4), '342422')
    for side in (-1, 1):
        part((8, side * 3.3, 10), (2.8, 2.7, 4 if squirrel else 1.8), 'ca8055' if squirrel else 'a37967')
        part((14, side * 3, 9.5), (1.3, 1.1, 1), '131212')


def frog(t):
    kick = (1 - cos(t)) * 0.5
    for side in (-1, 1):
        part((-5 - 8 * kick, side * 6, 2), (8 + 5 * kick, 2.8, 2.5), '7b8342', side * 0.25)
        part((6, side * 6, 1), (5, 1.6, 1.6), '93954f', side * 0.35)
    part((0, 0, 5), (10, 6.5, 5), '68713a')
    part((7, 0, 5), (6, 7, 4), '99a45a')
    for side in (-1, 1):
        part((9, side * 4.3, 8), (2, 1.6, 1.2), '231e15')
        part((-2, side * 3, 9), (6, 1, 1), 'b2ae63')


def insect(dragonfly, t):
    for side in (-1, 1):
        for end in (-1, 1):
            reach = (13 if dragonfly else 11) * (0.63 + 0.36 * cos(t))
            center = (end * 5, side * reach, sin(t) * 6)
            angle = -side * end * 0.37
            width = 3 if dragonfly else 8
            part(center, (width, reach + 1, 1), 'a6bebb' if dragonfly else '432d25', angle)
            if not dragonfly:
                part(center, (6, reach * 0.78, 1.5), 'efad49' if end == 1 else 'cd6931', angle)
    part((0, 0, 3), (19 if dragonfly else 9, 2.2, 2), '489a96' if dragonfly else '38261d')


def bake():
    atlas = Image.new('RGBA', (8 * SIZE, 10 * SIZE))
    for row in range(10):
        for frame in range(8):
            pixels.fill(0)
            depth.fill(-np.inf)
            t = frame * pi / 4
            if row < 5:
                bird(['crow', 'crow', 'finch', 'finch', 'hen'][row], row in (1, 3), t)
            elif row < 7:
                mammal(row == 6, t)
            elif row == 7:
                frog(t)
            else:
                insect(row == 9, t)
            atlas.paste(Image.fromarray(pixels), (SIZE * frame, SIZE * row))
    atlas.save(Path(__file__).resolve().parents[1] / 'assets/maps/mission_01/wildlife.png')


if __name__ == '__main__':
    bake()
