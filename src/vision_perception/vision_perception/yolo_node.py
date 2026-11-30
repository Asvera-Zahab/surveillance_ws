import json
from collections import deque

import cv2
import numpy as np
import rclpy
from rclpy.node import Node
from rclpy.qos import qos_profile_sensor_data
from sensor_msgs.msg import Image, CompressedImage
from std_msgs.msg import String
from ultralytics import YOLO

from vision_perception.ground_projection import GroundProjector

try:
    from cv_bridge import CvBridge
except Exception:
    CvBridge = None

COLORS = {'Staying': (0, 255, 255), 'Walking': (0, 255, 0), 'Running': (0, 0, 255)}
PERSON_HEIGHT_M = 1.7   # only used to print an approximate speed in m/s


def as_bool(value):
    return value in (True, 'true', 'True', '1', 1)


class YoloNode(Node):
    def __init__(self):
        super().__init__('yolo_node')
        self.declare_parameter('video_path', '')       # empty = use the Gazebo camera
        self.declare_parameter('show', False)          # True = open an OpenCV window
        self.declare_parameter('single_person', True)  # True = follow the largest person only
        self.declare_parameter('print_speed', True)    # print the measured speed every frame
        self.declare_parameter('conf', 0.25)           # YOLO confidence limit
        self.declare_parameter('stay_thresh', 0.25)    # body-heights per second
        self.declare_parameter('run_thresh', 1.2)      # body-heights per second
        self.declare_parameter('window_sec', 1.0)      # seconds of movement to average
        self.declare_parameter('suspicious_sec', 5.0)  # staying this long = suspicious
        self.declare_parameter('lost_sec', 2.0)        # forget a person unseen this long
        # fixed Gazebo camera pose (from surveillance_world.sdf), used to find the
        # person's position on the map floor
        self.declare_parameter('cam_x', -4.5)
        self.declare_parameter('cam_y', -4.5)
        self.declare_parameter('cam_z', 2.5)
        self.declare_parameter('cam_pitch', 0.5)
        self.declare_parameter('cam_yaw', 0.785)
        self.declare_parameter('cam_hfov', 1.2)

        self.stay_thresh = float(self.get_parameter('stay_thresh').value)
        self.run_thresh = float(self.get_parameter('run_thresh').value)
        self.window = float(self.get_parameter('window_sec').value)
        self.suspicious_sec = float(self.get_parameter('suspicious_sec').value)
        self.lost_sec = float(self.get_parameter('lost_sec').value)
        self.conf = float(self.get_parameter('conf').value)
        self.show = as_bool(self.get_parameter('show').value)
        self.single_person = as_bool(self.get_parameter('single_person').value)
        self.print_speed = as_bool(self.get_parameter('print_speed').value)

        self.model = YOLO('yolov8n.pt')
        self.projector = GroundProjector(
            *[float(self.get_parameter(n).value) for n in
              ('cam_x', 'cam_y', 'cam_z', 'cam_pitch', 'cam_yaw', 'cam_hfov')])
        self.bridge = CvBridge() if CvBridge else None
        self.history = {}       # id -> deque of (time, cx, cy, height)
        self.stay_since = {}    # id -> time the person stopped moving
        self.last_label = {}    # id -> last activity (for the change log)
        self.alerted = set()    # ids already reported as suspicious
        self.last_seen = None
        self.timer = None

        # /person_activity   = activity of the biggest person (label only)
        # /person_activities = every person with their ID, as JSON text
        self.pub_activity = self.create_publisher(String, '/person_activity', 10)
        self.pub_activities = self.create_publisher(String, '/person_activities', 10)
        # /person_target = biggest person: id, activity, suspicious flag and map x, y
        self.pub_target = self.create_publisher(String, '/person_target', 10)
        self.pub_image = self.create_publisher(
            CompressedImage, '/yolo/annotated/compressed', 10)

        video_path = self.get_parameter('video_path').value
        if video_path:
            self.cap = cv2.VideoCapture(video_path)
            self.fps = self.cap.get(cv2.CAP_PROP_FPS) or 30.0
            self.frame_idx = 0
            self.timer = self.create_timer(1.0 / self.fps, self.video_tick)
            self.get_logger().info(f'yolo_node: reading video {video_path}')
        else:
            self.create_subscription(
                Image, '/surveillance_camera/image_raw',
                self.image_cb, qos_profile_sensor_data)
            self.get_logger().info('yolo_node: reading /surveillance_camera/image_raw')
        mode = 'single person' if self.single_person else 'multi person (tracker IDs)'
        self.get_logger().info(
            f'mode: {mode} | stay<{self.stay_thresh} run>={self.run_thresh} '
            f'suspicious>={self.suspicious_sec}s')

    # ---------- input ----------
    def to_bgr(self, msg):
        try:
            return self.bridge.imgmsg_to_cv2(msg, 'bgr8')
        except Exception:  # fallback if cv_bridge fails (numpy version clash)
            arr = np.frombuffer(msg.data, np.uint8).reshape(msg.height, msg.width, -1)
            if msg.encoding == 'rgb8':
                return cv2.cvtColor(arr, cv2.COLOR_RGB2BGR)
            return arr.copy()

    def image_cb(self, msg):
        # use the simulation time stamped on the frame, so speed stays correct
        # even when Gazebo runs slower than real time
        t = msg.header.stamp.sec + msg.header.stamp.nanosec * 1e-9
        self.process(self.to_bgr(msg), t)

    def video_tick(self):
        ok, frame = self.cap.read()
        if not ok:
            self.get_logger().info('video finished')
            if self.timer is not None:
                self.timer.cancel()
            return
        self.process(frame, self.frame_idx / self.fps)
        self.frame_idx += 1

    # ---------- detection ----------
    def detect(self, frame):
        """Return a list of (x1, y1, x2, y2, id)."""
        if self.single_person:
            res = self.model.predict(frame, classes=[0], conf=self.conf,
                                     verbose=False)[0]
            if res.boxes is None or len(res.boxes) == 0:
                return []
            boxes = res.boxes.xyxy.cpu().numpy()
            areas = (boxes[:, 2] - boxes[:, 0]) * (boxes[:, 3] - boxes[:, 1])
            b = boxes[int(np.argmax(areas))]
            return [(b[0], b[1], b[2], b[3], 1)]
        res = self.model.track(frame, persist=True, classes=[0], conf=self.conf,
                               tracker='bytetrack.yaml', verbose=False)[0]
        if res.boxes is None or res.boxes.id is None:
            return []
        boxes = res.boxes.xyxy.cpu().numpy()
        ids = res.boxes.id.int().cpu().tolist()
        return [(b[0], b[1], b[2], b[3], i) for b, i in zip(boxes, ids)]

    # ---------- activity logic ----------
    def classify(self, tid, cx, cy, h, t):
        hist = self.history.setdefault(tid, deque())
        hist.append((t, cx, cy, h))
        while hist and t - hist[0][0] > self.window:
            hist.popleft()
        dt = t - hist[0][0]
        if dt < 0.4:
            return None, 0.0
        dist = np.hypot(cx - hist[0][1], cy - hist[0][2])
        mean_h = np.mean([p[3] for p in hist])
        speed = dist / dt / max(mean_h, 1.0)   # body-heights per second
        if speed < self.stay_thresh:
            return 'Staying', speed
        if speed < self.run_thresh:
            return 'Walking', speed
        return 'Running', speed

    # ---------- main processing ----------
    def process(self, frame, t):
        dets = self.detect(frame)
        if dets:
            self.last_seen = t
        elif self.last_seen is not None and t - self.last_seen > self.lost_sec:
            self.history.clear()
            self.stay_since.clear()
            self.last_label.clear()
            self.alerted.clear()

        main_label, main_area, main_target = None, 0, None
        img_h, img_w = frame.shape[:2]
        if (img_w, img_h) != (self.projector.w, self.projector.h):
            self.projector.set_size(img_w, img_h)
        labels = {}   # id -> activity, for /person_activities
        for x1, y1, x2, y2, tid in dets:
            cx, cy, h = (x1 + x2) / 2, (y1 + y2) / 2, y2 - y1
            label, speed = self.classify(tid, cx, cy, h, t)
            text = f'ID{tid}'
            color = (255, 255, 255)
            suspicious = False
            if label:
                labels[str(tid)] = label
                text += f' {label} {speed:.2f}'
                color = COLORS[label]

                if self.print_speed:
                    self.get_logger().info(
                        f'ID{tid} {label:8s} speed={speed:.2f} body-heights/s '
                        f'(~{speed * PERSON_HEIGHT_M:.1f} m/s)')
                if self.last_label.get(tid) != label:
                    self.get_logger().info(
                        f'ID{tid}: {self.last_label.get(tid) or "new"} -> {label}')
                    self.last_label[tid] = label

                if label == 'Staying':
                    # count from the moment the person stopped (start of the window)
                    start = self.stay_since.setdefault(tid, self.history[tid][0][0])
                    dur = t - start
                    if dur >= self.suspicious_sec:
                        text += ' SUSPICIOUS'
                        suspicious = True
                        if tid not in self.alerted:
                            self.alerted.add(tid)
                            self.get_logger().warn(
                                f'SUSPICIOUS: ID{tid} has stayed still for {dur:.0f}s')
                else:
                    self.stay_since.pop(tid, None)
                    self.alerted.discard(tid)
                area = (x2 - x1) * h
                if area > main_area:
                    main_area, main_label = area, label
                    main_target = (tid, label, suspicious, (x1 + x2) / 2, y2)

            cv2.rectangle(frame, (int(x1), int(y1)), (int(x2), int(y2)), color, 2)
            cv2.putText(frame, text, (int(x1), max(int(y1) - 8, 15)),
                        cv2.FONT_HERSHEY_SIMPLEX, 0.6, color, 2)

        if main_label:
            self.pub_activity.publish(String(data=main_label))
        if labels:
            self.pub_activities.publish(
                String(data=json.dumps(labels, sort_keys=True)))
        if main_target and not self.get_parameter('video_path').value:
            tid, label, suspicious, u, v = main_target   # (u, v) = feet of the person
            xy = self.projector.pixel_to_ground(u, v)
            if xy is not None:
                self.pub_target.publish(String(data=json.dumps({
                    'id': tid, 'label': label, 'suspicious': suspicious,
                    'x': round(xy[0], 2), 'y': round(xy[1], 2)})))

        out = CompressedImage()
        out.header.stamp = self.get_clock().now().to_msg()
        out.format = 'jpeg'
        out.data = cv2.imencode('.jpg', frame)[1].tobytes()
        self.pub_image.publish(out)

        if self.show:
            cv2.imshow('yolo_node', frame)
            cv2.waitKey(1)


def main():
    rclpy.init()
    node = YoloNode()
    try:
        rclpy.spin(node)
    except KeyboardInterrupt:
        pass
    node.destroy_node()
    rclpy.shutdown()


if __name__ == '__main__':
    main()
