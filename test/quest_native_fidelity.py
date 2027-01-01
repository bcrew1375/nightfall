#!/usr/bin/env python3
"""The native renderer's pictures against the frame the Quest decoded.

Needs a debug APK streaming in front, `tools/quest.py forward`, and
test/native_fidelity_pattern.html full screen on the main streamed monitor. If
that monitor shares its video with others, only the picture shown is checked.
Every picture in a run is of one frame, so encoder loss doesn't count as an
error. Nothing is saved unless the pattern is recognised.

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

# The colour patches of the pattern, in its order.
COLOURS = [(int(c[:2], 16), int(c[2:4], 16), int(c[4:], 16)) for c in (
    'ff0000 00ff00 0000ff 00ffff ff00ff ffff00 c04040 40c040 '
    '4040c0 802020 208020 202080 e0b090 60a0e0 f08020 806040').split()]
FULL, LEFT, RIGHT = (0, 0, 1, 1), (0, 0, .5, 1), (.5, 0, .5, 1)


def capture():
    reply = nf.request({'cmd': 'eval', 'expr': '[primary_media_size().x, primary_media_size().y, '
                        'primary_screen.uv_region.x, primary_screen.uv_region.y, '
                        'primary_screen.uv_region.z, primary_screen.uv_region.w]'})
    width, height, x, y, w, h = reply['value']
    x, y, w, h = (round(v) for v in (x * width, y * height, w * width, h * height))
    width, height = int(width), int(height)
    shared = (w, h) != (width, height)  # several monitors in one video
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
        wanted[f'shown_{side}'] = (2, w, h, FULL, 0, side, 0)
    if shared:  # the drawn cases cover the whole video
        wanted = {name: spec for name, spec in wanted.items() if name == 'decoded' or spec[0] == 2}
    specs = [[k, w, h, *crop, mode, eye, disparity] for k, w, h, crop, mode, eye, disparity in wanted.values()]
    reply = nf.request({'cmd': 'native_capture', 'specs': specs}, timeout=60)
    if not reply.get('ok'):
        raise SystemExit(reply.get('error'))
    pictures = {}
    for (name, spec), data in zip(wanted.items(), reply['pictures']):
        raw = np.frombuffer(zlib.decompress(base64.b64decode(data)), np.uint8)
        pictures[name] = raw.reshape(spec[2], spec[1], 4)[::-1, :, :3].astype(int)
    if shared:
        pictures['decoded'] = pictures['decoded'][y:y + h, x:x + w]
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
            for name in ('decoded', 'whole', 'shown_0', 'shown_1') if name in pictures}
    greys = [value.mean() for value in ramp['decoded']]
    if not (red[0] > 180 > 70 > red[1] and green[1] > 180 > 70 > green[0] and np.all(np.diff(greys) > 3)):
        raise SystemExit('the test pattern is not full screen on the streamed monitor; nothing was saved')

    failures, metrics = [], {'size': [width, height]}
    def check(name, value, limit):
        metrics[name] = round(float(value), 2)
        if value > limit:
            failures.append(f'{name}: {metrics[name]} (limit {limit})')

    # The picture shown, statistics aside. Only equal while no depth is applied.
    metrics['shown_max'] = [int(abs(pictures[f'shown_{eye}'] - decoded).max()) for eye in (0, 1)]

    if 'whole' in pictures:
        # 1:1 pictures must equal the decoded frame, borders and seam lines included.
        halves = decoded[:, :half], decoded[:, half:]
        check('whole_max', abs(pictures['whole'] - decoded).max(), 1)
        for side in (0, 1):
            for kind in ('crop', 'eye'):
                check(f'{kind}_{side}_max', abs(pictures[f'{kind}_{side}'] - halves[side]).max(), 1)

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

    # Colours against the original. A mixed-up BT.601/BT.709 conversion is off by
    # 20 or more here and doesn't show in the greys.
    for name in ramp:
        values = [patch(pictures[name], 144 + 96 * (i if i < 8 else i + 1) + 24, 680, 48, 60).mean((0, 1))
                  for i in range(len(COLOURS))]
        metrics[f'colours_{name}'] = [[round(float(v), 1) for v in value] for value in values]
        check(f'colours_{name}_error', max(abs(value - wanted).max() for value, wanted in zip(values, COLOURS)), 4)

    # The 64 darkest greys. 8-bit limited range has 55 codes for them, so some
    # neighbours merge and some steps are 2; a renderer fault adds to that.
    for name in ramp:
        values = [patch(pictures[name], 192 + 24 * i + 8, 1022, 8, 30).mean((0, 1)) for i in range(64)]
        levels = np.round([value.mean() for value in values])
        metrics[f'dark_{name}_levels'] = len(set(levels))
        metrics[f'dark_{name}_reversals'] = int((np.diff(levels) < 0).sum())
        check(f'dark_{name}_step', np.diff(levels).max(), 2)
        check(f'dark_{name}_tint', max(np.ptp(value) for value in values), 2)
        check(f'dark_{name}_error', max(abs(value - i).max() for i, value in enumerate(values)), 2)
    metrics['failures'] = failures
    if not saved:
        out.mkdir(parents=True, exist_ok=True)
        np.savez_compressed(out / 'pictures.npz', **{k: v.astype(np.uint8) for k, v in pictures.items()})
    (out / 'summary.json').write_text(json.dumps(metrics, indent=2) + '\n')
    print(json.dumps(metrics))
    return bool(failures)


if __name__ == '__main__':
    sys.exit(main(Path(sys.argv[-1]), '--saved' in sys.argv))
