"""ROS 2 planner: A*, waypoint pruning and B-Spline smoothing."""

import math

from custom_navigation.astar import AStarPlanner
from custom_navigation.bspline import headings, smooth_path
from custom_navigation.grid_utils import GridMap
from custom_navigation.pruner import WaypointPruner
from geometry_msgs.msg import PoseStamped, PoseWithCovarianceStamped
from nav_msgs.msg import OccupancyGrid, Path
import numpy as np
import rclpy
from rclpy.node import Node
from rclpy.qos import DurabilityPolicy, QoSProfile, ReliabilityPolicy
from rclpy.time import Time
from tf2_ros import Buffer, TransformException, TransformListener


def make_path(points_xy, frame_id, stamp):
    """Build a nav_msgs/Path from an (N, 2) array of map coordinates."""
    path = Path()
    path.header.frame_id = frame_id
    path.header.stamp = stamp
    yaws = headings(points_xy)
    for (x, y), yaw in zip(points_xy, yaws):
        pose = PoseStamped()
        pose.header = path.header
        pose.pose.position.x = float(x)
        pose.pose.position.y = float(y)
        pose.pose.orientation.z = math.sin(float(yaw) / 2.0)
        pose.pose.orientation.w = math.cos(float(yaw) / 2.0)
        path.poses.append(pose)
    return path


def path_length(points_xy):
    """Return the length in metres of an (N, 2) polyline."""
    pts = np.asarray(points_xy, dtype=float)
    if len(pts) < 2:
        return 0.0
    return float(np.sum(np.hypot(*np.diff(pts, axis=0).T)))


class PlannerNode(Node):
    """Plan on /map from /amcl_pose to /goal_pose and publish the paths."""

    def __init__(self):
        """Declare parameters, subscriptions and publishers."""
        super().__init__('planner_node')
        self.declare_parameter('robot_radius', 0.22)
        self.declare_parameter('safety_margin', 0.10)
        self.declare_parameter('occupied_threshold', 50)
        self.declare_parameter('unknown_is_occupied', True)
        self.declare_parameter('los_margin_cells', 1)
        self.declare_parameter('path_spacing', 0.05)
        self.declare_parameter('map_frame', 'map')
        self.declare_parameter('base_frame', 'base_footprint')

        self.plan_map = None
        self.check_map = None
        self.pose = None
        # /amcl_pose is only published after the robot has moved ~0.25 m, so it
        # can be stale. The controller tracks the map->base TF, so plan from it too.
        self.tf_buffer = Buffer()
        self.tf_listener = TransformListener(self.tf_buffer, self)

        map_qos = QoSProfile(depth=1,
                             durability=DurabilityPolicy.TRANSIENT_LOCAL,
                             reliability=ReliabilityPolicy.RELIABLE)
        self.create_subscription(OccupancyGrid, '/map', self.on_map, map_qos)
        # AMCL publishes /amcl_pose transient-local and only when the robot moves,
        # so a late-starting planner must ask for the last pose it already sent.
        pose_qos = QoSProfile(depth=1,
                              durability=DurabilityPolicy.TRANSIENT_LOCAL,
                              reliability=ReliabilityPolicy.RELIABLE)
        self.create_subscription(PoseWithCovarianceStamped, '/amcl_pose',
                                 self.on_pose, pose_qos)
        self.create_subscription(PoseStamped, '/goal_pose', self.on_goal, 10)

        self.plan_pub = self.create_publisher(Path, '/plan', 10)
        self.pruned_pub = self.create_publisher(Path, '/pruned_path', 10)
        self.smooth_pub = self.create_publisher(Path, '/smooth_path', 10)
        self.get_logger().info('planner_node started (Ayela)')

    def on_map(self, msg):
        """Rebuild the planning and collision grids from a new map."""
        radius = self.get_parameter('robot_radius').value
        margin = self.get_parameter('safety_margin').value
        raw = GridMap.from_occupancy_grid(
            msg, self.get_parameter('occupied_threshold').value,
            self.get_parameter('unknown_is_occupied').value)
        self.plan_map = raw.copy().inflate(radius + margin)
        self.check_map = raw.inflate(radius)
        self.get_logger().info(
            'map received: %dx%d cells, %.3f m/cell'
            % (raw.W, raw.H, raw.resolution))

    def on_pose(self, msg):
        """Remember the latest AMCL pose."""
        p = msg.pose.pose.position
        self.pose = (p.x, p.y)

    def robot_xy(self):
        """Return the robot (x, y) in the map frame: TF first, /amcl_pose as fallback."""
        try:
            tf = self.tf_buffer.lookup_transform(
                self.get_parameter('map_frame').value,
                self.get_parameter('base_frame').value, Time())
            t = tf.transform.translation
            return (t.x, t.y)
        except TransformException:
            return self.pose

    def on_goal(self, msg):
        """Plan, prune and smooth a path to the goal and publish it."""
        if self.plan_map is None:
            self.get_logger().warn('No /map yet, cannot plan.')
            return
        robot = self.robot_xy()
        if robot is None:
            self.get_logger().warn('No robot pose yet (map->base TF or /amcl_pose), '
                                   'set the initial pose first.')
            return
        gm = self.plan_map
        sx, sy = robot
        gx, gy = msg.pose.position.x, msg.pose.position.y

        start = gm.nearest_free(gm.world_to_cell(sx, sy))
        goal = gm.nearest_free(gm.world_to_cell(gx, gy))
        if start is None or goal is None:
            self.get_logger().warn('Start or goal is not near any free cell.')
            return
        goal_moved = goal != gm.world_to_cell(gx, gy)
        if goal_moved:
            self.get_logger().warn('Goal is inside an obstacle, using nearest free cell.')

        cells = AStarPlanner(gm).plan(start, goal)
        if cells is None:
            self.get_logger().warn('A* found no path to the goal.')
            return
        pruned = WaypointPruner(
            gm, self.get_parameter('los_margin_cells').value).prune(cells)

        raw_xy = np.array([gm.cell_to_world(*c) for c in cells])
        pruned_xy = np.array([gm.cell_to_world(*c) for c in pruned])
        pruned_xy[0] = (sx, sy)
        if not goal_moved:
            pruned_xy[-1] = (gx, gy)
        smooth_xy = smooth_path(
            pruned_xy, is_clear=self.check_map.is_free_world,
            spacing=self.get_parameter('path_spacing').value)

        stamp = self.get_clock().now().to_msg()
        self.plan_pub.publish(make_path(raw_xy, 'map', stamp))
        self.pruned_pub.publish(make_path(pruned_xy, 'map', stamp))
        self.smooth_pub.publish(make_path(smooth_xy, 'map', stamp))
        self.get_logger().info(
            'path: %d A* cells -> %d waypoints, %.2f m (smooth %.2f m)'
            % (len(cells), len(pruned), path_length(raw_xy), path_length(smooth_xy)))


def main(args=None):
    """Run the planner node."""
    rclpy.init(args=args)
    node = PlannerNode()
    try:
        rclpy.spin(node)
    except KeyboardInterrupt:
        pass
    finally:
        node.destroy_node()
        if rclpy.ok():
            rclpy.shutdown()


if __name__ == '__main__':
    main()