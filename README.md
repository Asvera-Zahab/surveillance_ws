# Surveillance Robot

This repository contains a simulated TurtleBot3 surveillance system for ROS 2 Jazzy and Gazebo Harmonic. A fixed Gazebo camera feeds YOLOv8 person tracking; a suspicious person produces a robot goal; custom A* planning, path pruning, B-spline smoothing and MPC drive the robot; and a Flutter desktop app provides monitoring and control.

## Repository layout

| Area | Location | Purpose |
|---|---|---|
| Simulation and shared assets | `src/surveillance_bringup` | Gazebo world, map and launch files |
| Navigation | `src/custom_navigation` | A*, smoothing, MPC planner and controller |
| Vision | `src/vision_perception` | YOLOv8 tracking, activity classification and suspicious-person response |
| Desktop control screen | `flutter_app` | Flutter Windows application using rosbridge |

`backend/` and `ai_backend/` are excluded from colcon and are not required for the ROS surveillance run.

## Requirements

- Ubuntu 24.04 in WSL2 with ROS 2 Jazzy and Gazebo Harmonic
- TurtleBot3 dependencies with `TURTLEBOT3_MODEL=waffle`
- Python dependencies for `vision_perception`, including Ultralytics and `yolov8n.pt`
- Flutter SDK on Windows for the desktop application

The ROS workspace must be available at `~/surveillance_ws` inside WSL. Do not build or commit from a Windows checkout because line endings can create unrelated Git changes.

## Build and start ROS

In Ubuntu/WSL:

```bash
cd ~/surveillance_ws
colcon build --symlink-install
source install/setup.bash
./run_all.sh
```

The startup script opens a `tmux` session named `robot` and starts, in order, waiting for each stage to be ready: the Gazebo world (window 0), AMCL localisation (1), custom navigation (2), vision with `person_responder` (3), rosbridge (4) and camera compression (5). It also sends the initial pose (robot at the world origin) itself. Use `Ctrl+B`, then `0` through `5`, to inspect the windows.

```bash
HEADLESS=1 ./run_all.sh     # same, without the Gazebo window (lighter on WSL2)
./run_all.sh stop           # stop everything (or: tmux kill-session -t robot)
```

The script and the Flutter Launcher both use `ROS_DOMAIN_ID=30`. In any extra Ubuntu terminal run `export ROS_DOMAIN_ID=30` before `ros2` commands, or you will not see the robot's topics.

AMCL owns the map frame during a real run, so do not start `map_view.launch.py` at the same time.

## Start the Flutter application

In Windows PowerShell:

```powershell
cd flutter_app
flutter pub get
flutter run -d windows
```

The Launcher page starts the real stack through WSL in this order: world, localisation, custom navigation, rosbridge, camera compression and vision (YOLO plus `person_responder`). After connecting it sets the initial pose to the world origin. Connect to `ws://localhost:9090`, or use the WSL IP from `hostname -I` if Windows port forwarding is unavailable.

## Critical system flow

1. The Gazebo camera publishes images to the vision node.
2. YOLO tracks a person and publishes `/person_target`.
3. A person who remains still beyond the configured threshold is marked suspicious.
4. `person_responder` publishes a standoff `/goal_pose` when AMCL has a pose.
5. The planner and controller move the TurtleBot3 toward that goal while avoiding obstacles.

## Offline check (no ROS needed)

```bash
python3 tools/offline_integration_check.py
```

Runs the camera projection, standoff goal, A*, pruning, smoothing and MPC on the real map with a simulated robot (needs numpy, scipy, Pillow). It checks that frames and numbers line up; it does not replace the live Gazebo run.

## Tests

Run ROS package tests from Ubuntu after building:

```bash
colcon test --packages-select custom_navigation vision_perception surveillance_bringup
colcon test-result --verbose
```

Run Flutter checks from PowerShell:

```powershell
cd flutter_app
flutter analyze
flutter test
```

Use [the real-run checklist](docs/REAL_RUN_CHECKLIST.md) for a live demonstration and [the final test report](docs/TEST_REPORT.md) for verified evidence, remaining acceptance tests and failure checks.
