"""Render the 3.8 camera comparison with Pillow and the existing Fengari cache."""

import argparse
import configparser
import csv
from dataclasses import dataclass
from math import atan2, cos, degrees, inf, radians, sin, tan
import os
from pathlib import Path
import subprocess
import tempfile

from PIL import Image, ImageDraw, ImageFont


ROOT = Path(__file__).resolve().parents[1]
STOCK_INI = Path(r"C:\Program Files (x86)\Steam\steamapps\common\assettocorsa\system\cfg\chase_cam.ini")
CAMERA = ROOT / "mod/extension/lua/chaser-camera/noctis/camera.lua"
OUTPUT = ROOT / "noctis-show/cameras-3.8.png"
ASPECT = 16 / 9
LANE = 3.65


@dataclass(frozen=True)
class Car:
    roof: float
    width: float
    length: float


@dataclass(frozen=True)
class Pose:
    distance: float  # Behind the player car's rear bumper.
    eye: float
    pitch: float  # Degrees above the horizon.
    fov: float  # Vertical.

    def view(self, point):
        x, y, z = point
        y, z = y - self.eye, z + self.distance
        angle = radians(self.pitch)
        return x, y * cos(angle) - z * sin(angle), z * cos(angle) + y * sin(angle)

    def project(self, point):
        x, y, z = point
        scale = z * tan(radians(self.fov / 2))
        return x / (scale * ASPECT), y / scale


@dataclass(frozen=True)
class Framing:
    pose: Pose
    width: float
    height: float
    road: float


def noctis_geometry(cache):
    poses = {}
    result = subprocess.check_output(
        ["node", str(ROOT / "tools/check_camera.js"), str(cache.resolve()), str(CAMERA), "--geometry"],
        cwd=ROOT, text=True,
    )
    for row in csv.reader(result.splitlines()):
        roof, width, length, index, speed, distance, eye, pitch, fov, frame_w, frame_h, road = map(float, row)
        poses[Car(roof, width, length), int(index), int(speed)] = Framing(
            Pose(distance, eye, pitch, fov), frame_w, frame_h, road
        )
    return poses


def stock_geometry(ini, car, index):
    # CSP Base on level ground, straight ahead, with its default G-forces off.
    # The test car's CoG is 0.50 m above ground and 0.15 m behind its bounding-box centre.
    config = ini[f"CHASE_{index - 1}"]
    arm = config.getfloat("DISTANCE") + 1.6
    lift = config.getfloat("HEIGHT") - 0.3
    pitch = degrees(atan2(1 - lift, arm + 1) + config.getfloat("PITCH")) - 5
    pose = Pose(arm - car.length / 2 + 0.15, 0.50 + lift, pitch, 60)
    points = (
        (0.50, 0.20, 0), (0.50, car.roof * 0.57, 0),
        (0.41, car.roof, 0.32 * car.length), (0.41, car.roof, 0.68 * car.length),
        (0.48, 0.21, car.length), (0.48, car.roof * 0.50, car.length),
        (0.39, 0, 0.20 * car.length), (0.39, 0, 0.79 * car.length),
    )
    projected = [pose.project(pose.view((x * car.width, y, z))) for x, y, z in points]
    xs, ys = zip(*projected)
    width = min(1, max(xs))
    height = (min(1, max(ys)) - max(-1, min(ys))) / 2
    clearance = pose.eye - car.roof
    road = pose.eye * (pose.distance + 0.68 * car.length) / clearance - pose.distance - car.length if clearance > 0 else inf
    return Framing(pose, width, height, road)


def clip_near(points):
    """Clip a polygon or segment in camera space before dividing by depth."""
    result = []
    for start, end in zip(points[-1:] + points[:-1], points):
        start_visible, end_visible = start[2] >= 0.4, end[2] >= 0.4
        if start_visible != end_visible:
            fraction = (0.4 - start[2]) / (end[2] - start[2])
            result.append(tuple(a + (b - a) * fraction for a, b in zip(start, end)))
        if end_visible:
            result.append(end)
    return result


