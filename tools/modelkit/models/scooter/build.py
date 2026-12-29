"""The e-scooter of the Comic 3D pack: deck, stem, handlebar and two small wheels (the game stands the rider on the deck).

Facing -y, on z = 0, exactly the class's size (width, height, length). Colour slots as in models/_vehicle.py.
"""

PAINT, CABIN, GLASS, TYRE, LAMP, TRIM, ACCENT, TAIL = range(8)


def build(p, mesh, rig):
    width, height, length = p["size"]
    hl = length / 2
    wr = 0.17  # small wheels
    m = mesh.Mesh()

    # Wheels: front under the stem, rear under the mudguard; hubs in trim.
    for y in (-hl + wr, hl - wr):
        m.cylinder((0, y, wr), wr, 0.12, TYRE, segments=12)
        m.cylinder((0, y, wr), wr * 0.45, 0.14, TRIM, segments=8)

    # Deck between the wheels, with a battery block under it and a rear mudguard.
    m.box((0, 0.1, wr + 0.04), (0.26, 1.0, 0.07), PAINT)
    m.box((0, 0.1, wr - 0.02), (0.2, 0.7, 0.07), TRIM)
    m.box((0, hl - 0.2, wr * 2 + 0.03), (0.16, 0.34, 0.04), ACCENT)

    # Stem leaning back from the front wheel, handlebar across the top at the full width and height.
    front = -hl + wr
    m.capsule((0, front, wr), (0, front + 0.18, height - 0.04), 0.035, 0.03, CABIN, segments=6)
    m.cylinder((0, front + 0.18, height - 0.03), 0.03, width, TRIM, axis="x", segments=6)
    for side in (-1, 1):
        m.box((side * (width / 2 - 0.05), front + 0.18, height - 0.04), (0.1, 0.12, 0.06), CABIN)  # grips

    # Headlamp on the stem, tail light on the mudguard.
    m.box((0, front + 0.1, height - 0.2), (0.12, 0.05, 0.08), LAMP)
    m.box((0, hl - 0.02, wr * 2 + 0.06), (0.1, 0.04, 0.05), TAIL)
    m.finish("vehicle", smooth=False)
