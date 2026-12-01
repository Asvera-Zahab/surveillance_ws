# Real run checklist (Ubuntu 24.04 + ROS 2 Jazzy, WSL2)

Run on a machine that has the lab setup. Each step says what to look for.
The Flutter app's **Check** page shows the same results live.

| # | Start | Real check in Ubuntu | Flutter shows |
|---|---|---|---|
| 1 | `ros2 launch surveillance_bringup surveillance_world.launch.py` | `ros2 topic list` has `/odom`, `/scan`, `/surveillance_camera/image_raw` | /odom OK |
| 2 | `ros2 launch nav2_bringup localization_launch.py map:=$HOME/surveillance_ws/src/surveillance_bringup/maps/surveillance_map.yaml use_sim_time:=True` then **Set initial pose** | `/map` and `/amcl_pose` are available | /map OK, robot from AMCL |
| 3 | `ros2 launch custom_navigation custom_nav.launch.py` | `ros2 topic info /goal_pose` shows a subscriber | goals move the robot, path shown |
| 4 | `ros2 launch rosbridge_server rosbridge_websocket_launch.xml` | `ros2 node list` has `/rosbridge_websocket` and `/rosapi` | app connects |
| 5 | `ros2 run image_transport republish raw compressed --ros-args -r in:=/surveillance_camera/image_raw -r out/compressed:=/surveillance_camera/image_raw/compressed` | `ros2 topic hz /surveillance_camera/image_raw/compressed` | Raw camera shows picture |
| 6 | `ros2 launch vision_perception vision.launch.py` | `ros2 topic echo /person_activity` | activity, annotated camera, People page |

## What each app feature needs

- **Manual control** needs something subscribed to `/cmd_vel` as `geometry_msgs/msg/TwistStamped`. Check: `ros2 topic info /cmd_vel -v`.
- **Goals** only move the robot if a node subscribes to `/goal_pose`. Until Nav2 or Ayela's node runs, **Check** shows "Nobody listens".
- **Raw camera** needs step 4. **YOLO view** needs Ayesha's real node (the starter node publishes nothing).
- If **Check** shows "Unknown", rosapi did not answer: confirm `/rosapi` is in `ros2 node list`.
- WSL2 to Windows: the app connects to `ws://localhost:9090`. If that fails, use the WSL IP from `hostname -I`.
- Do not start `map_view.launch.py` for a real AMCL run: it publishes a competing map setup.
