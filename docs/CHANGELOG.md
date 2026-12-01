# Integration V2 Change Log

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
  - Corrected import order and tab indentation in the console-script list.

- `src/vision_perception/setup.py`
  - Corrected tab indentation in the console-script list.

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
