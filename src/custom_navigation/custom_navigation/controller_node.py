"""ROS 2 controller: MPC path tracking publishing /cmd_vel."""

import math

from custom_navigation.mpc import PathTracker, UnicycleMPC
from geometry_msgs.msg import TwistStamped
from nav_msgs.msg import Path
import rclpy
from rclpy.node import Node
from rclpy.time import Time
from tf2_ros import Buffer, TransformException, TransformListener


class ControllerNode(Node):
    """Track /smooth_path with an MPC and publish TwistStamped on /cmd_vel."""

    def __init__(self):
        """Declare parameters, TF listener, subscription and control timer."""
        super().__init__('controller_node')
        self.declare_parameter('v_max', 0.22)
        self.declare_parameter('w_max', 1.5)
        self.declare_parameter('v_ref', 0.15)
        self.declare_parameter('horizon', 10)
        self.declare_parameter('mpc_dt', 0.2)
        self.declare_parameter('control_rate', 10.0)
        self.declare_parameter('goal_tolerance', 0.10)
        self.declare_parameter('map_frame', 'map')
        self.declare_parameter('base_frame', 'base_footprint')

        mpc = UnicycleMPC(horizon=self.get_parameter('horizon').value,
                          dt=self.get_parameter('mpc_dt').value,
                          v_max=self.get_parameter('v_max').value,
                          w_max=self.get_parameter('w_max').value)
        self.tracker = PathTracker(
            mpc, v_ref=self.get_parameter('v_ref').value,
            goal_tolerance=self.get_parameter('goal_tolerance').value)
        self.active = False

        self.tf_buffer = Buffer()
        self.tf_listener = TransformListener(self.tf_buffer, self)
        self.create_subscription(Path, '/smooth_path', self.on_path, 1)
        self.cmd_pub = self.create_publisher(TwistStamped, '/cmd_vel', 10)
        period = 1.0 / self.get_parameter('control_rate').value
        self.create_timer(period, self.on_timer)
        self.get_logger().info('controller_node started (Ayela)')

    def on_path(self, msg):
        """Start tracking a newly received smooth path."""
        if len(msg.poses) < 2:
            return
        pts = [(p.pose.position.x, p.pose.position.y) for p in msg.poses]
        self.tracker.set_path(pts)
        self.active = True
        self.get_logger().info('tracking new path with %d points' % len(pts))

    def robot_state(self):
        """Return (x, y, yaw) of the robot in the map frame, or None."""
        try:
            tf = self.tf_buffer.lookup_transform(
                self.get_parameter('map_frame').value,
                self.get_parameter('base_frame').value, Time())
        except TransformException:
            return None
        t = tf.transform.translation
        q = tf.transform.rotation
        yaw = math.atan2(2.0 * (q.w * q.z + q.x * q.y),
                         1.0 - 2.0 * (q.y * q.y + q.z * q.z))
        return t.x, t.y, yaw

    def publish_cmd(self, v, w):
        """Publish a velocity command as TwistStamped."""
        msg = TwistStamped()
        msg.header.stamp = self.get_clock().now().to_msg()
        msg.twist.linear.x = float(v)
        msg.twist.angular.z = float(w)
        self.cmd_pub.publish(msg)

    def on_timer(self):
        """Run one control step while a path is being tracked."""
        if not self.active:
            return
        state = self.robot_state()
        if state is None:
            self.get_logger().warn(
                'No map->base TF yet (is AMCL running?)', throttle_duration_sec=2.0)
            return
        v, w, done = self.tracker.step(state)
        self.publish_cmd(v, w)
        if done:
            self.active = False
            self.get_logger().info('goal reached')


def main(args=None):
    """Run the controller node."""
    rclpy.init(args=args)
    node = ControllerNode()
    try:
        rclpy.spin(node)
    except KeyboardInterrupt:
        pass
    finally:
        if rclpy.ok():
            try:
                node.publish_cmd(0.0, 0.0)   # never leave the robot driving
            except Exception:
                pass
        node.destroy_node()
        if rclpy.ok():
            rclpy.shutdown()


if __name__ == '__main__':
    main()
