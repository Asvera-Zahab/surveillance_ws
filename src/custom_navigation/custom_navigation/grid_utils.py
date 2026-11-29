"""Occupancy grid helpers for the custom navigation package."""

import math

import numpy as np
from scipy.ndimage import binary_dilation


class GridMap:
    """Boolean occupancy grid indexed as grid[i, j] (i along x, j along y)."""

    MOVES_8 = [(-1, 0), (1, 0), (0, -1), (0, 1),
               (-1, -1), (-1, 1), (1, -1), (1, 1)]

    def __init__(self, occupied, resolution, origin_x=0.0, origin_y=0.0):
        """Create a map from a boolean array where True means occupied."""
        self.grid = np.asarray(occupied, dtype=bool)
        self.W, self.H = self.grid.shape
        self.resolution = float(resolution)
        self.origin_x = float(origin_x)
        self.origin_y = float(origin_y)

    @classmethod
    def from_occupancy_grid(cls, msg, occ_threshold=50, unknown_is_occupied=True):
        """Build a map from a nav_msgs/OccupancyGrid message."""
        info = msg.info
        data = np.asarray(msg.data, dtype=np.int16).reshape(info.height, info.width)
        occupied = data >= occ_threshold
        if unknown_is_occupied:
            occupied = occupied | (data < 0)
        # ROS stores rows along y, so transpose to get grid[i, j] = [x, y].
        return cls(occupied.T, info.resolution,
                   info.origin.position.x, info.origin.position.y)

    def copy(self):
        """Return an independent copy of this map."""
        return GridMap(self.grid.copy(), self.resolution,
                       self.origin_x, self.origin_y)

    def inflate(self, radius):
        """Grow obstacles by radius metres (circular kernel) and return self."""
        r = int(math.ceil(radius / self.resolution))
        if r > 0:
            y, x = np.ogrid[-r:r + 1, -r:r + 1]
            disk = (x * x + y * y) <= r * r
            self.grid = binary_dilation(self.grid, structure=disk)
        return self

    def is_free(self, i, j):
        """Return True if cell (i, j) is inside the map and not occupied."""
        return 0 <= i < self.W and 0 <= j < self.H and not self.grid[i, j]

    def is_free_world(self, x, y):
        """Return True if the world point (x, y) lies in a free cell."""
        i, j = self.world_to_cell(x, y)
        return self.is_free(i, j)

    def world_to_cell(self, x, y):
        """Convert world coordinates in metres to cell indices."""
        return (int(math.floor((x - self.origin_x) / self.resolution)),
                int(math.floor((y - self.origin_y) / self.resolution)))

    def cell_to_world(self, i, j):
        """Convert cell indices to the world coordinates of the cell centre."""
        return (self.origin_x + (i + 0.5) * self.resolution,
                self.origin_y + (j + 0.5) * self.resolution)

    def neighbors(self, i, j):
        """Yield ((ni, nj), cost) for free 8-connected neighbours (cost in cells)."""
        for di, dj in self.MOVES_8:
            ni, nj = i + di, j + dj
            if not self.is_free(ni, nj):
                continue
            if di != 0 and dj != 0:
                # No cutting corners between two diagonal obstacles.
                if not (self.is_free(i + di, j) and self.is_free(i, j + dj)):
                    continue
                yield (ni, nj), math.sqrt(2.0)
            else:
                yield (ni, nj), 1.0

    def nearest_free(self, cell, max_radius=20):
        """Return the closest free cell to cell, or None if none is close."""
        ci, cj = cell
        if self.is_free(ci, cj):
            return (ci, cj)
        for r in range(1, max_radius + 1):
            best, best_d = None, float('inf')
            for di in range(-r, r + 1):
                for dj in range(-r, r + 1):
                    if max(abs(di), abs(dj)) != r:
                        continue
                    if self.is_free(ci + di, cj + dj):
                        d = di * di + dj * dj
                        if d < best_d:
                            best, best_d = (ci + di, cj + dj), d
            if best is not None:
                return best
        return None
