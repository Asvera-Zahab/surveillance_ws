#!/usr/bin/env python3
"""Offline check of the whole alert-to-motion chain, with no ROS or Gazebo.

It uses the project's own code: the camera projection, the standoff goal, A*,
pruning, B-spline smoothing and the MPC tracker, on the real saved map, with a
simple unicycle robot. It proves the maths and the frames line up; it does not
replace the live Gazebo run.   Usage: python3 tools/offline_integration_check.py
"""
import math
import os
import sys

import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, 'src', 'custom_navigation'))
sys.path.insert(0, os.path.join(ROOT, 'src', 'vision_perception'))

from custom_navigation.astar import AStarPlanner            # noqa: E402
from custom_navigation.bspline import smooth_path           # noqa: E402
from custom_navigation.grid_utils import GridMap            # noqa: E402
from custom_navigation.mpc import PathTracker, UnicycleMPC  # noqa: E402
from custom_navigation.pruner import WaypointPruner         # noqa: E402
from vision_perception.ground_projection import GroundProjector  # noqa: E402
from vision_perception.standoff import standoff_goal        # noqa: E402

RES, ORIGIN = 0.05, (-5.35, -5.35)
ROBOT_RADIUS, MARGIN = 0.22, 0.10
results = []


def check(name, ok, detail=''):
    results.append(ok)
    print(('PASS  ' if ok else 'FAIL  ') + name + (f'  ({detail})' if detail else ''))


def load_map():
    pix = np.array(Image.open(os.path.join(
        ROOT, 'src/surveillance_bringup/maps/surveillance_map.pgm')).convert('L'),
        dtype=float)
    prob = (255.0 - pix) / 255.0                   # negate: 0
    data = np.where(prob >= 0.65, 100, np.where(prob < 0.196, 0, -1))
    data = np.flipud(data)                         # PGM row 0 is the top (max y)
    return data                                    # data[row=y, col=x]


def make_grids(data):
    occ = (data >= 50) | (data < 0)
    raw = GridMap(occ.T, RES, *ORIGIN)
    plan = raw.copy().inflate(ROBOT_RADIUS + MARGIN)
    check_map = raw.copy().inflate(ROBOT_RADIUS)
    return raw, plan, check_map


def plan_path(plan, check_map, start, goal_xy):
    """Same steps as planner_node.on_goal."""
    s = plan.nearest_free(plan.world_to_cell(*start))
    g = plan.nearest_free(plan.world_to_cell(*goal_xy))
    cells = AStarPlanner(plan).plan(s, g)
    if cells is None:
        return None
    pruned = WaypointPruner(plan, 1).prune(cells)
    pr = np.array([plan.cell_to_world(*c) for c in pruned])
    pr[0] = start
    if g == plan.world_to_cell(*goal_xy):
        pr[-1] = goal_xy
    return smooth_path(pr, is_clear=check_map.is_free_world, spacing=0.05)


def drive(path, state, tracker, clearance, seconds=200.0, dt=0.1, stop_at=None):
    """Unicycle robot under the MPC tracker. Returns (state, reached, min_clear)."""
    tracker.set_path(path)
    x, y, th = state
    min_clear, t = 1e9, 0.0
    while t < seconds:
        v, w, done = tracker.step((x, y, th))
        if done:
            return (x, y, th), True, min_clear
        x += v * math.cos(th) * dt
        y += v * math.sin(th) * dt
        th += w * dt
        i, j = int((x - ORIGIN[0]) / RES), int((y - ORIGIN[1]) / RES)
        min_clear = min(min_clear, clearance[i, j] * RES)
        t += dt
        if stop_at is not None and t >= stop_at:
            return (x, y, th), False, min_clear
    return (x, y, th), False, min_clear