def render_panel(framing, player, size, accent):
    pose = framing.pose
    width, height = size
    panel = Image.new("RGB", size, "#202b34")
    draw = ImageDraw.Draw(panel)

    def pixels(points):
        return [
            ((x + 1) * width / 2, (1 - y) * height / 2)
            for x, y in map(pose.project, clip_near([pose.view(point) for point in points]))
        ]

    def polygon(points, fill, outline=None):
        screen = pixels(points)
        if len(screen) >= 3:
            draw.polygon(screen, fill=fill, outline=outline)

    def road_strip(x0, x1, z0, z1, color):
        polygon([(x0, 0, z0), (x1, 0, z0), (x1, 0, z1), (x0, 0, z1)], color)

    horizon = round(height / 2 * (1 + tan(radians(pose.pitch)) / tan(radians(pose.fov / 2))))
    draw.rectangle((0, horizon, width, height), fill="#181f25")
    draw.line((0, horizon, width, horizon), fill="#42535c")
    edge = LANE * 1.5
    road_strip(-edge - 0.45, edge + 0.45, -10, 160, "#303b41")
    road_strip(-edge, edge, -10, 160, "#41494e")
    for x in (-edge, edge):
        road_strip(x - 0.065, x + 0.065, -10, 160, "#95a0a3")
    for x in (-LANE / 2, LANE / 2):
        for z in range(-8, 160, 7):
            road_strip(x - 0.055, x + 0.055, z, z + 3.2, "#b7b9ac")
        if framing.road < 150:
            z = player.length + framing.road
            road_strip(x - 0.22, x + 0.22, z, z + 0.8, accent)

    def vehicle(car, x, z, line_color, player_car=False):
        def strip(rear, front, fill):
            polygon([rear[0], rear[1], front[1], front[0]], fill, line_color)

        def ring(fraction, y, width_fraction):
            half = width_fraction * car.width
            return ((x - half, y, z + fraction * car.length), (x + half, y, z + fraction * car.length))

        body = "#263c43" if player_car else "#32383c"
        glass = "#15292f" if player_car else "#242d32"
        rear, rear_top = ring(0, 0.20, 0.50), ring(0, car.roof * 0.57, 0.50)
        nose, nose_low = ring(1, car.roof * 0.50, 0.48), ring(1, 0.21, 0.48)
        shoulder_back = ring(0.26, car.roof * 0.62, 0.49)
        shoulder_front = ring(0.76, car.roof * 0.60, 0.49)
        roof_back, roof_front = ring(0.32, car.roof, 0.41), ring(0.68, car.roof, 0.41)
        for side in (-1, 1):
            for fraction in (0.20, 0.79):
                wheel_x = x + side * car.width * 0.39
                wheel_z = z + fraction * car.length
                tire = [
                    (wheel_x, 0.24 + 0.24 * sin(radians(angle)), wheel_z + 0.24 * cos(radians(angle)))
                    for angle in range(0, 360, 30)
                ]
                polygon(tire, "#192125", line_color)
        for side in (0, 1):
            polygon([ring_points[side] for ring_points in
                     (rear, rear_top, shoulder_back, shoulder_front, nose, nose_low)], body, line_color)
            polygon([ring_points[side] for ring_points in
                     (shoulder_back, roof_back, roof_front, shoulder_front)], glass, line_color)
        strip(shoulder_front, nose, body)
        strip(roof_front, shoulder_front, glass)
        strip(roof_back, roof_front, body)
        strip(shoulder_back, roof_back, glass)
        strip(rear_top, shoulder_back, body)
        strip(rear, rear_top, body)
        for side in (-1, 1):
            tail_x = x + side * car.width * 0.34
            y = 0.42 * car.roof
            polygon(
                [(tail_x + dx, y + dy, z - 0.01) for dx, dy in
                 [(-0.10, -0.025), (0.10, -0.025), (0.10, 0.025), (-0.10, 0.025)]],
                "#f5a073",
            )

    traffic = Car(1.43, 1.84, 4.60)
    for side in (-1, 1):
        vehicle(traffic, side * LANE, player.length + 25, "#e2ddd0")
    vehicle(player, 0, 0, accent, True)
    return panel


