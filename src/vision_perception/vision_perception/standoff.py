"""Pure geometry for the suspicious-person response (no ROS imports)."""
import math


def standoff_goal(robot, person, standoff=1.0, close_margin=0.3):
    """Return (gx, gy, yaw) a standoff distance from the person, or None.

    The goal lies on the line from the person toward the robot and faces the
    person. None means the robot is already within standoff + close_margin.
    """
    rx, ry = robot
    px, py = person
    dist = math.hypot(px - rx, py - ry)
    if dist < standoff + close_margin:
        return None
    ux, uy = (rx - px) / dist, (ry - py) / dist
    gx, gy = px + ux * standoff, py + uy * standoff
    yaw = math.atan2(py - gy, px - gx)
    return gx, gy, yaw


def parse_target(data):
    """Parse a /person_target JSON string into (x, y, suspicious) or None."""
    import json
    try:
        t = json.loads(data)
        x, y = float(t['x']), float(t['y'])
        suspicious = t['suspicious'] is True
    except (ValueError, KeyError, TypeError):
        return None
    if not (math.isfinite(x) and math.isfinite(y)):
        return None
    return x, y, suspicious
