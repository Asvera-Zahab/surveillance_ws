import time
from collections import deque

import cv2
import numpy as np
import rclpy
from rclpy.node import Node
from rclpy.qos import qos_profile_sensor_data
from sensor_msgs.msg import Image, CompressedImage
from std_msgs.msg import String
from ultralytics import YOLO

try:
    from cv_bridge import CvBridge
except Exception:
    CvBridge = None

COLORS = {'Staying': (0, 255, 255), 'Walking': (0, 255, 0), 'Running': (0, 0, 255)}


class YoloNode(Node):
    def __init__(self):
        super().__init__('yolo_node')
        self.declare_parameter('video_path', '')      # empty = use the Gazebo camera
        self.declare_parameter('show', False)         # True = open an OpenCV window
        self.declare_parameter('stay_thresh', 0.25)   # body-heights per second
        self.declare_parameter('run_thresh', 1.5)
        self.declare_parameter('window_sec', 1.0)
        self.declare_parameter('suspicious_sec', 5.0)

        self.stay_thresh = self.get_parameter('stay_thresh').value
        self.run_thresh = self.get_parameter('run_thresh').value
        self.window = self.get_parameter('window_sec').value
        self.suspicious_sec = self.get_parameter('suspicious_sec').value
        self.show = self.get_parameter('show').value

        self.model = YOLO('yolov8n.pt')
        self.bridge = CvBridge() if CvBridge else None
        self.history = {}      # track id -> deque of (time, cx, cy, height)
        self.stay_since = {}   # track id -> time the person started staying
        self.timer = None

        self.pub_activity = self.create_publisher(String, '/person_activity', 10)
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
        self.process(self.to_bgr(msg), msg.header.stamp.sec + msg.header.stamp.nanosec * 1e-9)

    def video_tick(self):
        ok, frame = self.cap.read()
        if not ok:
            self.get_logger().info('video finished')
            if self.timer is not None:
                self.timer.cancel()
            return
        self.process(frame, self.frame_idx / self.fps)
        self.frame_idx += 1

    # ---------- activity logic ----------
    def classify(self, tid, cx, cy, h, t):
        hist = self.history.setdefault(tid, deque())
        hist.append((t, cx, cy, h))
        while hist and t - hist[0][0] > self.window:
            hist.popleft()
        dt = t - hist[0][0]
        if dt < 0.4:
            return None
        dist = np.hypot(cx - hist[0][1], cy - hist[0][2])
        mean_h = np.mean([p[3] for p in hist])
        speed = dist / dt / max(mean_h, 1.0)   # body-heights per second
        if speed < self.stay_thresh:
            return 'Staying'
        if speed < self.run_thresh:
            return 'Walking'
        return 'Running'

    # ---------- main processing ----------
    def process(self, frame, t):
        res = self.model.track(frame, persist=True, classes=[0],
                               conf=0.4, verbose=False)[0]
        main_label, main_area = None, 0
        if res.boxes is not None and res.boxes.id is not None:
            boxes = res.boxes.xyxy.cpu().numpy()
            ids = res.boxes.id.int().cpu().tolist()
            for (x1, y1, x2, y2), tid in zip(boxes, ids):
                cx, cy, h = (x1 + x2) / 2, (y1 + y2) / 2, y2 - y1
                label = self.classify(tid, cx, cy, h, t)
                text = f'ID{tid}'
                color = (255, 255, 255)
                if label:
                    text += f' {label}'
                    color = COLORS[label]
                    if label == 'Staying':
                        start = self.stay_since.setdefault(tid, t)
                        if t - start >= self.suspicious_sec:
                            text += ' SUSPICIOUS'
                            self.get_logger().warn(
                                f'ID{tid} staying for {t - start:.0f}s')
                    else:
                        self.stay_since.pop(tid, None)
                    area = (x2 - x1) * h
                    if area > main_area:
                        main_area, main_label = area, label
                cv2.rectangle(frame, (int(x1), int(y1)), (int(x2), int(y2)), color, 2)
                cv2.putText(frame, text, (int(x1), max(int(y1) - 8, 15)),
                            cv2.FONT_HERSHEY_SIMPLEX, 0.6, color, 2)

        if main_label:
            self.pub_activity.publish(String(data=main_label))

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
