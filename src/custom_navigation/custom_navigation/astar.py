"""A* global planner on an 8-connected occupancy grid."""

import heapq
import math


class AStarPlanner:
    """A* search with the octile heuristic (Chapter 4 of the MIL document)."""

    def __init__(self, grid_map):
        """Store the grid map to search."""
        self.map = grid_map

    @staticmethod
    def octile(a, b):
        """Return the octile distance between two cells (in cell units)."""
        dx = abs(a[0] - b[0])
        dy = abs(a[1] - b[1])
        return max(dx, dy) + (math.sqrt(2.0) - 1.0) * min(dx, dy)

    def plan(self, start, goal):
        """Return a list of (i, j) cells from start to goal, or None."""
        start = tuple(start)
        goal = tuple(goal)
        if not self.map.is_free(*start) or not self.map.is_free(*goal):
            return None
        g_cost = {start: 0.0}
        parent = {}
        closed = set()
        open_heap = [(self.octile(start, goal), 0.0, start)]
        while open_heap:
            _, g_cur, node = heapq.heappop(open_heap)
            if node in closed:
                continue
            closed.add(node)
            if node == goal:
                return self._reconstruct(parent, start, goal)
            for nb, cost in self.map.neighbors(*node):
                if nb in closed:
                    continue
                g_new = g_cur + cost
                if g_new < g_cost.get(nb, float('inf')):
                    g_cost[nb] = g_new
                    parent[nb] = node
                    f_new = g_new + self.octile(nb, goal)
                    heapq.heappush(open_heap, (f_new, g_new, nb))
        return None

    @staticmethod
    def _reconstruct(parent, start, goal):
        """Trace parent pointers back from goal to start."""
        path = [goal]
        node = goal
        while node != start:
            node = parent[node]
            path.append(node)
        path.reverse()
        return path
