"""Send the robot toward a suspicious person (reads /person_target, writes /goal_pose)."""
import math

import rclpy
from geometry_msgs.msg import PoseStamped, PoseWithCovarianceStamped
from rclpy.node import Node
from rclpy.qos import DurabilityPolicy, QoSProfile, ReliabilityPolicy
from std_msgs.msg import String

from vision_perception.standoff import parse_target, standoff_goal


class PersonResponder(Node):
    def __init__(self):
        super().__init__('person_responder')
        self.declare_parameter('standoff', 1.0)      # stop this far (m) from the person
        self.declare_parameter('min_move', 1.0)      # person must move this far (m) for a new goal
        self.declare_parameter('min_interval', 3.0)  # seconds between goals
        self.declare_parameter('lost_sec', 3.0)      # no suspicious message this long = stop chasing
        self.standoff = float(self.get_parameter('standoff').value)
        self.min_move = float(self.get_parameter('min_move').value)
        self.min_interval = float(self.get_parameter('min_interval').value)
        self.lost_sec = float(self.get_parameter('lost_sec').value)

        self.robot = None
        self.last_person = None    # person position used for the last goal
        self.last_sent = None      # time the last goal was sent
        self.last_alert = None     # time of the last suspicious message
        self.pending_target = None  # alert received before AMCL has a pose
        self.warned_pose = False

        self.goal_pub = self.create_publisher(PoseStamped, '/goal_pose', 10)
        # AMCL latches /amcl_pose and only republishes when the robot moves, so
        # ask for the last pose it already sent (transient-local).
        pose_qos = QoSProfile(depth=1, durability=DurabilityPolicy.TRANSIENT_LOCAL,
                              reliability=ReliabilityPolicy.RELIABLE)
        self.create_subscription(PoseWithCovarianceStamped, '/amcl_pose',
                                 self.on_pose, pose_qos)
        self.create_subscription(String, '/person_target', self.on_target, 10)
        self.create_timer(1.0, self.on_timer)
        self.get_logger().info('person_responder started')

    def on_pose(self, msg):
        p = msg.pose.pose.position
        self.robot = (p.x, p.y)
        if self.pending_target is not None:
            px, py = self.pending_target
            self.pending_target = None
            self.maybe_send_goal(px, py, self.get_clock().now())

    def on_target(self, msg):
        parsed = parse_target(msg.data)
        if parsed is None:
            self.get_logger().warn('bad /person_target message ignored')
            return
        px, py, suspicious = parsed
        if not suspicious:
            return
        now = self.get_clock().now()
        self.last_alert = now
        if self.robot is None:
            self.pending_target = (px, py)
            if not self.warned_pose:
                self.get_logger().warn('no /amcl_pose yet, set the initial pose first')
                self.warned_pose = True
            return
        self.maybe_send_goal(px, py, now)

    def maybe_send_goal(self, px, py, now):
        if self.last_person is not None:
            moved = math.hypot(px - self.last_person[0], py - self.last_person[1])
            waited = (now - self.last_sent).nanoseconds * 1e-9
            if moved < self.min_move or waited < self.min_interval:
                return
        self.send_goal(px, py, now)

    def send_goal(self, px, py, now):
        result = standoff_goal(self.robot, (px, py), self.standoff)
        if result is None:
            return   # already close enough
        gx, gy, yaw = result
        goal = PoseStamped()
        goal.header.frame_id = 'map'
        goal.header.stamp = now.to_msg()
        goal.pose.position.x, goal.pose.position.y = gx, gy
        goal.pose.orientation.z = math.sin(yaw / 2.0)
        goal.pose.orientation.w = math.cos(yaw / 2.0)
        self.goal_pub.publish(goal)
        self.last_person, self.last_sent = (px, py), now
        self.get_logger().info(
            f'suspicious person at ({px:.1f}, {py:.1f}) -> goal ({gx:.1f}, {gy:.1f})')

    def on_timer(self):
        if self.last_alert is None:
            return
        quiet = (self.get_clock().now() - self.last_alert).nanoseconds * 1e-9
        if quiet > self.lost_sec:
            self.get_logger().info('person no longer suspicious, ready for the next alert')
            self.last_person = self.last_sent = self.last_alert = None
            self.pending_target = None


def main():
    rclpy.init()
    node = PersonResponder()
    try:
        rclpy.spin(node)
    except KeyboardInterrupt:
        pass
    node.destroy_node()
    rclpy.shutdown()


if __name__ == '__main__':
    main()
