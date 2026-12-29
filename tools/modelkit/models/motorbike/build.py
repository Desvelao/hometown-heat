"""The motorbike of the Comic 3D pack: two wheels, engine block, tank, saddle and handlebar (the game sits the
rider on it).

Facing -y, on z = 0, exactly the class's size (width, height, length). Colour slots as in models/_vehicle.py.
"""

PAINT, CABIN, GLASS, TYRE, LAMP, TRIM, ACCENT, TAIL = range(8)


def build(p, mesh, rig):
    width, height, length = p["size"]
    hl = length / 2
    wr = p["wheel_radius"]
    front, rear = -hl + wr, hl - wr
    m = mesh.Mesh()

    for y in (front, rear):
        m.cylinder((0, y, wr), wr, 0.18, TYRE, axis="x", segments=12)
        m.cylinder((0, y, wr), wr * 0.45, 0.2, TRIM, axis="x", segments=8)

    # Engine block between the wheels, exhaust along its right side.
    m.box((0, 0.0, wr + 0.02), (0.3, 0.6, 0.3), TRIM)
    m.cylinder((-0.19, 0.45, wr - 0.04), 0.06, 0.8, CABIN, axis="y", segments=7)

    # Tank, saddle and tail.
    m.ellipsoid((0, -0.2, 0.67), (0.2, 0.34, 0.16), PAINT, segments=10, rings=6)
    m.box((0, 0.3, 0.64), (0.26, 0.6, 0.12), CABIN)
    m.prism([(0.5, 0.56, 0.14), (0.6, 0.8, 0.12), (hl - 0.06, 0.82, 0.08), (hl - 0.12, 0.62, 0.1)], PAINT)
    m.box((0, rear, wr * 2 + 0.05), (0.2, 0.36, 0.06), ACCENT)

    # Front mudguard, fork, fairing with the headlamp, handlebar across the full width and height.
    m.box((0, front, wr * 2 + 0.03), (0.2, 0.42, 0.06), PAINT)
    for x in (-0.11, 0.11):
        m.capsule((x, front, wr), (x, front + 0.18, height - 0.14), 0.035, 0.035, TRIM, segments=6)
    m.ellipsoid((0, front + 0.1, 0.84), (0.17, 0.13, 0.17), PAINT, segments=8, rings=5)
    m.box((0, front - 0.03, 0.84), (0.16, 0.06, 0.12), LAMP)
    m.cylinder((0, front + 0.2, height - 0.08), 0.03, width - 0.1, TRIM, axis="x", segments=6)
    for side in (-1, 1):
        m.box((side * (width / 2 - 0.06), front + 0.2, height - 0.08), (0.12, 0.09, 0.08), CABIN)
        m.box((side * 0.27, front + 0.16, height - 0.04), (0.11, 0.05, 0.08), TRIM)  # mirrors

    m.box((0, hl - 0.05, 0.76), (0.12, 0.1, 0.07), TAIL)
    m.finish("vehicle", smooth=False)
