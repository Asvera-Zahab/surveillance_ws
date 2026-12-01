# Integration V2 Change Log

## 2026-12-01 - Flow completion pass (second session)

Made the alert-to-motion flow start and run from one command, in both the script and the app.
Nothing below has been run in Gazebo yet; see `docs/TEST_REPORT.md` for what was and was not checked.

### Fixed
- `src/custom_navigation/custom_navigation/planner_node.py`: `/amcl_pose` is now subscribed transient-local.
  AMCL latches that topic and only republishes when the robot moves, so a planner started (or restarted)
  after the pose was set used to answer every goal with "No /amcl_pose yet".
- `src/vision_perception/vision_perception/person_responder.py`: same transient-local subscription, so the
  first suspicious alert is not skipped. Goal geometry and message parsing moved to the new pure module
  `vision_perception/standoff.py` (6 unit tests). `suspicious` is now accepted only as a real JSON `true`.
- `src/custom_navigation/custom_navigation/controller_node.py`: publishes a zero velocity on shutdown so
  Ctrl+C or Stop all cannot leave the robot driving.
- `flutter_app/lib/services/launcher_controller.dart`: the YOLO entry ran only `yolo_node`, so Start all never
  started `person_responder` and a suspicious person never produced a goal. It now runs
  `vision.launch.py` (both nodes) and Stop all kills both. Start all waits longer for Gazebo (20 s) and AMCL
  (8 s), connects, then sends the initial pose twice (a pose sent before AMCL is active is lost).
- `src/surveillance_bringup/worlds/surveillance_world.sdf`: the patrol person stood still 6 s, but the vision
  node needs about 1 s to see the stop and then 5 s (`suspicious_sec`), leaving about 1 s of alert before the
  person ran off. The stay is now 10 s at both ends. Walking and running speeds are unchanged.
- `src/*/setup.py`: tab characters really removed (the earlier entry said this was done; the tabs were still there).

### Added
- `run_all.sh` rewritten: waits for each stage instead of fixed sleeps, sets `ROS_DOMAIN_ID=30` and
  `TURTLEBOT3_MODEL=waffle` to match the app's Launcher, sends the initial pose itself, also starts rosbridge
  and camera compression (windows 4 and 5), supports `HEADLESS=1` and `./run_all.sh stop`.
- `surveillance_world.launch.py`: `headless:=true` argument (server only, no Gazebo window). Untested.
- `tools/offline_integration_check.py`: runs camera projection, standoff goal, A*, pruning, smoothing and MPC
  on the real map with a simulated robot (17 checks, no ROS needed).
- `src/vision_perception/test/test_standoff.py`.

## 2026-12-01 - Finalization work in progress

### Changed

- `flutter_app/lib/services/launcher_controller.dart`
  - Changed **Start all** from Gazebo + `map_view` to Gazebo + AMCL localisation + custom navigation.
  - Added `controller_node` to the custom-navigation shutdown patterns.
  - Reason: `map_view` conflicts with AMCL, and starting navigation ensures `/goal_pose` has a subscriber.

- `src/vision_perception/vision_perception/person_responder.py`
  - Retains the latest suspicious-person target when it arrives before the first `/amcl_pose` message.
  - Publishes the normal standoff goal once AMCL supplies the robot pose, or discards the pending target after the alert expires.
  - Reason: prevents a valid first alert from being lost during localisation startup.

- `src/custom_navigation/setup.py`
  - Import order was already correct; the tab fix is recorded above (it was not actually applied the first time).

- `src/vision_perception/setup.py`
  - Tab fix is recorded above (it was not actually applied the first time).

- `README.md`
  - Added project setup, startup, architecture and verification instructions.

- `docs/REAL_RUN_CHECKLIST.md`
  - Replaced the conflicting `map_view` real-run step with AMCL plus custom-navigation steps.

- `docs/TEST_REPORT.md`
  - Added a transparent record of verified evidence, remaining acceptance checks and failure tests.

### Validation status

- Passed: `git diff --check` found no whitespace errors.

### Not changed

- Ayela's navigation algorithms and controller behavior.
- Ayesha's YOLO detection, tracking and activity-classification logic.
- Amna's Flutter user-interface layout and screens.

### Git status

No commit, push, pull request or merge has been performed. `main` and the contributor branches are untouched.
