#!/bin/bash
WS=~/surveillance_ws
SRC="cd $WS && source install/setup.bash"
tmux kill-session -t robot 2>/dev/null
tmux new-session -d -s robot -n world "$SRC && ros2 launch surveillance_bringup surveillance_world.launch.py; bash"
sleep 20
tmux new-window -t robot -n loc "$SRC && ros2 launch nav2_bringup localization_launch.py map:=$WS/src/surveillance_bringup/maps/surveillance_map.yaml use_sim_time:=True; bash"
sleep 10
tmux new-window -t robot -n nav "$SRC && ros2 launch custom_navigation custom_nav.launch.py; bash"
tmux new-window -t robot -n vision "$SRC && ros2 launch vision_perception vision.launch.py; bash"
tmux attach -t robot
