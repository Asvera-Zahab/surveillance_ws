import math

from vision_perception.ground_projection import GroundProjector


def make():
    return GroundProjector(-4.5, -4.5, 2.5, 0.5, 0.785, 1.2)


def test_round_trip_patrol_points():
    g = make()
    for x, y in [(-2.5, 2.5), (2.5, -2.5), (0.0, 0.0), (2.5, 2.5)]:
        u, v = g.ground_to_pixel(x, y)
        assert 0 <= u <= 640 and 0 <= v <= 480
        gx, gy = g.pixel_to_ground(u, v)
        assert math.hypot(gx - x, gy - y) < 1e-6


def test_level_camera_never_hits_floor():
    level = GroundProjector(-4.5, -4.5, 2.5, 0.0, 0.785, 1.2)
    assert level.pixel_to_ground(320, 240) is None
