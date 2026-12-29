"""The cars of the Comic 3D pack: one builder, one params.json per vehicle class (data/vehicles.json).

Facing -y, on z = 0, exactly the class's size (width, height, length), which is also its collision box.
Colour slots are read by core/art/vehicle.gdshader in this order.
"""

PAINT, CABIN, GLASS, TYRE, LAMP, TRIM, ACCENT, TAIL = range(8)


def build(p, mesh, rig):
    width, height, length = p["size"]
    hw, hl = width / 2, length / 2
    wr = p["wheel_radius"]
    floor = wr * 0.7  # the underside of the body
    belt = height * p["belt"]  # where the body ends and the windows start
    body = hw - 0.07  # the wheels stick out past the body
    m = mesh.Mesh()

    # Lower body: chamfered nose and tail, the hood falling a little towards the front.
    m.prism([(-hl + 0.04, floor, body), (-hl + 0.04, belt - p["nose_drop"], body), (-hl + 0.3, belt - p["nose_drop"] * 0.4, body),
             (-hl + p["cabin"][0] * length, belt, body), (hl - 0.18, belt, body), (hl - 0.04, belt - 0.14, body),
             (hl - 0.04, floor, body)], PAINT)
    for end in (-1, 1):
        m.box((0, end * (hl - 0.05), floor + 0.07), (body * 2 + 0.02, 0.1, 0.16), TRIM)

    # Cabin: windscreen foot, roof front, roof rear, rear window foot, as shares of the length.
    y0, y1, y2, y3 = (-hl + share * length for share in p["cabin"])
    low, top = body - 0.03, body - p["tumblehome"]
    foot = belt - 0.04
    m.prism([(y0, foot, low), (y1, height, top), (y2, height, top), (y3, foot, low)], CABIN)

    def on(a, b, t, lift):
        """A point a share `t` of the way up the slope a -> b (y, z, half width), lifted off it along y."""
        return (a[0] + (b[0] - a[0]) * t + lift, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t)

    for a, b, out in (((y0, foot, low), (y1, height, top), -0.035), ((y3, foot, low), (y2, height, top), 0.035)):
        bottom, upper = on(a, b, 0.14, out), on(a, b, 0.86, out)
        inner_bottom, inner_upper = on(a, b, 0.14, -out), on(a, b, 0.86, -out)
        m.prism([(y, z, w - 0.09) for y, z, w in (bottom, upper, inner_upper, inner_bottom)], GLASS)

    # Side windows: the cabin's side, split by pillars.
    z0, z1 = belt + (height - belt) * 0.16, height - (height - belt) * 0.18

    def cabin_y(z, a, b):
        return a + (b - a) * (z - foot) / (height - foot)

    def half(z):
        return low + (top - low) * (z - foot) / (height - foot) + 0.02

    count = p["windows"]
    start, end = (cabin_y(z0, y0, y1) + 0.12, cabin_y(z0, y3, y2) - 0.12)
    end = start + (end - start) * p.get("glazed", 1.0)  # vans are blind behind the front seats
    step = (end - start) / count
    for i in range(count):
        a, b = start + step * i + 0.05, start + step * (i + 1) - 0.05
        at = max(a, cabin_y(z1, y0, y1) + 0.1)
        bt = min(b, cabin_y(z1, y3, y2) - 0.1)
        m.prism([(a, z0, half(z0)), (at, z1, half(z1)), (bt, z1, half(z1)), (b, z0, half(z0))], GLASS)

    # Wheels and hubs, the hubs flush with the class's width.
    for y in (-hl + p["axle_front"], hl - p["axle_rear"]):
        for side in (-1, 1):
            m.cylinder((side * (hw - 0.15), y, wr), wr, 0.28, TYRE, segments=12)
            m.cylinder((side * (hw - 0.02), y, wr), wr * 0.45, 0.04, TRIM, segments=8)

    for side in (-1, 1):
        x = side * body * 0.64
        m.box((x, -hl + 0.05, belt - p["nose_drop"] - 0.14), (body * 0.42, 0.1, 0.14), LAMP)
        m.box((x, hl - 0.05, belt - 0.26), (body * 0.42, 0.08, 0.12), TAIL)
        m.box((side * body, y0 + 0.14, belt + 0.02), (0.14, 0.1, 0.1), TRIM)  # mirrors, out to the full width

    for extra in p.get("extras", []):
        _extra(m, extra, p, y0, y1, y2, y3, body, belt, height, floor, hl)
    m.finish("vehicle", smooth=False)


