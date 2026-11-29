"""Launch the custom navigation planner and controller nodes."""

from launch import LaunchDescription
from launch.actions import DeclareLaunchArgument
from launch.substitutions import LaunchConfiguration
from launch_ros.actions import Node


def generate_launch_description():
    """Return the launch description for the navigation nodes."""
    use_sim_time = LaunchConfiguration('use_sim_time')
    return LaunchDescription([
        DeclareLaunchArgument('use_sim_time', default_value='true'),
        Node(package='custom_navigation', executable='planner_node',
             name='planner_node', output='screen',
             parameters=[{'use_sim_time': use_sim_time}]),
        Node(package='custom_navigation', executable='controller_node',
             name='controller_node', output='screen',
             parameters=[{'use_sim_time': use_sim_time}]),
    ])
