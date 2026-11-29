"""Line-of-sight waypoint pruning (Chapter 5 of the MIL document)."""


class WaypointPruner:
    """Keep only the turning points of a grid path that are needed."""

    def __init__(self, grid_map, margin=1):
        """Store the map and the extra safety margin in cells."""
        self.map = grid_map
        self.margin = int(margin)

    def prune(self, path):
        """Return the pruned list of cells (first and last cell are kept)."""
        if len(path) <= 2:
            return list(path)
        pruned = [path[0]]
        i = 0
        last = len(path) - 1
        while i < last:
            j = last
            while j > i + 1 and not self.line_of_sight(path[i], path[j]):
                j -= 1
            pruned.append(path[j])
            i = j
        return pruned

    def line_of_sight(self, a, b):
        """Return True if the straight segment a-b only crosses free cells."""
        m = self.margin
        for ci, cj in self.bresenham(a[0], a[1], b[0], b[1]):
            for di in range(-m, m + 1):
                for dj in range(-m, m + 1):
                    if not self.map.is_free(ci + di, cj + dj):
                        return False
        return True

    @staticmethod
    def bresenham(x0, y0, x1, y1):
        """Return every grid cell on the segment (x0, y0) to (x1, y1)."""
        cells = []
        dx = abs(x1 - x0)
        dy = abs(y1 - y0)
        x, y = x0, y0
        sx = 1 if x1 > x0 else -1
        sy = 1 if y1 > y0 else -1
        if dx >= dy:
            err = dx // 2
            while x != x1:
                cells.append((x, y))
                err -= dy
                if err < 0:
                    y += sy
                    err += dx
                x += sx
        else:
            err = dy // 2
            while y != y1:
                cells.append((x, y))
                err -= dx
                if err < 0:
                    x += sx
                    err += dy
                y += sy
        cells.append((x1, y1))
        return cells
