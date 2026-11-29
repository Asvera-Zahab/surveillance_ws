/// Shared interface values from the project guide (section 10).
/// If a topic or message type changes, update the team document too.
class Config {
  /// rosbridge runs inside WSL2 on port 9090. Windows normally forwards
  /// localhost to WSL2. If it does not, use the WSL IP from `hostname -I`.
  static const defaultUrl = 'ws://localhost:9090';
}

class Topics {
  static const cameraAnnotated = '/yolo/annotated/compressed';
  /// Needs the cam_compress node (image_transport republish raw -> compressed).
  static const cameraRaw = '/surveillance_camera/image_raw/compressed';
    /// Robot's onboard camera (first-person view).
  static const cameraRobot = '/camera/image_raw/compressed';
  static const personActivity = '/person_activity';
  static const map = '/map';
  static const amclPose = '/amcl_pose';
  static const plan = '/plan';
  static const smoothPath = '/smooth_path';
  static const goalPose = '/goal_pose';
  static const cmdVel = '/cmd_vel';
  static const odom = '/odom';
  static const initialPose = '/initialpose';
}

class MsgTypes {
  static const compressedImage = 'sensor_msgs/msg/CompressedImage';
  static const string = 'std_msgs/msg/String';
  static const occupancyGrid = 'nav_msgs/msg/OccupancyGrid';
  static const poseWithCovStamped =
      'geometry_msgs/msg/PoseWithCovarianceStamped';
  static const path = 'nav_msgs/msg/Path';
  static const poseStamped = 'geometry_msgs/msg/PoseStamped';
  static const twistStamped = 'geometry_msgs/msg/TwistStamped';
  static const odometry = 'nav_msgs/msg/Odometry';
}
