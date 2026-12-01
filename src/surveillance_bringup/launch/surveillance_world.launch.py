import os
from ament_index_python.packages import get_package_share_directory
from launch import LaunchDescription
from launch.actions import DeclareLaunchArgument, IncludeLaunchDescription
from launch.substitutions import LaunchConfiguration, PythonExpression
from launch.launch_description_sources import PythonLaunchDescriptionSource
from launch_ros.actions import Node


def generate_launch_description():
    bringup = get_package_share_directory('surveillance_bringup')
    tb3 = get_package_share_directory('turtlebot3_gazebo')
    ros_gz_sim = get_package_share_directory('ros_gz_sim')

    world = os.path.join(bringup, 'worlds', 'surveillance_world.sdf')

    headless = DeclareLaunchArgument(
        'headless', default_value='false',
        description='true = no Gazebo window (server only); lighter on WSL2')
    # -s runs the server without the GUI; --headless-rendering lets the camera
    # sensor still render without a display.
    gz_flags = PythonExpression(
        ["'-r -s --headless-rendering ' if '", LaunchConfiguration('headless'),
         "' == 'true' else '-r '"])

    gz_sim = IncludeLaunchDescription(
        PythonLaunchDescriptionSource(
            os.path.join(ros_gz_sim, 'launch', 'gz_sim.launch.py')),
        launch_arguments={'gz_args': [gz_flags, world]}.items())

    robot_state = IncludeLaunchDescription(
        PythonLaunchDescriptionSource(
            os.path.join(tb3, 'launch', 'robot_state_publisher.launch.py')),
        launch_arguments={'use_sim_time': 'true'}.items())

    spawn_robot = IncludeLaunchDescription(
        PythonLaunchDescriptionSource(
            os.path.join(tb3, 'launch', 'spawn_turtlebot3.launch.py')),
        launch_arguments={'x_pose': '0.0', 'y_pose': '0.0'}.items())

    camera_bridge = Node(
        package='ros_gz_bridge',
        executable='parameter_bridge',
        arguments=['/surveillance_camera/image_raw@sensor_msgs/msg/Image[gz.msgs.Image'],
        output='screen')

    return LaunchDescription([headless, gz_sim, robot_state, spawn_robot, camera_bridge])
