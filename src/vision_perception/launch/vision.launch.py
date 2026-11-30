from launch import LaunchDescription
from launch.actions import DeclareLaunchArgument
from launch.substitutions import LaunchConfiguration
from launch_ros.actions import Node


def generate_launch_description():
    return LaunchDescription([
        DeclareLaunchArgument('video_path', default_value='',
                              description='Video file to test with (empty = Gazebo camera)'),
        DeclareLaunchArgument('show', default_value='false',
                              description='Open an OpenCV window with the annotated video'),
        DeclareLaunchArgument('stay_thresh', default_value='0.25'),
        DeclareLaunchArgument('run_thresh', default_value='1.2'),
        DeclareLaunchArgument('suspicious_sec', default_value='5.0'),
        Node(
            package='vision_perception',
            executable='yolo_node',
            name='yolo_node',
            output='screen',
            parameters=[{
                'video_path': LaunchConfiguration('video_path'),
                'show': LaunchConfiguration('show'),
                'stay_thresh': LaunchConfiguration('stay_thresh'),
                'run_thresh': LaunchConfiguration('run_thresh'),
                'suspicious_sec': LaunchConfiguration('suspicious_sec'),
            }],
        ),
        Node(
            package='vision_perception',
            executable='person_responder',
            name='person_responder',
            output='screen',
        ),
    ])
