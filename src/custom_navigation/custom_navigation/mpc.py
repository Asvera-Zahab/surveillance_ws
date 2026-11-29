"""Model predictive controller and path tracker for a unicycle robot."""

import math

import numpy as np
from scipy.optimize import minimize


def wrap_angle(angle):
    """Wrap an angle to the range [-pi, pi]."""
    return math.atan2(math.sin(angle), math.cos(angle))


class UnicycleMPC:
    """Finite-horizon MPC on the unicycle model (Chapter 9 of the MIL document)."""

    def __init__(self, horizon=10, dt=0.2, v_max=0.22, w_max=1.5,
                 q_pos=10.0, q_theta=1.0, q_terminal=5.0, r_dv=1.0, r_dw=0.2):
        """Set horizon, limits and cost weights."""
        self.N = int(horizon)
        self.dt = float(dt)
        self.v_max = float(v_max)
        self.w_max = float(w_max)
        self.q_pos = q_pos
        self.q_theta = q_theta
        self.q_terminal = q_terminal
        self.r_dv = r_dv
        self.r_dw = r_dw
        self._warm = None
        self._u_prev = (0.0, 0.0)
        self._bounds = [(0.0, self.v_max), (-self.w_max, self.w_max)] * self.N

    def reset(self):
        """Forget the warm start and the previous command."""
        self._warm = None
        self._u_prev = (0.0, 0.0)

    def _cost(self, u, x0, ref):
        """Return the tracking cost of the control sequence u."""
        x, y, th = x0
        dt = self.dt
        pv, pw = self._u_prev
        cost = 0.0
        for k in range(self.N):
            v = u[2 * k]
            w = u[2 * k + 1]
            x += v * math.cos(th) * dt
            y += v * math.sin(th) * dt
            th += w * dt
            ex = x - ref[k + 1, 0]
            ey = y - ref[k + 1, 1]
            eth = wrap_angle(th - ref[k + 1, 2])
            weight = self.q_terminal if k == self.N - 1 else 1.0
            cost += weight * (self.q_pos * (ex * ex + ey * ey)
                              + self.q_theta * eth * eth)
            cost += self.r_dv * (v - pv) ** 2 + self.r_dw * (w - pw) ** 2
            pv, pw = v, w
        return cost

    def compute(self, state, ref, v_hint=0.1):
        """Return (v, w) for state (x, y, theta) and reference of shape (N+1, 3)."""
        if self._warm is None:
            self._warm = np.tile([v_hint, 0.0], self.N)
        res = minimize(self._cost, self._warm, args=(tuple(state[:3]), ref),
                       method='SLSQP', bounds=self._bounds,
                       options={'maxiter': 40, 'ftol': 1e-4})
        u = res.x.reshape(self.N, 2)
        u[:, 0] = np.clip(u[:, 0], 0.0, self.v_max)
        u[:, 1] = np.clip(u[:, 1], -self.w_max, self.w_max)
        self._warm = np.concatenate([u[1:].ravel(), u[-1]])
        self._u_prev = (float(u[0, 0]), float(u[0, 1]))
        return self._u_prev


class PathTracker:
    """Follow a smooth path by feeding look-ahead references to the MPC."""

    def __init__(self, mpc, v_ref=0.15, goal_tolerance=0.10,
                 slow_gain=0.8, v_min=0.05, turn_in_place_angle=1.0):
        """Store the controller and the tracking settings."""
        self.mpc = mpc
        self.v_ref = v_ref
        self.goal_tolerance = goal_tolerance
        self.slow_gain = slow_gain
        self.v_min = v_min
        self.turn_angle = turn_in_place_angle
        self.path = None

    def set_path(self, path_xy):
        """Load a new (N, 2) path and restart tracking from its start."""
        pts = np.asarray(path_xy, dtype=float)
        self.path = pts
        seg = np.hypot(np.diff(pts[:, 0]), np.diff(pts[:, 1]))
        self.cum = np.concatenate([[0.0], np.cumsum(seg)])
        theta = np.arctan2(np.diff(pts[:, 1]), np.diff(pts[:, 0]))
        theta = np.append(theta, theta[-1]) if len(theta) else np.zeros(len(pts))
        self.theta = np.unwrap(theta)
        self.ds = max(float(np.mean(seg)), 1e-3) if len(seg) else 1e-3
        self.idx = 0
        self.mpc.reset()

    def step(self, state):
        """Return (v, w, done) for the robot state (x, y, theta)."""
        x, y, th = state
        pts = self.path
        goal_dist = math.hypot(pts[-1, 0] - x, pts[-1, 1] - y)
        if goal_dist <= self.goal_tolerance:
            return 0.0, 0.0, True

        window = int(2.0 / self.ds) + 1
        seg = pts[self.idx:self.idx + window]
        nearest = int(np.argmin(np.hypot(seg[:, 0] - x, seg[:, 1] - y)))
        self.idx += nearest

        # Turn in place when the path is far behind or beside the robot.
        look = np.interp(self.cum[self.idx] + 0.3, self.cum, np.arange(len(pts)))
        li = min(int(round(look)), len(pts) - 1)
        bearing = math.atan2(pts[li, 1] - y, pts[li, 0] - x)
        err = wrap_angle(bearing - th)
        if abs(err) > self.turn_angle:
            w = max(-self.mpc.w_max, min(self.mpc.w_max, 2.0 * err))
            return 0.0, w, False

        v_ref = min(self.v_ref, max(self.v_min, self.slow_gain * goal_dist))
        n = self.mpc.N
        s_targets = self.cum[self.idx] + v_ref * self.mpc.dt * np.arange(n + 1)
        s_targets = np.minimum(s_targets, self.cum[-1])
        ref = np.column_stack([np.interp(s_targets, self.cum, pts[:, 0]),
                               np.interp(s_targets, self.cum, pts[:, 1]),
                               np.interp(s_targets, self.cum, self.theta)])
        v, w = self.mpc.compute((x, y, th), ref, v_hint=v_ref)
        return v, w, False
