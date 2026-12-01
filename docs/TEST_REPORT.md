# Final Test Report

## Scope

This report records the evidence available for the integrated ROS 2 surveillance robot branch and defines the remaining acceptance checks. It does not claim that an unobserved Gazebo or WSL run passed.

## Verified integration evidence

| Area | Result | Evidence |
|---|---|---|
| Navigation algorithms | Pass | 12 of 12 A*, pruning, B-spline and MPC logic tests passed. |
| Navigation goal execution | Pass with follow-up | Command goals reached within 0.12 to 0.18 m; one obstacle route ended 0.37 m from goal and needs a visual repeat. |
| Controller bridge | Pass | `controller_node` publishes `TwistStamped`; the Gazebo bridge receives it. |
| Localisation | Pass | AMCL accepts an initial pose and provides the map frame. |
| Camera and vision | Pass | YOLO tracks a person, assigns an ID and classifies Walking and Staying. |
| Camera projection | Pass | Camera-to-map values match the world configuration; one live Walking sample lay on the patrol line. |
| Flutter startup | Pass with mock | The Windows app builds and opens with the mock rosbridge server. |
| Offline chain check | Pass (model only) | `tools/offline_integration_check.py`, 17 of 17: map matches the world, camera sees both patrol points, standoff goal is free and 1.0 m from the person, path found, simulated MPC robot reaches it within 0.15 m, goal change mid-move works, route past the box at (-2, -2) keeps 0.35 m clearance. Simulated robot, not Gazebo. |
| Responder geometry and parsing | Pass | 6 unit tests in `test_standoff.py`. |
| Suspicious-person response | Implemented, pending live acceptance | Vision publishes `/person_target`; the responder publishes a standoff `/goal_pose`. The full alert-to-motion path needs a live run. |

## Not verified in this pass

No ROS, Gazebo, Flutter SDK or network was available, so these edits were checked only by compiling the Python, `bash -n`, the unit tests, the offline check and reading the Dart. Still to run: `colcon build` and `colcon test`, `flutter analyze` and `flutter test`, the `headless:=true` launch argument, the new `run_all.sh`, and the live acceptance run below.

## Required acceptance run

Perform this from a fresh WSL session after `colcon build --symlink-install`:

1. Start `./run_all.sh` (it sets the initial pose).
2. Confirm `/amcl_pose`, `/goal_pose`, `/person_target` and `/cmd_vel` are active.
3. Keep the patrol person still longer than `suspicious_sec`. Verify that `/person_target` becomes suspicious, `person_responder` publishes a standoff goal and the robot drives toward it.
4. Send a second goal while the robot is moving. Confirm that the controller replaces the path safely.
5. Observe a route past the box at `(-2, -2)` and record visible clearance and final goal error.
6. Open the Flutter app, connect to rosbridge, verify both camera views and the map, set the initial pose, click a goal and use manual control.
7. Use the Launcher page Start all and Stop all actions. Confirm that Stop all also terminates `controller_node`.

## Failure and shutdown checks

| Scenario | Expected result |
|---|---|
| Gazebo closes | Launcher logs the process exit; app remains responsive and diagnostics reports missing topics. |
| rosbridge stops | App reports a connection failure without crashing; reconnect succeeds after rosbridge restarts. |
| Camera unavailable | Vision does not publish a false target or goal. |
| Initial pose not set | A suspicious target is retained until AMCL provides the first pose; no malformed goal is sent. |
| Shutdown | Stop all closes Gazebo, localisation, navigation including `controller_node`, rosbridge, compression and YOLO. |

## Merge criteria

Merge to `main` only after the acceptance run and failure checks are recorded with date, operator and command output or screenshots, and all ROS package plus Flutter test commands succeed.
