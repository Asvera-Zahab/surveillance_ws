#!/bin/bash
# One-command start for the whole surveillance system (run inside Ubuntu/WSL).
# First-time install/build: bash setup_env.sh   (this file only RUNS the system).
#   ./run_all.sh              Gazebo with its window
#   HEADLESS=1 ./run_all.sh   Gazebo without a window (lighter on WSL2)
# Opens a tmux session "robot": 0 world, 1 loc, 2 nav, 3 vision, 4 bridge, 5 cam.
# Stop everything with:  ./run_all.sh stop      (or: tmux kill-session -t robot)
WS="${WS:-$HOME/surveillance_ws}"
SESSION=robot
# Same values the Flutter Launcher page uses, so both ways of starting match.
export TURTLEBOT3_MODEL=waffle
export ROS_DOMAIN_ID="${ROS_DOMAIN_ID:-30}"
ENVSET="source /opt/ros/jazzy/setup.bash && cd $WS && source install/setup.bash && export TURTLEBOT3_MODEL=waffle ROS_DOMAIN_ID=$ROS_DOMAIN_ID PYTHONUNBUFFERED=1"
MAP="$WS/src/surveillance_bringup/maps/surveillance_map.yaml"

if [ "$1" = "stop" ]; then
  tmux kill-session -t $SESSION 2>/dev/null
  pkill -f 'gz si[m]' ; pkill -f 'controller_nod[e]'; pkill -f 'planner_nod[e]'
  pkill -f 'yolo_nod[e]'; pkill -f 'person_responde[r]'; pkill -f 'rosbridge_websocke[t]'
  echo "stopped"; exit 0
fi

[ -f "$WS/install/setup.bash" ] || { echo "Not set up yet. Run first: bash $WS/setup_env.sh"; exit 1; }
command -v tmux >/dev/null || { echo "tmux is not installed. Run: bash $WS/setup_env.sh"; exit 1; }
[ -f "$WS/yolov8n.pt" ] || [ -f "$HOME/yolov8n.pt" ] || echo "WARNING: yolov8n.pt not found in $WS or ~ (vision will try to download it)"

source /opt/ros/jazzy/setup.bash; source "$WS/install/setup.bash"

# Wait until a topic exists. usage: wait_topic /name seconds
wait_topic() {
  for _ in $(seq 1 "$2"); do
    ros2 topic list 2>/dev/null | grep -qx "$1" && return 0
    sleep 1
  done
  echo "TIMEOUT waiting for $1 (see tmux window for errors)"; return 1
}

HEAD=false; [ -n "$HEADLESS" ] && HEAD=true
tmux kill-session -t $SESSION 2>/dev/null
tmux new-session -d -s $SESSION -n world "$ENVSET && ros2 launch surveillance_bringup surveillance_world.launch.py headless:=$HEAD; bash"
echo "waiting for Gazebo (camera, odom, scan)..."
wait_topic /surveillance_camera/image_raw 90 || exit 1
wait_topic /odom 30 && wait_topic /scan 30

tmux new-window -t $SESSION -n loc "$ENVSET && ros2 launch nav2_bringup localization_launch.py map:=$MAP use_sim_time:=True; bash"
echo "waiting for the map and AMCL..."
wait_topic /map 60 || exit 1
sleep 5   # let the AMCL lifecycle node reach 'active'

# The robot spawns at the origin: tell AMCL (twice, a message sent too early is lost)
for i in 1 2; do
  ros2 topic pub --once /initialpose geometry_msgs/msg/PoseWithCovarianceStamped \
    "{header: {frame_id: map}, pose: {pose: {position: {x: 0.0, y: 0.0, z: 0.0}, orientation: {z: 0.0, w: 1.0}}, covariance: [0.25,0,0,0,0,0, 0,0.25,0,0,0,0, 0,0,0,0,0,0, 0,0,0,0,0,0, 0,0,0,0,0,0, 0,0,0,0,0,0.0685]}}" >/dev/null 2>&1
  sleep 2
done
wait_topic /amcl_pose 30 || echo "AMCL has not published a pose yet; set it from the app"

tmux new-window -t $SESSION -n nav "$ENVSET && ros2 launch custom_navigation custom_nav.launch.py; bash"
tmux new-window -t $SESSION -n vision "$ENVSET && ros2 launch vision_perception vision.launch.py; bash"
tmux new-window -t $SESSION -n bridge "$ENVSET && ros2 launch rosbridge_server rosbridge_websocket_launch.xml; bash"
tmux new-window -t $SESSION -n cam "$ENVSET && ros2 run image_transport republish raw compressed --ros-args -r in:=/surveillance_camera/image_raw -r out/compressed:=/surveillance_camera/image_raw/compressed; bash"

echo "Started. Windows: 0 world, 1 loc, 2 nav, 3 vision, 4 bridge, 5 cam. Connect the app to ws://localhost:9090"
[ -n "$NOATTACH" ] || tmux attach -t $SESSION