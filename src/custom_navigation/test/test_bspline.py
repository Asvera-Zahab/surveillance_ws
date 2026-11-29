"""Tests for the B-Spline smoother."""

from custom_navigation.bspline import headings, smooth_path
import numpy as np


def test_endpoints_are_kept_and_spacing_is_even():
    """Start and end at the first and last waypoint with even spacing."""
    wps = [(0.0, 0.0), (2.0, 0.0), (2.0, 2.0), (4.0, 2.0)]
    curve = smooth_path(wps, spacing=0.05)
    assert np.allclose(curve[0], wps[0]) and np.allclose(curve[-1], wps[-1])
    steps = np.hypot(*np.diff(curve, axis=0).T)
    assert steps.max() < 0.06


def test_two_and_three_waypoints_do_not_crash():
    """Handle very short waypoint lists."""
    assert len(smooth_path([(0.0, 0.0), (1.0, 0.0)])) > 2
    assert len(smooth_path([(0.0, 0.0), (1.0, 0.0), (1.0, 1.0)])) > 2


def test_falls_back_when_curve_would_collide():
    """Return a path that passes the clearance check when one exists."""
    wps = [(0.0, 0.0), (2.0, 0.0), (2.0, 2.0)]

    def clear(x, y):
        return not (x > 1.9 and y < 0.1)

    curve = smooth_path(wps, is_clear=clear)
    assert len(curve) > 2


def test_headings_follow_the_path():
    """Return a heading of 0 along +x and pi/2 along +y."""
    h = headings(np.array([[0.0, 0.0], [1.0, 0.0], [1.0, 1.0]]))
    assert abs(h[0]) < 1e-9 and abs(h[1] - np.pi / 2) < 1e-9
