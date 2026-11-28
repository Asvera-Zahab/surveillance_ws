#!/usr/bin/env python3
"""Fake rosbridge for testing the Flutter map WITHOUT ROS.

  pip install websockets
  python mock_rosbridge.py ..\\..\\src\\surveillance_bringup\\maps\\surveillance_map.yaml

Then press Connect in the app (ws://localhost:9090). It serves /map (and the
/map_server/map service), a moving robot pose on /amcl_pose, and a straight
/plan to any goal you send, a fake top-down camera picture (both camera
topics) and a Walking/Staying/Running label on /person_activity.
"""
import argparse
import asyncio
import base64
import json
import math
import os
import struct
import time
import zlib


def read_pgm(path):
    with open(path, 'rb') as f:
        raw = f.read()
    tokens, i = [], 0
    while len(tokens) < 4:
        while raw[i:i + 1].isspace():
            i += 1
        if raw[i:i + 1] == b'#':
            while raw[i:i + 1] != b'\n':
                i += 1
            continue
        j = i
        while not raw[j:j + 1].isspace():
            j += 1
        tokens.append(raw[i:j])
        i = j
    i += 1  # single whitespace after maxval
    assert tokens[0] == b'P5', 'only binary PGM (P5) supported'
    w, h = int(tokens[1]), int(tokens[2])
    return w, h, raw[i:i + w * h]


def load_map(yaml_path):
    cfg = {}
    for line in open(yaml_path):
        if ':' in line:
            k, v = line.split(':', 1)
            cfg[k.strip()] = v.strip()
    res = float(cfg['resolution'])
    ox, oy = [float(t) for t in cfg['origin'].strip('[]').split(',')][:2]
    occ_th = float(cfg.get('occupied_thresh', 0.65))
    free_th = float(cfg.get('free_thresh', 0.196))
    negate = int(cfg.get('negate', 0))
    w, h, pix = read_pgm(os.path.join(os.path.dirname(yaml_path), cfg['image']))
    data = [0] * (w * h)
    for row in range(h):
        for col in range(w):
            p = pix[row * w + col]
            occ = p / 255 if negate else (255 - p) / 255
            v = 100 if occ > occ_th else (0 if occ < free_th else -1)
            data[(h - 1 - row) * w + col] = v  # map row 0 = bottom
    return {
        'header': {'stamp': {'sec': 0, 'nanosec': 0}, 'frame_id': 'map'},
        'info': {
            'map_load_time': {'sec': 0, 'nanosec': 0},
            'resolution': res, 'width': w, 'height': h,
            'origin': {'position': {'x': ox, 'y': oy, 'z': 0.0},
                       'orientation': {'x': 0.0, 'y': 0.0, 'z': 0.0, 'w': 1.0}},
        },
        'data': data,
    }


SCALE = 2  # pixels per map cell in the fake camera picture


def png_bytes(w, h, rgb):
    """Minimal PNG encoder (no extra packages needed)."""
    raw = b''.join(b'\x00' + bytes(rgb[y * w * 3:(y + 1) * w * 3]) for y in range(h))

    def chunk(tag, data):
        c = struct.pack('>I', len(data)) + tag + data
        return c + struct.pack('>I', zlib.crc32(tag + data) & 0xFFFFFFFF)

    return (b'\x89PNG\r\n\x1a\n'
            + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0))
            + chunk(b'IDAT', zlib.compress(raw, 1))
            + chunk(b'IEND', b''))


def build_base(map_msg):
    """Top-down picture of the map, used as the fake camera view."""
    info = map_msg['info']
    w, h = info['width'], info['height']
    data = map_msg['data']
    W, H = w * SCALE, h * SCALE
    img = bytearray(W * H * 3)
    for row in range(h):  # picture row 0 = top = highest map row
        src = (h - 1 - row) * w
        line = bytearray()
        for col in range(w):
            v = data[src + col]
            c = (30, 30, 30) if v == 100 else (245, 245, 245) if v == 0 else (200, 205, 210)
            line += bytes(c) * SCALE
        for k in range(SCALE):
            o = (row * SCALE + k) * W * 3
            img[o:o + W * 3] = line
    return W, H, img


def draw_square(img, W, H, cx, cy, half, color):
    for y in range(max(0, int(cy) - half), min(H, int(cy) + half + 1)):
        for x in range(max(0, int(cx) - half), min(W, int(cx) + half + 1)):
            o = (y * W + x) * 3
            img[o:o + 3] = bytes(color)


def make_frame(base, info, rx, ry, t):
    W, H, img0 = base
    img = bytearray(img0)
    res = info['resolution']
    ox, oy = info['origin']['position']['x'], info['origin']['position']['y']
    h = info['height']

    def to_px(x, y):
        return (x - ox) / res * SCALE, (h - (y - oy) / res) * SCALE

    px, py = to_px(1.6 * math.cos(t * 0.5), 1.6 * math.sin(t * 0.5))
    draw_square(img, W, H, px, py, 9, (230, 126, 34))   # person (orange)
    px, py = to_px(rx, ry)
    draw_square(img, W, H, px, py, 6, (14, 124, 134))    # robot (teal)
    return png_bytes(W, H, img)


def activity_at(t):
    phase = t % 12
    return 'Walking' if phase < 5 else 'Staying' if phase < 8 else 'Running'


