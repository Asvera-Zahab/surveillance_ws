"""Closed-loop test of the MPC path tracker on a simulated unicycle."""

import math

from custom_navigation.bspline import smooth_path
from custom_navigation.mpc import PathTracker, UnicycleMPC
import numpy as np


def simulate(start, path, v_max=0.22, w_max=1.5, steps=900):
    """Drive a unicycle along path and return the visited states."""
    tracker = PathTracker(UnicycleMPC(v_max=v_max, w_max=w_max), v_ref=0.2)
    tracker.set_path(path)
    x, y, th = start
    dt = 0.1
    states = []
    for _ in range(steps):
        v, w, done = tracker.step((x, y, th))
        assert 0.0 <= v <= v_max + 1e-9 and abs(w) <= w_max + 1e-9
        if done:
            break
        x += v * math.cos(th) * dt
        y += v * math.sin(th) * dt
        th += w * dt
        states.append((x, y, th))
    return np.array(states), done


def test_tracks_a_curved_path_to_the_goal():
    """Reach the goal while staying close to the path."""
    path = smooth_path([(0.0, 0.0), (1.5, 0.0), (1.5, 1.5)], spacing=0.05)
    states, done = simulate((0.0, 0.0, 0.0), path)
    assert done
    # Largest distance from any visited state to the reference path.
    d = np.hypot(states[:, None, 0] - path[None, :, 0],
                 states[:, None, 1] - path[None, :, 1]).min(axis=1)
    assert d.max() < 0.15


def test_turns_in_place_when_facing_away():
    """Reach the goal even when the robot starts facing backwards."""
    path = smooth_path([(0.0, 0.0), (1.0, 0.0)], spacing=0.05)
    _, done = simulate((0.0, 0.0, math.pi), path)
    assert done
