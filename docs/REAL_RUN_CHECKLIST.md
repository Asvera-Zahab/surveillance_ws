# Real run checklist (Ubuntu 24.04 + ROS 2 Jazzy, WSL2)

Run on a machine that has the lab setup. Each step says what to look for.
The Flutter app's **Check** page shows the same results live.

| # | Start | Real check in Ubuntu | Flutter shows |
|---|---|---|---|
| 1 | `ros2 launch surveillance_bringup surveillance_world.launch.py` | `ros2 topic list` has `/odom`, `/scan`, `/surveillance_camera/image_raw` | /odom OK |
| 2 | `ros2 launch surveillance_bringup map_view.launch.py` | `ros2 topic echo /map --once` prints a map | /map OK, map visible |
| 3 | `ros2 launch rosbridge_server rosbridge_websocket_launch.xml` | `ros2 node list` has `/rosbridge_websocket` and `/rosapi` | app connects |
| 4 | `ros2 run image_transport republish raw compressed --ros-args -r in:=/surveillance_camera/image_raw -r out/compressed:=/surveillance_camera/image_raw/compressed` | `ros2 topic hz /surveillance_camera/image_raw/compressed` | Raw camera shows picture |
| 5 | `ros2 run vision_perception yolo_node` (Ayesha) | `ros2 topic echo /person_activity` | activity, annotated camera, People page |
| 6 | Localization (AMCL) then **Set initial pose** in the app | `ros2 topic echo /amcl_pose --once` | robot from AMCL |
| 7 | Navigation (Nav2 or Ayela's launch) | `ros2 topic info /goal_pose` shows a subscriber | goals move the robot, path shown |

## What each app feature needs

- **Manual control** needs something subscribed to `/cmd_vel` as `geometry_msgs/msg/TwistStamped`. Check: `ros2 topic info /cmd_vel -v`.
- **Goals** only move the robot if a node subscribes to `/goal_pose`. Until Nav2 or Ayela's node runs, **Check** shows "Nobody listens".
- **Raw camera** needs step 4. **YOLO view** needs Ayesha's real node (the starter node publishes nothing).
- If **Check** shows "Unknown", rosapi did not answer: confirm `/rosapi` is in `ros2 node list`.
- WSL2 to Windows: the app connects to `ws://localhost:9090`. If that fails, use the WSL IP from `hostname -I`.