def quat(yaw):
    return {'x': 0.0, 'y': 0.0, 'z': math.sin(yaw / 2), 'w': math.cos(yaw / 2)}


def pose_msg(x, y, yaw):
    return {'header': {'stamp': {'sec': 0, 'nanosec': 0}, 'frame_id': 'map'},
            'pose': {'pose': {'position': {'x': x, 'y': y, 'z': 0.0},
                              'orientation': quat(yaw)},
                     'covariance': [0.0] * 36}}


def path_msg(points):
    return {'header': {'stamp': {'sec': 0, 'nanosec': 0}, 'frame_id': 'map'},
            'poses': [{'header': {'frame_id': 'map'},
                       'pose': {'position': {'x': x, 'y': y, 'z': 0.0},
                                'orientation': quat(0.0)}} for x, y in points]}


async def main_async(map_msg, port):
    import websockets
    base = build_base(map_msg)

    async def handler(ws, path=None):
        subs = set()
        st = {'x': 0.0, 'y': 0.0, 'yaw': 0.0, 'goal': None}

        async def send(topic, msg):
            await ws.send(json.dumps({'op': 'publish', 'topic': topic, 'msg': msg}))

        async def loop():
            n = 0
            last_act = None
            t0 = time.time()
            while True:
                n += 1
                t = time.time() - t0
                g = st['goal']
                if g:
                    dx, dy = g[0] - st['x'], g[1] - st['y']
                    d = math.hypot(dx, dy)
                    if d < 0.1:
                        st['goal'] = None
                        if '/plan' in subs:
                            await send('/plan', path_msg([]))
                    else:
                        st['yaw'] = math.atan2(dy, dx)
                        st['x'] += dx / d * 0.08
                        st['y'] += dy / d * 0.08
                        pts = [(st['x'] + dx * f / 20, st['y'] + dy * f / 20)
                               for f in range(21)]
                        for t in ('/plan', '/smooth_path'):
                            if t in subs:
                                await send(t, path_msg(pts))
                if '/amcl_pose' in subs:
                    await send('/amcl_pose', pose_msg(st['x'], st['y'], st['yaw']))
                act = activity_at(t)
                if '/person_activity' in subs and act != last_act:
                    last_act = act
                    await send('/person_activity', {'data': act})
                cams = [c for c in ('/yolo/annotated/compressed',
                                    '/surveillance_camera/image_raw/compressed')
                        if c in subs]
                if cams and n % 2 == 0:
                    frame = base64.b64encode(
                        make_frame(base, map_msg['info'], st['x'], st['y'], t)).decode()
                    for c in cams:
                        await send(c, {'header': {'stamp': {'sec': 0, 'nanosec': 0},
                                                  'frame_id': 'camera'},
                                       'format': 'png', 'data': frame})
                await asyncio.sleep(0.2)

        task = asyncio.create_task(loop())
        print('client connected')
        try:
            async for raw in ws:
                m = json.loads(raw)
                op = m.get('op')
                if op == 'subscribe':
                    subs.add(m['topic'])
                    print('subscribe', m['topic'])
                    if m['topic'] == '/map':
                        await send('/map', map_msg)
                elif op == 'unsubscribe':
                    subs.discard(m['topic'])
                elif op == 'call_service' and str(m.get('service', '')).startswith('/rosapi/'):
                    topic = (m.get('args') or {}).get('topic', '')
                    served = {'/map', '/amcl_pose', '/plan', '/smooth_path',
                              '/person_activity', '/yolo/annotated/compressed',
                              '/surveillance_camera/image_raw/compressed'}
                    listened = {'/cmd_vel', '/goal_pose', '/initialpose'}
                    if m['service'] == '/rosapi/publishers':
                        vals = {'publishers': ['/mock_node'] if topic in served else []}
                    elif m['service'] == '/rosapi/subscribers':
                        vals = {'subscribers': ['/mock_node'] if topic in listened else []}
                    else:
                        vals = {}
                    await ws.send(json.dumps({
                        'op': 'service_response', 'service': m['service'],
                        'id': m.get('id'), 'values': vals, 'result': True}))
                elif op == 'call_service' and m.get('service') == '/map_server/map':
                    await ws.send(json.dumps({
                        'op': 'service_response', 'service': m['service'],
                        'id': m.get('id'), 'values': {'map': map_msg}, 'result': True}))
                elif op == 'publish' and m.get('topic') == '/goal_pose':
                    p = m['msg']['pose']['position']
                    st['goal'] = (p['x'], p['y'])
                    print('goal', p['x'], p['y'])
                elif op == 'publish' and m.get('topic') == '/initialpose':
                    p = m['msg']['pose']['pose']['position']
                    st['x'], st['y'] = p['x'], p['y']
                    print('initial pose', p['x'], p['y'])
        finally:
            task.cancel()
            print('client left')

    async with websockets.serve(handler, '0.0.0.0', port):
        print('Mock rosbridge on ws://localhost:%d  (map %dx%d)' % (
            port, map_msg['info']['width'], map_msg['info']['height']))
        await asyncio.Future()


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('map_yaml')
    ap.add_argument('--port', type=int, default=9090)
    a = ap.parse_args()
    asyncio.run(main_async(load_map(a.map_yaml), a.port))