def render_sheet(noctis, stock, car):
    accent, stock_color, muted = "#8de6d8", "#d6c6a7", "#adbfc7"
    card_w, card_h = 400, 225
    margin, gutter, header = 32, 16, 124
    row_h = 310
    sheet = Image.new("RGB", (2 * margin + 4 * card_w + 3 * gutter, header + 2 * row_h + 34), "#10181e")
    draw = ImageDraw.Draw(sheet)
    title, label, detail = (ImageFont.load_default(size=n) for n in (32, 20, 15))
    draw.text((margin, 24), "Noctis 3.8 camera comparison", font=title, fill="#eef5f4")
    draw.text((margin, 72), "1.44 m car on a three-lane road. Side-lane traffic starts 25 m beyond its front bumper.", font=detail, fill=muted)
    for row, speed in enumerate((0, 250)):
        for col, (name, framing, color) in enumerate((
            ("CSP Base · CHASE_0", stock[1], stock_color),
            ("Noctis · Chase", noctis[car, 1, speed], accent),
            ("CSP Base · CHASE_1", stock[2], stock_color),
            ("Noctis · Gap", noctis[car, 2, speed], accent),
        )):
            x, y = margin + col * (card_w + gutter), header + row * row_h
            draw.text((x, y), name, font=label, fill=color)
            draw.text((x + card_w, y + 3), f"{speed} km/h", font=detail, fill=muted, anchor="ra")
            sheet.paste(render_panel(framing, car, (card_w, card_h), color), (x, y + 30))
            draw.rectangle((x, y + 30, x + card_w - 1, y + 30 + card_h - 1), outline="#59686e")
            p = framing.pose
            notes = f"{p.distance:.2f} m back    {p.eye:.2f} m high    {p.pitch:+.1f}° pitch    {p.fov:.0f}° FOV"
            draw.text((x, y + 263), notes, font=detail, fill=muted)
            road = f"{framing.road:.1f} m" if framing.road != inf else "blocked"
            draw.text((x, y + 284), f"Car width {framing.width:.0%}    Road beyond roof {road}", font=detail, fill=color)
    draw.text(
        (margin, header + 2 * row_h), "Flat road · vertical FOV · CSP Base uses the installed stock INI · Noctis strength 1.59",
        font=detail, fill=muted,
    )
    sheet.save(OUTPUT)


def print_table(noctis, ini, cars):
    print("| Roof | View | Back | Eye | Over roof | Pitch | FOV | Width x height | Width at 250 | Road ahead |")
    print("|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|")
    for car in cars:
        for index, name in enumerate(("Chase", "Gap"), 1):
            stock = stock_geometry(ini, car, index)
            for label, slow, highway, fast in (
                (f"CSP Base {index}", stock, stock, stock),
                (name, noctis[car, index, 0], noctis[car, index, 250], noctis[car, index, 300]),
            ):
                a, b = slow.pose, fast.pose
                row = [f"{car.roof:.2f}", label,
                       f"{a.distance:.2f} / {b.distance:.2f}", f"{a.eye:.2f} / {b.eye:.2f}",
                       f"{a.eye-car.roof:+.2f} / {b.eye-car.roof:+.2f}",
                       f"{a.pitch:+.1f} / {b.pitch:+.1f}", f"{a.fov:.0f} / {b.fov:.1f}",
                       f"{slow.width:.0%} × {slow.height:.0%} / {fast.width:.0%} × {fast.height:.0%}", f"{highway.width:.1%}",
                       f"{slow.road:.1f} / {fast.road:.1f}" if slow.road != inf else "Blocked"]
                print("| " + " | ".join(row) + " |")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=Path(os.environ.get("NR_LUA_CACHE") or Path(tempfile.gettempdir()) / "nr-luaparse"))
    parser.add_argument("--stock-ini", type=Path, default=STOCK_INI)
    parser.add_argument("--table", action="store_true", help="Print the framing measurements")
    args = parser.parse_args()
    ini = configparser.ConfigParser()
    with args.stock_ini.open(encoding="utf-8-sig") as source:
        ini.read_file(source)
    noctis = noctis_geometry(args.cache)
    cars = sorted({car for car, _, _ in noctis}, key=lambda car: car.roof)
    car = next(car for car in cars if car.roof == 1.44)
    render_sheet(noctis, {index: stock_geometry(ini, car, index) for index in (1, 2)}, car)
    if args.table:
        print_table(noctis, ini, cars)


if __name__ == "__main__":
    main()
