#!/usr/bin/env python3
"""Turn the Gazebo world (SDF) into a ROS occupancy map (PGM + YAML).

No driving or Cartographer needed. It reads the boxes and cylinders in the
world file, keeps the ones a laser scanner would hit, and draws them.

Usage:
  python3 sdf_to_map.py ../worlds/surveillance_world.sdf ../maps/surveillance_map
This writes surveillance_map.pgm and surveillance_map.yaml.
Then rebuild surveillance_bringup so the maps are installed.
"""
import argparse
import math
import os
import sys
import xml.etree.ElementTree as ET
from collections import deque


def pose_of(elem):
    p = elem.find('pose') if elem is not None else None
    v = [float(t) for t in (p.text.split() if p is not None and p.text else [])]
    v += [0.0] * (6 - len(v))
    return v[0], v[1], v[2], v[5]  # x, y, z, yaw (roll/pitch ignored)


def compose(parent, child):
    px, py, pz, pyaw = parent
    cx, cy, cz, cyaw = child
    c, s = math.cos(pyaw), math.sin(pyaw)
    return px + c * cx - s * cy, py + s * cx + c * cy, pz + cz, pyaw + cyaw


def shapes_in(elem, parent, out):
    """Collect box / cylinder shapes from a model, link or world element."""
    for child in elem:
        if child.tag == 'model':
            if child.get('name', '') in ('ground_plane',):
                continue
            shapes_in(child, compose(parent, pose_of(child)), out)
        elif child.tag == 'link':
            link_pose = compose(parent, pose_of(child))
            has_collision = child.find('collision') is not None
            for sh in child.findall('collision' if has_collision else 'visual'):
                geo = sh.find('geometry')
                if geo is None:
                    continue
                x, y, z, yaw = compose(link_pose, pose_of(sh))
                box = geo.find('box/size')
                cyl = geo.find('cylinder')
                if box is not None:
                    sx, sy, sz = [float(t) for t in box.text.split()]
                    out.append(('box', x, y, z, yaw, sx, sy, sz))
                elif cyl is not None:
                    r = float(cyl.find('radius').text)
                    ln = float(cyl.find('length').text)
                    out.append(('cyl', x, y, z, yaw, r, r, ln))
        elif child.tag == 'include':
            print('WARNING: <include> found (%s). Included models are not '
                  'drawn; use the Cartographer method for those.'
                  % (child.findtext('uri', '?')), file=sys.stderr)


def extent(sh):
    kind, x, y, z, yaw, a, b, h = sh
    if kind == 'cyl':
        return x - a, y - a, x + a, y + a
    hx = abs(math.cos(yaw)) * a / 2 + abs(math.sin(yaw)) * b / 2
    hy = abs(math.sin(yaw)) * a / 2 + abs(math.cos(yaw)) * b / 2
    return x - hx, y - hy, x + hx, y + hy


def inside(sh, px, py):
    kind, x, y, z, yaw, a, b, h = sh
    dx, dy = px - x, py - y
    c, s = math.cos(-yaw), math.sin(-yaw)
    lx, ly = c * dx - s * dy, s * dx + c * dy
    if kind == 'cyl':
        return lx * lx + ly * ly <= a * a
    return abs(lx) <= a / 2 and abs(ly) <= b / 2


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('sdf')
    ap.add_argument('out_prefix', help='path without extension')
    ap.add_argument('--resolution', type=float, default=0.05)
    ap.add_argument('--zmin', type=float, default=0.05,
                    help='lowest height the laser can hit (m)')
    ap.add_argument('--zmax', type=float, default=0.50,
                    help='highest height the laser can hit (m)')
    ap.add_argument('--margin', type=float, default=0.25,
                    help='unknown border around the room (m)')
    a = ap.parse_args()

    world = ET.parse(a.sdf).getroot().find('world')
    if world is None:
        sys.exit('No <world> element found in %s' % a.sdf)
    allshapes = []
    shapes_in(world, (0, 0, 0, 0), allshapes)
    shapes = [s for s in allshapes
              if s[3] + s[7] / 2 >= a.zmin and s[3] - s[7] / 2 <= a.zmax]
    print('Found %d shapes, %d at laser height.' % (len(allshapes), len(shapes)))
    if not shapes:
        sys.exit('Nothing to draw. Try --zmin/--zmax or check the SDF.')

    ext = [extent(s) for s in shapes]
    xmin = min(e[0] for e in ext) - a.margin
    ymin = min(e[1] for e in ext) - a.margin
    xmax = max(e[2] for e in ext) + a.margin
    ymax = max(e[3] for e in ext) + a.margin
    res = a.resolution
    w = int(math.ceil((xmax - xmin) / res))
    h = int(math.ceil((ymax - ymin) / res))

    occ = [[False] * w for _ in range(h)]  # row 0 = bottom (map frame)
    for sh, e in zip(shapes, ext):
        c0 = max(0, int((e[0] - xmin) / res) - 1)
        c1 = min(w - 1, int((e[2] - xmin) / res) + 1)
        r0 = max(0, int((e[1] - ymin) / res) - 1)
        r1 = min(h - 1, int((e[3] - ymin) / res) + 1)
        for r in range(r0, r1 + 1):
            for c in range(c0, c1 + 1):
                if inside(sh, xmin + (c + 0.5) * res, ymin + (r + 0.5) * res):
                    occ[r][c] = True

    # Free space reachable from the border is outside the room: unknown.
    outside = [[False] * w for _ in range(h)]
    q = deque()
    for r in range(h):
        for c in (0, w - 1):
            q.append((r, c))
    for c in range(w):
        for r in (0, h - 1):
            q.append((r, c))
    while q:
        r, c = q.popleft()
        if not (0 <= r < h and 0 <= c < w) or outside[r][c] or occ[r][c]:
            continue
        outside[r][c] = True
        q.extend(((r + 1, c), (r - 1, c), (r, c + 1), (r, c - 1)))

    pgm = a.out_prefix + '.pgm'
    os.makedirs(os.path.dirname(os.path.abspath(pgm)), exist_ok=True)
    with open(pgm, 'wb') as f:
        f.write(b'P5\n%d %d\n255\n' % (w, h))
        for r in range(h - 1, -1, -1):  # PGM row 0 = top
            f.write(bytes(0 if occ[r][c] else 205 if outside[r][c] else 254
                          for c in range(w)))
    with open(a.out_prefix + '.yaml', 'w') as f:
        f.write('image: %s\nmode: trinary\nresolution: %s\n'
                'origin: [%.3f, %.3f, 0.0]\nnegate: 0\n'
                'occupied_thresh: 0.65\nfree_thresh: 0.196\n'
                % (os.path.basename(pgm), res, xmin, ymin))
    print('Wrote %s (%dx%d cells, origin %.2f, %.2f) and the .yaml'
          % (pgm, w, h, xmin, ymin))


if __name__ == '__main__':
    main()
