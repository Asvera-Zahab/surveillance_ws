"""Turn a pixel of the fixed surveillance camera into a point on the floor."""
import math

import numpy as np


class GroundProjector:
    """Pinhole model of the Gazebo camera (SDF convention: x forward, y left, z up)."""

    def __init__(self, x, y, z, pitch, yaw, hfov, width=640, height=480):
        cy_, sy_ = math.cos(yaw), math.sin(yaw)
        cp, sp = math.cos(pitch), math.sin(pitch)
        rz = np.array([[cy_, -sy_, 0], [sy_, cy_, 0], [0, 0, 1]])
        ry = np.array([[cp, 0, sp], [0, 1, 0], [-sp, 0, cp]])
        self.R = rz @ ry
        self.C = np.array([x, y, z], dtype=float)
        self.hfov = hfov
        self.set_size(width, height)

    def set_size(self, width, height):
        self.w, self.h = width, height
        self.f = (width / 2.0) / math.tan(self.hfov / 2.0)

    def pixel_to_ground(self, u, v, floor_z=0.0):
        """Return (x, y) in the map frame, or None if the ray never hits the floor."""
        d_cam = np.array([1.0, -(u - self.w / 2.0) / self.f,
                          -(v - self.h / 2.0) / self.f])
        d = self.R @ d_cam
        if d[2] >= -1e-6:
            return None
        t = (floor_z - self.C[2]) / d[2]
        p = self.C + t * d
        return float(p[0]), float(p[1])

    def ground_to_pixel(self, x, y, z=0.0):
        d = self.R.T @ (np.array([x, y, z]) - self.C)
        if d[0] <= 0:
            return None
        return (self.w / 2.0 - self.f * d[1] / d[0],
                self.h / 2.0 - self.f * d[2] / d[0])
