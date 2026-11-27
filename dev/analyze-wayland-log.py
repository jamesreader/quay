"""Frame-timing analysis of a WAYLAND_DEBUG=1 client log for the dock surface."""
import re
import statistics
import sys
from collections import Counter

path, surf = sys.argv[1], sys.argv[2]  # e.g. run-tour.log 46
ts_re = re.compile(r'^\[\s*([\d.]+)\]')
commits, motions, enters, leaves = [], [], [], []
damage = Counter()
buffers = Counter()
frame_reqs = 0
attach_buf = {}
for line in open(path, errors='replace'):
    m = ts_re.match(line)
    if not m:
        continue
    t = float(m.group(1))
    if f'-> wl_surface#{surf}.commit' in line:
        commits.append(t)
    elif f'-> wl_surface#{surf}.frame' in line:
        frame_reqs += 1
    elif f'-> wl_surface#{surf}.damage' in line:
        d = re.search(r'damage(?:_buffer)?\(([-\d, ]+)\)', line)
        if d:
            damage[d.group(1)] += 1
    elif 'create_buffer(' in line:
        b = re.search(r'create_buffer\(new id wl_buffer#(\d+), \d+, (\d+), (\d+)', line)
        if b:
            attach_buf[b.group(1)] = (int(b.group(2)), int(b.group(3)))
    elif f'-> wl_surface#{surf}.attach' in line:
        b = re.search(r'wl_buffer#(\d+)', line)
        if b and b.group(1) in attach_buf:
            buffers[attach_buf[b.group(1)]] += 1
    elif 'wl_pointer#' in line and '.motion(' in line:
        motions.append(t)
    elif 'wl_pointer#' in line and f'.enter(' in line and f'wl_surface#{surf},' in line:
        enters.append(t)
    elif 'wl_pointer#' in line and f'.leave(' in line and f'wl_surface#{surf})' in line:
        leaves.append(t)

def stats(xs):
    if not xs:
        return 'n/a'
    xs = sorted(xs)
    p = lambda q: xs[min(len(xs) - 1, int(q * len(xs)))]
    return (f'n={len(xs)} median={statistics.median(xs):.1f}ms p10={p(.1):.1f} '
            f'p90={p(.9):.1f} max={xs[-1]:.1f}')

print(f'commits on #{surf}: {len(commits)}, frame callbacks requested: {frame_reqs}')
print('buffer sizes attached:', buffers.most_common(5))
print('damage rects:', damage.most_common(4))
print()
for i, e in enumerate(enters):
    l = next((x for x in leaves if x > e), None)
    if l is None:
        continue
    c = [x for x in commits if e <= x <= l]
    mv = [x for x in motions if e <= x <= l]
    iv = [b - a for a, b in zip(c, c[1:])]
    first = [b - a for a, b in zip(c, c[1:]) if a - e < 500]
    after = [x for x in commits if l < x <= l + 800]
    ivo = [b - a for a, b in zip(after, after[1:])]
    print(f'hover {i}: {(l - e) / 1000:.2f}s, {len(mv)} moves, {len(c)} commits '
          f'({len(c) / max((l - e) / 1000, 0.001):.0f}/s)')
    print(f'   all intervals   {stats(iv)}')
    print(f'   first 500ms     {stats(first)}')
    print(f'   800ms after leave: {len(after)} commits, {stats(ivo)}')
