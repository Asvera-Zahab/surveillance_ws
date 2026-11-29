"""Tests for the waypoint pruner."""

from custom_navigation.astar import AStarPlanner
from custom_navigation.grid_utils import GridMap
from custom_navigation.pruner import WaypointPruner
import numpy as np


def test_pruning_reduces_waypoints_and_stays_collision_free():
    """Keep the endpoints, drop most cells and keep every segment clear."""
    grid = np.zeros((40, 40), dtype=bool)
    grid[20, 0:30] = True
    gm = GridMap(grid, 0.05)
    raw = AStarPlanner(gm).plan((2, 2), (37, 2))
    pruner = WaypointPruner(gm, margin=0)
    pruned = pruner.prune(raw)
    assert pruned[0] == raw[0] and pruned[-1] == raw[-1]
    assert len(pruned) < len(raw) / 3
    for a, b in zip(pruned[:-1], pruned[1:]):
        assert pruner.line_of_sight(a, b)


def test_short_paths_are_unchanged():
    """Return paths with two cells or fewer untouched."""
    pruner = WaypointPruner(GridMap(np.zeros((5, 5), dtype=bool), 0.05))
    assert pruner.prune([(0, 0), (1, 1)]) == [(0, 0), (1, 1)]
