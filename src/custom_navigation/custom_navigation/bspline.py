"""B-Spline path smoothing (Chapter 7 of the MIL document)."""

import numpy as np
from scipy.interpolate import BSpline


def resample(points, spacing):
    """Resample a polyline at equal arc-length spacing (metres)."""
    pts = np.asarray(points, dtype=float)
    if len(pts) < 2:
        return pts
    seg = np.hypot(np.diff(pts[:, 0]), np.diff(pts[:, 1]))
    s = np.concatenate([[0.0], np.cumsum(seg)])
    if s[-1] < 1e-9:
        return pts[:1]
    targets = np.arange(0.0, s[-1], spacing)
    targets = np.append(targets, s[-1])
    return np.column_stack([np.interp(targets, s, pts[:, 0]),
                            np.interp(targets, s, pts[:, 1])])


def densify(points, max_segment):
    """Insert points so that no segment is longer than max_segment."""
    pts = np.asarray(points, dtype=float)
    out = [pts[0]]
    for a, b in zip(pts[:-1], pts[1:]):
        n = int(np.ceil(np.hypot(*(b - a)) / max_segment))
        for k in range(1, max(n, 1) + 1):
            out.append(a + (b - a) * k / max(n, 1))
    return np.array(out)


def _bspline_curve(ctrl, degree, spacing):
    """Sample a clamped B-Spline that uses ctrl as its control points."""
    n = len(ctrl)
    k = min(degree, n - 1)
    inner = np.linspace(0.0, 1.0, n - k + 1)[1:-1]
    knots = np.concatenate([np.zeros(k + 1), inner, np.ones(k + 1)])
    spline = BSpline(knots, ctrl, k)
    length = np.sum(np.hypot(*np.diff(ctrl, axis=0).T))
    count = max(100, int(length / spacing) * 4)
    dense = spline(np.linspace(0.0, 1.0, count))
    return resample(dense, spacing)


def smooth_path(waypoints, is_clear=None, spacing=0.05, degree=3):
    """Return a smooth (N, 2) path through the corridor of the waypoints.

    The waypoints are used as B-Spline control points, so the curve rounds
    the corners. If is_clear(x, y) reports a collision, more control points
    are added so the curve hugs the pruned path; as a last resort the pruned
    polyline itself is returned.
    """
    pts = np.asarray(waypoints, dtype=float)
    if len(pts) < 2:
        return pts
    for max_seg in (None, 2.0, 1.0, 0.5, 0.25):
        ctrl = pts if max_seg is None else densify(pts, max_seg)
        curve = _bspline_curve(ctrl, degree, spacing)
        if is_clear is None or all(is_clear(x, y) for x, y in curve):
            return curve
    return resample(pts, spacing)


def headings(path):
    """Return the heading (rad) of every point of an (N, 2) path."""
    pts = np.asarray(path, dtype=float)
    if len(pts) < 2:
        return np.zeros(len(pts))
    d = np.diff(pts, axis=0)
    theta = np.arctan2(d[:, 1], d[:, 0])
    return np.append(theta, theta[-1])
