"""The RC car of the Comic 3D pack (data/remote.json): a buggy with fat wheels, a wing and a whip antenna.

Facing -y, on z = 0, exactly the toy's size (width, height, length). Colour slots as models/_vehicle.py.
"""

PAINT, CABIN, GLASS, TYRE, LAMP, TRIM, ACCENT, TAIL = range(8)


def build(p, mesh, rig):
    width, height, length = p["size"]
    hw, hl = width / 2, length / 2
    wr = p["wheel_radius"]
    wheel = p["wheel_width"]
    m = mesh.Mesh()

    # A low body between the wheels, its nose pointed.
    m.prism([(-hl + 0.03, 0.08, 0.07), (-hl + 0.16, 0.16, 0.11), (-0.02, 0.18, 0.12), (hl - 0.07, 0.17, 0.12),
             (hl - 0.05, 0.08, 0.11)], PAINT)
    m.prism([(-0.1, 0.17, 0.09), (-0.02, 0.235, 0.075), (0.12, 0.235, 0.075), (0.18, 0.17, 0.09)], CABIN)
    m.prism([(-0.095, 0.178, 0.07), (-0.035, 0.227, 0.06), (-0.018, 0.227, 0.06), (-0.078, 0.178, 0.07)], GLASS)

    for y in (-hl + 0.14, hl - 0.14):
        m.box((0, y, wr), (width - 2 * wheel, 0.04, 0.04), TRIM)  # axles
        for side in (-1, 1):
            m.cylinder((side * (hw - wheel / 2), y, wr), wr, wheel - 0.01, TYRE, segments=12)
            m.cylinder((side * (hw - 0.01), y, wr), wr * 0.45, 0.02, ACCENT, segments=8)

    m.box((0, -hl + 0.015, 0.09), (width * 0.66, 0.03, 0.05), TRIM)  # bumper, the toy's full length
    for side in (-1, 1):
        m.box((side * 0.045, -hl + 0.05, 0.11), (0.045, 0.03, 0.035), LAMP)
        m.box((side * 0.06, hl - 0.055, 0.13), (0.04, 0.02, 0.03), TAIL)
        m.box((side * 0.08, hl - 0.07, 0.19), (0.02, 0.04, 0.07), TRIM)  # wing posts
    m.box((0, hl - 0.045, 0.23), (width * 0.62, 0.09, 0.022), CABIN)  # wing, to the tail
    m.box((-0.07, 0.19, (0.17 + height) / 2), (0.012, 0.012, height - 0.17), TRIM)  # antenna, to the full height
    m.finish("vehicle", smooth=False)