def _extra(m, name, p, y0, y1, y2, y3, body, belt, height, floor, hl):
    if name == "sign":  # the taxi's lamp: the roof is lowered by `sign_height`, so the class height holds
        m.box((0, (y1 + y2) / 2, height + p["sign_height"] / 2 - 0.01), (body * 0.9, 0.34, p["sign_height"] + 0.02), ACCENT)
    elif name == "doors":  # the police's dark doors and boot
        for side in (-1, 1):
            m.box((side * (body + 0.005), (y0 + y3) / 2 + 0.1, (floor + belt) / 2 + 0.02), (0.03, (y3 - y0) * 0.55, belt - floor - 0.12), ACCENT)
        m.box((0, (y3 + hl) / 2 - 0.02, belt), (body * 1.5, (hl - y3) * 0.75, 0.04), ACCENT)
        m.box((0, (-hl + y0) / 2 + 0.08, belt - p["nose_drop"] * 0.35), (body * 1.3, (y0 + hl) * 0.55, 0.06), ACCENT)
    elif name == "spoiler":
        for side in (-1, 1):
            m.box((side * body * 0.6, hl - 0.22, belt + 0.08), (0.08, 0.12, 0.2), TRIM)
        m.box((0, hl - 0.2, belt + 0.2), (body * 1.9, 0.28, 0.07), CABIN)
    elif name == "stripes":  # racing stripes over the hood and roof
        for side in (-1, 1):
            x = side * 0.2
            m.box((x, (y1 + y2) / 2, height - 0.005), (0.18, y2 - y1, 0.03), ACCENT)
            m.box((x, (-hl + y0) / 2 + 0.06, belt - p["nose_drop"] * 0.35), (0.18, (y0 + hl) * 0.7, 0.05), ACCENT)
    elif name == "plates":  # armour: a band round the sides, roof hatches and a ram bar
        for side in (-1, 1):
            m.box((side * (body + 0.02), 0.1, belt - 0.3), (0.06, hl * 1.55, 0.3), ACCENT)
        for y in (y1 + 0.7, y2 - 0.7):
            m.box((0, y, height - 0.01), (body * 0.9, 0.7, 0.06), ACCENT)
        m.box((0, -hl + 0.06, floor + 0.3), (body * 1.7, 0.12, 0.12), ACCENT)
    elif name == "roof_units":  # the bus's vents
        for y in (-0.25, 0.22):
            m.box((0, y * hl * 2, height - 0.04), (body * 1.2, hl * 0.4, 0.1), ACCENT)
    elif name == "cross":  # the ambulance's red stripe along both sides and a cross on each cabin side and the roof
        for side in (-1, 1):
            m.box((side * (body + 0.005), (y0 + y3) / 2, floor + (belt - floor) * 0.45), (0.03, (y3 - y0) * 0.9, 0.18), ACCENT)
            x = side * (body - p["tumblehome"] * 0.45)
            cy, cz = (y2 + y3) / 2 - 0.35, belt + (height - belt) * 0.5
            m.box((x, cy, cz), (0.04, 0.16, 0.5), ACCENT)
            m.box((x, cy, cz), (0.04, 0.5, 0.16), ACCENT)
        m.box((0, (y1 + y2) / 2, height - 0.005), (0.16, 0.9, 0.04), ACCENT)
        m.box((0, (y1 + y2) / 2, height - 0.005), (0.9, 0.16, 0.04), ACCENT)
    elif name == "ladder":  # the fire truck's roof ladder, hose reel and white side band
        for side in (-1, 1):
            m.box((side * body * 0.33, (y3 + hl) / 2 - 0.1, belt + 0.1), (0.08, hl - y3 - 0.7, 0.1), ACCENT)
            m.box((side * (body + 0.005), (y3 + hl) / 2, floor + (belt - floor) * 0.5), (0.03, hl - y3 - 0.3, 0.22), ACCENT)
        y = y3 + 0.45
        while y < hl - 0.5:
            m.box((0, y, belt + 0.1), (body * 0.66, 0.06, 0.08), ACCENT)
            y += 0.55
        m.box((0, hl - 0.45, belt + 0.25), (body * 0.7, 0.5, 0.4), TRIM)
    elif name == "cargo":  # the truck's box body behind the cab
        top, bottom = height, belt - 0.1
        m.box((0, (y3 + hl) / 2 + 0.03, (top + bottom) / 2), (body * 2 - 0.04, hl - y3 - 0.1, top - bottom), ACCENT)
        m.box((0, y3 - 0.02, (top + bottom) / 2), (body * 1.2, 0.06, top - bottom - 0.3), TRIM)
    elif name == "tow":  # the tow truck's bed, crane boom with its hook, wheel lift and roof beacon
        bed = belt + 0.06
        m.box((0, (y3 + hl) / 2 + 0.02, bed), (body * 2 - 0.06, hl - y3 - 0.12, 0.12), TRIM)
        for side in (-1, 1):
            m.box((side * (body - 0.04), (y3 + hl) / 2 + 0.02, bed + 0.16), (0.08, hl - y3 - 0.2, 0.22), PAINT)
            # The boom: two arms rising from behind the cab to the tail.
            m.capsule((side * 0.28, y3 + 1.3, bed + 0.12), (side * 0.2, hl - 0.25, height * 0.9), 0.09, 0.07, ACCENT)
        m.box((0, hl - 0.25, height * 0.9), (0.6, 0.16, 0.16), ACCENT)
        m.box((0, hl - 0.18, height * 0.9 - 0.45), (0.05, 0.05, 0.75), TRIM)  # the cable
        m.box((0, hl - 0.18, height * 0.9 - 0.86), (0.18, 0.08, 0.14), TRIM)  # the hook
        m.box((0, hl - 0.12, floor + 0.12), (body * 1.4, 0.2, 0.12), TRIM)  # wheel lift
        m.box((0, (y1 + y2) / 2, height - 0.01), (body * 1.2, 0.24, 0.08), ACCENT)  # beacon bar
    else:
        raise ValueError(f"unknown extra {name!r}")
