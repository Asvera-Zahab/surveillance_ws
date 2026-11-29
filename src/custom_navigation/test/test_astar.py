"""Tests for the A* planner."""

from custom_navigation.astar import AStarPlanner
from custom_navigation.grid_utils import GridMap
import numpy as np


def wall_map(gap=True):
    """Return a 30x30 map with a vertical wall, optionally with a gap."""
    grid = np.zeros((30, 30), dtype=bool)
    grid[15, :] = True
    if gap:
        grid[15, 24:27] = False
    return GridMap(grid, 0.05)


def test_path_goes_through_the_gap():
    """Find a valid collision-free path around the wall."""
    gm = wall_map()
    path = AStarPlanner(gm).plan((2, 2), (27, 2))
    assert path is not None
    assert path[0] == (2, 2) and path[-1] == (27, 2)
    assert all(gm.is_free(i, j) for i, j in path)
    assert any(j >= 24 for _, j in path)


def test_no_path_when_wall_is_closed():
    """Return None when the goal is unreachable."""
    assert AStarPlanner(wall_map(gap=False)).plan((2, 2), (27, 2)) is None


def test_start_inside_obstacle_returns_none():
    """Return None if the start cell is occupied."""
    assert AStarPlanner(wall_map()).plan((15, 5), (27, 2)) is None


def test_inflate_and_world_conversion():
    """Inflate obstacles and convert between cells and world coordinates."""
    gm = wall_map()
    gm.inflate(0.1)
    assert not gm.is_free(13, 5)
    x, y = gm.cell_to_world(4, 6)
    assert gm.world_to_cell(x, y) == (4, 6)
