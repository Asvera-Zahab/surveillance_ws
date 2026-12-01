import math

from vision_perception.standoff import parse_target, standoff_goal


def test_goal_is_standoff_from_person_on_robot_side():
    gx, gy, yaw = standoff_goal((0.0, 0.0), (3.0, 0.0), standoff=1.0)
    assert math.isclose(gx, 2.0) and math.isclose(gy, 0.0)
    assert math.isclose(yaw, 0.0, abs_tol=1e-9)     # faces the person (+x)


def test_goal_faces_person_diagonal():
    gx, gy, yaw = standoff_goal((0.0, 0.0), (2.5, -2.5), standoff=1.0)
    assert math.isclose(math.hypot(2.5 - gx, -2.5 - gy), 1.0)
    assert math.isclose(yaw, math.atan2(-2.5 - gy, 2.5 - gx))


def test_no_goal_when_already_close():
    assert standoff_goal((2.0, 0.0), (3.0, 0.0), standoff=1.0) is None


def test_parse_target_ok():
    assert parse_target('{"x": 1.5, "y": -2, "suspicious": true}') == (1.5, -2.0, True)
    assert parse_target('{"x": 1, "y": 2, "suspicious": false}')[2] is False


def test_parse_target_rejects_bad_input():
    for bad in ('', 'nope', '{"x": 1}', '{"x": "a", "y": 2, "suspicious": true}',
                '{"x": NaN, "y": 2, "suspicious": true}', 'null'):
        assert parse_target(bad) is None


def test_string_false_is_not_suspicious():
    # bool("false") is True in Python; the parser must not fall for that
    assert parse_target('{"x": 1, "y": 2, "suspicious": "false"}')[2] is False