def main():
    data = load_map()
    raw, plan, check_map = make_grids(data)
    clearance = distance_transform_edt(~raw.grid)          # cells to nearest obstacle
    print(f'map {data.shape[1]}x{data.shape[0]}, origin {ORIGIN}, {RES} m/cell')

    # 1. map frame matches the world: walls at +-5, obstacles at (2,1.5) and (-2,-2)
    check('map: room centre free', raw.is_free_world(0.0, 0.0))
    check('map: obstacle_1 at (2, 1.5) occupied', not raw.is_free_world(2.0, 1.5))
    check('map: obstacle_2 at (-2, -2) occupied', not raw.is_free_world(-2.0, -2.0))
    check('map: wall at x=5 occupied', not raw.is_free_world(4.98, 0.0))

    # 2. camera sees the patrol points and maps pixels back to the floor
    cam = GroundProjector(-4.5, -4.5, 2.5, 0.5, 0.785, 1.2)
    for name, p in (('A', (-2.5, 2.5)), ('B', (2.5, -2.5)), ('mid', (0.0, 0.0))):
        px = cam.ground_to_pixel(*p)
        inside = px is not None and 0 <= px[0] < 640 and 0 <= px[1] < 480
        back = cam.pixel_to_ground(*px) if px else None
        err = math.hypot(back[0] - p[0], back[1] - p[1]) if back else 99
        check(f'camera: patrol point {name} visible and round-trips', inside and err < 1e-6,
              f'pixel ({px[0]:.0f},{px[1]:.0f})' if px else 'not visible')

    # 3. person at B turns suspicious -> standoff goal -> A* -> drive
    robot = (0.0, 0.0, 0.0)
    person = (2.5, -2.5)
    gx, gy, gyaw = standoff_goal(robot[:2], person, 1.0)
    check('responder: goal is 1.0 m from the person',
          abs(math.hypot(gx - person[0], gy - person[1]) - 1.0) < 1e-9)
    check('responder: goal lies in free space', check_map.is_free_world(gx, gy),
          f'({gx:.2f}, {gy:.2f})')
    path = plan_path(plan, check_map, robot[:2], (gx, gy))
    check('planner: path found', path is not None)
    mpc = UnicycleMPC(horizon=10, dt=0.2, v_max=0.22, w_max=1.5)
    tracker = PathTracker(mpc, v_ref=0.15, goal_tolerance=0.10)
    end, reached, mc = drive(path, robot, tracker, clearance)
    err = math.hypot(end[0] - gx, end[1] - gy)
    check('controller: robot reaches the standoff goal', reached and err < 0.15,
          f'error {err:.2f} m')
    check('controller: stays clear of obstacles (radius 0.22 m)', mc >= ROBOT_RADIUS - 0.02,
          f'min clearance {mc:.2f} m')
    check('result: robot ends about 1 m from the person',
          0.8 < math.hypot(end[0] - person[0], end[1] - person[1]) < 1.2)

    # 4. goal changed while moving: new path starts from the current pose
    state = robot
    path1 = plan_path(plan, check_map, state[:2], (gx, gy))
    state, _, _ = drive(path1, state, tracker, clearance, stop_at=8.0)
    new_goal = (-3.0, 3.0)
    path2 = plan_path(plan, check_map, state[:2], new_goal)
    end2, reached2, mc2 = drive(path2, state, tracker, clearance)
    err2 = math.hypot(end2[0] - new_goal[0], end2[1] - new_goal[1])
    check('goal change mid-move: robot reaches the new goal', reached2 and err2 < 0.15,
          f'error {err2:.2f} m')
    check('goal change mid-move: stays clear of obstacles', mc2 >= ROBOT_RADIUS - 0.02,
          f'min clearance {mc2:.2f} m')

    # 5. route that must pass the box at (-2, -2)
    start = (-4.0, -4.0)
    goal = (-0.5, -0.5)
    p3 = plan_path(plan, check_map, start, goal)
    end3, ok3, mc3 = drive(p3, (start[0], start[1], math.pi / 4), tracker, clearance)
    err3 = math.hypot(end3[0] - goal[0], end3[1] - goal[1])
    check('obstacle route past (-2, -2): reaches goal clear of the box',
          ok3 and err3 < 0.15 and mc3 >= ROBOT_RADIUS - 0.02,
          f'error {err3:.2f} m, min clearance {mc3:.2f} m')

    # 6. every possible patrol-person position gets a reachable goal
    bad = 0
    for p in ((-2.5, 2.5), (2.5, -2.5), (0, 0), (-2.0, -1.0)):
        g = standoff_goal(robot[:2], p, 1.0)
        if g and plan_path(plan, check_map, robot[:2], g[:2]) is None:
            bad += 1
    check('planner: standoff goals for the patrol points are reachable', bad == 0)

    print(f'\n{sum(results)}/{len(results)} checks passed')
    return 0 if all(results) else 1


if __name__ == '__main__':
    sys.exit(main())
