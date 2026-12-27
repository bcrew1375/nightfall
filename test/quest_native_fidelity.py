#!/usr/bin/env python3
"""The native renderer's pictures against the frame the Quest decoded.

Needs a debug APK streaming in front, `tools/quest.py forward`, and
test/native_fidelity_pattern.html full screen on the streamed monitor. Every
picture in a run is of one frame, so encoder loss doesn't count as an error.
Nothing is saved unless the pattern is recognised.

  /usr/bin/python3 test/quest_native_fidelity.py OUTDIR
  /usr/bin/python3 test/quest_native_fidelity.py --saved OUTDIR   # check those pictures again
"""
import base64
import json
from pathlib import Path
import sys
import zlib

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
import nf  # noqa: E402

FULL, LEFT, RIGHT = (0, 0, 1, 1), (0, 0, .5, 1), (.5, 0, .5, 1)


def capture():
    reply = nf.request({'cmd': 'eval', 'expr': '[primary_media_size().x, primary_media_size().y]'})
    width, height = map(int, reply['value'])
    half = width // 2
    # name: kind, w, h, crop, stereo mode, eye, disparity
    wanted = {'decoded': (0, width, height, FULL, 0, 0, 0), 'whole': (1, width, height, FULL, 0, 0, 0)}
    for side, crop in enumerate((LEFT, RIGHT)):
        wanted[f'crop_{side}'] = (1, half, height, crop, 0, 0, 0)
        wanted[f'crop_scaled_{side}'] = (1, half + 16, height + 16, crop, 0, 0, 0)
        wanted[f'eye_{side}'] = (1, half, height, FULL, 1, side, 0)
        wanted[f'eye_scaled_{side}'] = (1, width, height, FULL, 1, side, 0)
        for name, disparity in (('near', .05), ('far', -.05)):
            wanted[f'crop_{name}_{side}'] = (1, half, height, crop, 0, 0, disparity)
            wanted[f'eye_{name}_{side}'] = (1, half, height, FULL, 1, side, disparity)
        wanted[f'shown_{side}'] = (2, width, height, FULL, 0, side, 0)
    specs = [[k, w, h, *crop, mode, eye, disparity] for k, w, h, crop, mode, eye, disparity in wanted.values()]
    reply = nf.request({'cmd': 'native_capture', 'specs': specs}, timeout=60)
    if not reply.get('ok'):
        raise SystemExit(reply.get('error'))
    pictures = {}
    for (name, spec), data in zip(wanted.items(), reply['pictures']):
        raw = np.frombuffer(zlib.decompress(base64.b64decode(data)), np.uint8)
        pictures[name] = raw.reshape(spec[2], spec[1], 4)[::-1, :, :3].astype(int)
    return pictures


def main(out, saved):
    if saved:
        with np.load(out / 'pictures.npz') as archive:
            pictures = {name: archive[name].astype(int) for name in archive}
    else:
        pictures = capture()
    decoded = pictures['decoded']
    height, width = decoded.shape[:2]
    half = width // 2
    def patch(image, x, y, w, h):
        sx, sy = image.shape[1] / 1920, image.shape[0] / 1080
        return image[round(y * sy):round((y + h) * sy), round(x * sx):round((x + w) * sx)]
    red, green = (patch(decoded, x, 200, 100, 160).mean((0, 1)) for x in (600, 1200))
    ramp = {name: [patch(pictures[name], 144 + 96 * i + 24, 840, 48, 120).mean((0, 1)) for i in range(17)]
            for name in ('decoded', 'whole', 'shown_0', 'shown_1')}
    greys = [value.mean() for value in ramp['decoded']]
    if not (red[0] > 180 > 70 > red[1] and green[1] > 180 > 70 > green[0] and np.all(np.diff(greys) > 3)):
        raise SystemExit('the test pattern is not full screen on the streamed monitor; nothing was saved')

    failures, metrics = [], {'size': [width, height]}
    def check(name, value, limit):
        metrics[name] = round(float(value), 2)
        if value > limit:
            failures.append(f'{name}: {metrics[name]} (limit {limit})')

    # 1:1 pictures must equal the decoded frame, borders and seam lines included.
    halves = decoded[:, :half], decoded[:, half:]
    check('whole_max', abs(pictures['whole'] - decoded).max(), 1)
    for side in (0, 1):
        for kind in ('crop', 'eye'):
            check(f'{kind}_{side}_max', abs(pictures[f'{kind}_{side}'] - halves[side]).max(), 1)

    # The picture shown, statistics aside. Only equal while no depth is applied.
    metrics['shown_max'] = [int(abs(pictures[f'shown_{eye}'] - decoded).max()) for eye in (0, 1)]

    # 4:2:0 colour already bleeds across the seam in the decoded frame (*_seam,
    # against the same half's interior). The renderer must add nothing to that.
    solid, other = (red, green), (1, 0)
    def foreign(image, side, columns):
        rows = slice(round(image.shape[0] * 140 / 1080), round(image.shape[0] * 420 / 1080))
        edge = image[rows, -columns:] if side == 0 else image[rows, :columns]
        return max(0., (edge[..., other[side]].mean(0) - solid[side][other[side]]).max())
    for side in (0, 1):
        metrics[f'decoded_{side}_seam'] = round(float(foreign(halves[side], side, 2)), 2)
        for kind in ('crop', 'crop_scaled', 'crop_near', 'crop_far', 'eye', 'eye_scaled', 'eye_near', 'eye_far'):
            check(f'{kind}_{side}_added', max(0, foreign(pictures[f'{kind}_{side}'], side, 60) - foreign(halves[side], side, 2)), 2)
        # Shifted past its edge, a half must repeat its own last column.
        rows = slice(round(height * 140 / 1080), round(height * 420 / 1080))
        for kind in ('crop', 'eye'):
            shifted = pictures[f'{kind}_{"far" if side == 0 else "near"}_{side}'][rows]
            beyond = shifted[:, -40:] if side == 0 else shifted[:, :40]
            check(f'{kind}_{side}_past_edge', abs(beyond - halves[side][rows][:, -1:] if side == 0 else beyond - halves[side][rows][:, :1]).max(), 1)

    for name, values in ramp.items():
        metrics[f'ramp_{name}'] = [[round(float(v), 1) for v in value] for value in values]
        check(f'ramp_{name}_tint', max(np.ptp(value) for value in values), 2)
        check(f'ramp_{name}_error', max(abs(v - min(255, 16 * i)).max() for i, v in enumerate(values)), 3)
    metrics['failures'] = failures
    if not saved:
        out.mkdir(parents=True, exist_ok=True)
        np.savez_compressed(out / 'pictures.npz', **{k: v.astype(np.uint8) for k, v in pictures.items()})
    (out / 'summary.json').write_text(json.dumps(metrics, indent=2) + '\n')
    print(json.dumps(metrics))
    return bool(failures)


if __name__ == '__main__':
    sys.exit(main(Path(sys.argv[-1]), '--saved' in sys.argv))
