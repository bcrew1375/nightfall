#!/usr/bin/env python3
"""Pixel checks of the native XR renderer's warp shaders, under software GLES.

Builds the shaders exactly as fast_xr_renderer_android.cpp does and draws
decoded-frame fixtures through them, as an external (OES) texture and as the 2D
texture depth sync uses. No headset. The external texture here is RGBA, so a
Quest's own YUV conversion and chroma filtering are not covered.

  /usr/bin/python3 tools/verify.py fidelity
"""
import ast
import ctypes as C
import json
import math
import os
from pathlib import Path
import re
import struct
import sys

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'extensions/nightfall-xr/src/fast_xr_renderer_android.cpp'
TEX_2D, TEX_OES, RGBA, UBYTE, FBO = 0x0DE1, 0x8D65, 0x1908, 0x1401, 0x8D40
RED, GREEN = (255, 0, 0, 255), (0, 255, 0, 255)

os.environ.update(LIBGL_ALWAYS_SOFTWARE='1', EGL_PLATFORM='surfaceless')
egl, gl = C.CDLL('libEGL.so.1'), C.CDLL('libGLESv2.so.2')
P = C.c_void_p
egl.eglGetDisplay.restype, egl.eglGetDisplay.argtypes = P, [P]
egl.eglInitialize.argtypes = [P, P, P]
egl.eglCreateContext.restype, egl.eglCreateContext.argtypes = P, [P] * 4
egl.eglMakeCurrent.argtypes = [P] * 4
egl.eglGetProcAddress.restype = P
gl.glGetString.restype = C.c_char_p


def shader_source(name):
    text = SOURCE.read_text()
    body = text[text.index(f'static const char *{name} ='):]
    parts = []
    for line in body.splitlines()[1:]:
        literal = re.match(r'\s*("(?:[^"\\]|\\.)*")\s*(;?)\s*$', line)
        if literal:
            parts.append(ast.literal_eval(literal[1]))
            if literal[2]:
                break
    key = (ROOT / 'src/shaders/chroma_key.gdshaderinc').read_text()
    return ''.join(parts).replace('// NIGHTFALL_CHROMA_KEY_INCLUDE', key)


def compile_program(fragment, defines):
    version, rest = fragment.split('\n', 1)
    program = gl.glCreateProgram()
    for kind, source in ((0x8B31, shader_source('VERTEX_SRC')), (0x8B30, f'{version}\n{defines}{rest}')):
        shader = gl.glCreateShader(kind)
        gl.glShaderSource(shader, 1, C.byref(C.c_char_p(source.encode())), None)
        gl.glCompileShader(shader)
        ok, log = C.c_int(), C.create_string_buffer(2048)
        gl.glGetShaderiv(shader, 0x8B81, C.byref(ok))
        gl.glGetShaderInfoLog(shader, 2048, None, log)
        if not ok.value:
            raise RuntimeError(log.value.decode())
        gl.glAttachShader(program, shader)
    gl.glBindAttribLocation(program, 0, b'a_position')
    gl.glBindAttribLocation(program, 1, b'a_texcoord')
    gl.glLinkProgram(program)
    ok = C.c_int()
    gl.glGetProgramiv(program, 0x8B82, C.byref(ok))
    if not ok.value:
        raise RuntimeError('link failed')
    return program


def texture(width, height, pixels, unit=0, external=False, srgb=False):
    name = C.c_uint()
    gl.glGenTextures(1, C.byref(name))
    gl.glActiveTexture(0x84C0 + unit)
    gl.glBindTexture(TEX_2D, name)
    gl.glTexImage2D(TEX_2D, 0, 0x8C43 if srgb else 0x8058, width, height, 0, RGBA, UBYTE, pixels)
    target = TEX_2D
    if external:
        # The same pixels behind an EGLImage, as MediaCodec's frames arrive.
        create = C.CFUNCTYPE(P, P, P, C.c_uint, P, P)(egl.eglGetProcAddress(b'eglCreateImageKHR'))
        attach = C.CFUNCTYPE(None, C.c_uint, P)(egl.eglGetProcAddress(b'glEGLImageTargetTexture2DOES'))
        image = create(display, context, 0x30B1, P(name.value), None)
        if not image:
            raise RuntimeError('eglCreateImageKHR failed')
        gl.glGenTextures(1, C.byref(name))
        gl.glBindTexture(TEX_OES, name)
        attach(TEX_OES, image)
        target = TEX_OES
    for param, value in ((0x2801, 0x2601), (0x2800, 0x2601), (0x2802, 0x812F), (0x2803, 0x812F)):
        gl.glTexParameteri(target, param, value)
    return name


def matrix(crop=(0, 0, 1, 1)):
    """crop_tex_matrix() applied to SurfaceTexture's usual vertical flip."""
    x, y, w, h = crop
    return (C.c_float * 16)(w, 0, 0, 0, 0, -h, 0, 0, 0, 0, 1, 0, x, y + h, 0, 1)


def draw(program, size, srgb=False, keep=False, **uniforms):
    """The picture as rows from the top, each a list of (r, g, b, a)."""
    width, height = size
    target, fbo = texture(width, height, None, unit=7, srgb=srgb), C.c_uint()
    gl.glGenFramebuffers(1, C.byref(fbo))
    gl.glBindFramebuffer(FBO, fbo)
    gl.glFramebufferTexture2D(FBO, 0x8CE0, TEX_2D, target, 0)
    gl.glViewport(0, 0, width, height)
    gl.glUseProgram(program)
    values = {'u_texmatrix': matrix(), 'u_screenCrop': (0., 0., 1., 1.), 'u_convergence': .5, 'u_contrast': 1.,
              'u_gamma': 1., 'u_frameWidth': 64., 'u_lowResWidth': 16., 'u_sourceSize': (64., 64.), 'u_shown': (0., 0.), 'u_shrinkWindow': 3., 'u_eyeIndex': 0., 'u_disparity': 0.,
              'u_stereoMode': 0, 'u_depthProcessStage': 0, 'u_crt': (1., 1., 1., 0.),
              'u_texture': 0, 'u_depth': 1, 'u_offsets': 2, 'u_hdrLut': 3, **uniforms}
    for name, value in values.items():
        at = gl.glGetUniformLocation(program, name.encode())
        if name == 'u_texmatrix':
            gl.glUniformMatrix4fv(at, 1, 0, value)
        elif isinstance(value, tuple):
            {2: gl.glUniform2f, 3: gl.glUniform3f, 4: gl.glUniform4f}[len(value)](at, *map(C.c_float, value))
        elif isinstance(value, int):
            gl.glUniform1i(at, value)
        else:
            gl.glUniform1f(at, C.c_float(value))
    vertices = (C.c_float * 16)(-1, -1, 0, 0, 1, -1, 1, 0, -1, 1, 0, 1, 1, 1, 1, 1)
    for index in (0, 1):
        gl.glVertexAttribPointer(index, 2, 0x1406, 0, 16, P(C.addressof(vertices) + 8 * index))
        gl.glEnableVertexAttribArray(index)
    gl.glDrawArrays(5, 0, 4)
    data = (C.c_ubyte * (width * height * 4))()
    gl.glReadPixels(0, 0, width, height, RGBA, UBYTE, data)
    if gl.glGetError():
        raise RuntimeError('GL error')
    gl.glDeleteFramebuffers(1, C.byref(fbo))
    if keep:
        return target
    gl.glDeleteTextures(1, C.byref(target))
    raw = bytes(data)
    rows = [[tuple(raw[(y * width + x) * 4:][:4]) for x in range(width)] for y in range(height)]
    return rows[::-1]  # GL reads from the bottom.


def differs(rows, colour):
    return max(abs(a - b) for row in rows for pixel in row for a, b in zip(pixel[:3], colour[:3]))


def border_error(program, external, eyes):
    """1:1, all twelve numbered border lines of two neighbours must survive."""
    width, height = 320, 180
    def ink(x, y):
        edge = min(x, y, width - 1 - x, height - 1 - y)
        return 255 - 20 * edge if edge < 12 else 0
    # Both neighbours side by side: the left one in red, the right one in green.
    pixels = b''.join(bytes((0 if x >= width else ink(x, y), ink(x - width, y) if x >= width else 0, 0, 255))
                      for y in range(height) for x in range(2 * width))
    source, worst = texture(2 * width, height, pixels, external=external), 0
    for half in (0, 1):
        # u_sourceSize covers both eyes, but only one monitor.
        placed = dict(u_stereoMode=1, u_eyeIndex=float(half), u_sourceSize=(2. * width, float(height))) if eyes else \
            dict(u_texmatrix=matrix((half / 2, 0, .5, 1)), u_sourceSize=(float(width), float(height)))
        # Shown 1:1, averaging must stay out of the way.
        got = draw(program, (width, height), **placed, u_shown=(float(width), float(height)))
        for y in range(height):
            for x in range(width):
                want = (0, ink(x, y)) if half else (ink(x, y), 0)
                worst = max(worst, abs(got[y][x][0] - want[0]), abs(got[y][x][1] - want[1]))
    gl.glDeleteTextures(1, C.byref(source))
    return worst


def shrunk_line_ripple(program, external, shown):
    """How unevenly a thin line shows when a panel samples it with fewer pixels.

    The picture is drawn 1:1, then sampled as the compositor does (linear, with
    the head tilted 1 degree). 0 is an even line; returned in percent."""
    width, height, ratio = 480, 48, 43 / 25
    pixels = b''.join(bytes((0, 0, 0, 255) if y == 24 else (255,) * 4) * width for y in range(height))
    source = texture(width, height, pixels, external=external)
    rows = draw(program, (width, height), u_sourceSize=(float(width), float(height)),
                u_shown=(width / ratio, height / ratio) if shown else (0., 0.))
    gl.glDeleteTextures(1, C.byref(source))
    return line_ripple(rows, ratio)


def line_ripple(rows, ratio):
    """The unevenness of a dark line in `rows` sampled by the panel, in percent."""
    width, height = len(rows[0]), len(rows)
    slope, ink = math.tan(math.radians(1)), []
    for column in range(20, int(width / ratio) - 20):
        x = column * ratio
        darkest = 0
        for row in range(int(height / ratio)):
            y = row * ratio + (x - width / 2) * slope
            if not 1 <= y < height - 2:
                continue
            i, j = int(x), int(y)
            u, v = x - i, y - j
            top = rows[j][i][0] * (1 - u) + rows[j][i + 1][0] * u
            low = rows[j + 1][i][0] * (1 - u) + rows[j + 1][i + 1][0] * u
            darkest = max(darkest, 255 - top * (1 - v) - low * v)
        ink.append(darkest)
    mean = sum(ink) / len(ink)
    return round(100 * math.sqrt(sum((i - mean) ** 2 for i in ink) / len(ink)) / mean)


def shrunk_light(program, external, dark):
    """Light left in thin strokes once averaged, in percent of the source's."""
    size, light = 96, lambda v: (v / 255) ** 2.2
    line, ground = (0, 255) if dark else (255, 0)
    values = [[line if 24 <= x < 72 and 24 <= y < 72 and (x if y < 48 else y) % 4 == 0 else ground
               for x in range(size)] for y in range(size)]
    source = texture(size, size, b''.join(bytes((v, v, v, 255)) for row in values for v in row), external=external)
    rows = draw(program, (size, size), u_sourceSize=(float(size),) * 2, u_shown=(size * 25 / 43,) * 2)
    gl.glDeleteTextures(1, C.byref(source))
    # Of the strokes alone, whichever way round they are drawn.
    sums = [sum(abs(light(v) - light(ground)) for row in r for v in row) for r in
            ([[p[0] for p in row] for row in rows], values)]
    return round(100 * sums[0] / sums[1])


def fast_path_error(slow, fast):
    """The two-pass shrink against sampleSource(), on fine coloured detail."""
    size, shown = 96, 96 / 1.5
    dots = b''.join(bytes(((x * 53 + y * 17) % 7 * 40, 255 if (x // 3 + y // 2) % 3 else 30, (x * y) % 5 * 60, 255))
                    for y in range(size) for x in range(size))
    lobe = lambda x: math.sin(math.pi * x) / (math.pi * x)
    one, two = (lobe(n / 1.5) * lobe(n / 4.5) for n in (1, 2))
    total = 1 + 2 * (one + two)
    weights = (1 / total, one / total, two / total)
    source = texture(size, size, dots)
    want = draw(slow, (size, size), u_sourceSize=(float(size),) * 2, u_shown=(shown, shown))
    gl.glDeleteTextures(1, C.byref(source))
    source = texture(size, size, dots, srgb=True)
    # No texture matrix here: the copy already stands the way the target does.
    got = draw(fast, (size, size), srgb=True, u_weightX=weights, u_weightY=weights)[::-1]
    gl.glDeleteTextures(1, C.byref(source))
    gaps = sorted(abs(a - b) for g, w in zip(got, want) for p, q in zip(g, w) for a, b in zip(p[:3], q[:3]))
    return [gaps[len(gaps) // 2], gaps[int(len(gaps) * .99)]]


def second_screen(copy, shrink):
    """One monitor of a stacked frame, copied and averaged as draw_shrunk() does.

    Thin lines on the lower monitor, red all over its neighbour. Returns the
    line's unevenness once shrunk, without and with averaging, and the most of
    the neighbour's red found anywhere."""
    width, height, ratio = 480, 48, 43 / 25
    pixels = b''.join(bytes(RED if y < height else (0, 0, 0, 255) if y == height + 24 else (0, 255, 255, 255)) * width
                      for y in range(2 * height))
    source = texture(width, 2 * height, pixels, external=True)
    part = draw(copy, (width, height), srgb=False, keep=True, u_texmatrix=matrix((0, .5, 1, .5)))
    gl.glDeleteTextures(1, C.byref(source))
    # The renderer's copy is an sRGB texture holding the encoded colour as it is.
    fbo, raw = C.c_uint(), (C.c_ubyte * (width * height * 4))()
    gl.glGenFramebuffers(1, C.byref(fbo))
    gl.glBindFramebuffer(FBO, fbo)
    gl.glFramebufferTexture2D(FBO, 0x8CE0, TEX_2D, part, 0)
    gl.glReadPixels(0, 0, width, height, RGBA, UBYTE, raw)
    gl.glDeleteFramebuffers(1, C.byref(fbo))
    gl.glDeleteTextures(1, C.byref(part))
    copied = texture(width, height, bytes(raw), srgb=True)
    lobe = lambda x: math.sin(math.pi * x) / (math.pi * x)
    one, two = (lobe(n / ratio) * lobe(n / ratio / 3) for n in (1, 2))
    total, ripple, leak = 1 + 2 * (one + two), [], 0
    for weights in ((1., 0., 0.), (1 / total, one / total, two / total)):
        rows = draw(shrink, (width, height), srgb=True, u_weightX=weights, u_weightY=weights)
        leak = max(leak, max(p[0] for row in rows for p in row))
        ripple.append(line_ripple([[p[1:] for p in row] for row in rows], ratio))
    gl.glDeleteTextures(1, C.byref(copied))
    return ripple, leak


def split_frame(vertical, external):
    """A 64x64 frame, red in its left (or top) half and green in the other."""
    pixels = b''.join(bytes(RED if (y if vertical else x) < 32 else GREEN) for y in range(64) for x in range(64))
    return texture(64, 64, pixels, external=external)


def run():
    global display, context
    display = egl.eglGetDisplay(None)
    if not egl.eglInitialize(display, None, None):
        raise RuntimeError('no EGL display')
    egl.eglBindAPI(0x30A0)
    context = egl.eglCreateContext(display, None, None, (C.c_int * 5)(0x3098, 3, 0x30FB, 1, 0x3038))
    if not context or not egl.eglMakeCurrent(display, None, None, context):
        raise RuntimeError('no surfaceless GLES 3.1 context')
    metrics, failures = {'renderer': gl.glGetString(0x1F01).decode()}, []

    def check(label, error, limit=1):
        metrics[label] = error
        if error > limit:
            failures.append(f'{label}: {error}')

    # Flat depth nearest the viewer: the warp moves every pixel the same way.
    texture(1, 1, bytes((255,) * 4), unit=1)
    texture(1, 1, bytes((128,) * 4), unit=2)
    lut = C.c_uint()
    gl.glGenTextures(1, C.byref(lut))
    gl.glActiveTexture(0x84C3)
    gl.glBindTexture(TEX_2D, lut)
    ramp = struct.pack('768f', *[x / 255 for x in range(256)] * 3)
    gl.glTexImage2D(TEX_2D, 0, 0x822E, 256, 3, 0, 0x1903, 0x1406, ramp)
    for param in (0x2801, 0x2800):
        gl.glTexParameteri(TEX_2D, param, 0x2600)

    picture = '#define NIGHTFALL_PICTURE 1\n'
    for external in (True, False):
        kind = 'oes' if external else '2d'
        base = '' if external else '#define NIGHTFALL_TEXTURE_2D 1\n'
        plain = compile_program(shader_source('FRAGMENT_SRC'), base)
        compile_program(shader_source('FRAGMENT_SRC'), base + picture)
        compile_program(shader_source('FRAGMENT_SRC'), base + picture + '#define NIGHTFALL_CRT 1\n')
        hdr = compile_program(shader_source('HDR_FRAGMENT_SRC'), base)
        if not external:
            gaps = fast_path_error(plain, compile_program(shader_source('SHRINK_FRAGMENT_SRC'), ''))
            metrics['fast_shrink_gap'] = gaps  # median and 99th percentile, of 255
            if gaps[0] > 2 or gaps[1] > 12:
                failures.append(f'two-pass shrink differs from one-pass: {gaps}')
        if external:
            ripple, leak = second_screen(compile_program(shader_source('DELAY_COPY_FRAGMENT_SRC'), ''),
                                         compile_program(shader_source('SHRINK_FRAGMENT_SRC'), ''))
            metrics['second_screen_ripple_pct'] = ripple
            if ripple[1] > 0.6 * ripple[0]:
                failures.append(f'second screen shrunk line: {ripple}%')
            check('second_screen_leak', leak)
        for eyes in (False, True):
            check(f'{kind}_border_{"eyes" if eyes else "crop"}', border_error(plain, external, eyes))
        for name, program in (('sdr', plain), ('hdr', hdr)):
            if name == 'sdr':  # The HDR shader tone-maps, so its light isn't the source's.
                light = [shrunk_light(program, external, dark) for dark in (False, True)]
                metrics[f'stroke_light_pct_{kind}'] = light
                # The outer weights strengthen strokes a little on purpose, and the user
                # preferred 110% in a blind comparison. Averaging encoded colour
                # instead of light, the fault this is here for, scores [36, 167].
                if max(abs(v - 100) for v in light) > 12:
                    failures.append(f'{kind} averaging changed the strokes, light and dark: {light}%')
            before, after = (shrunk_line_ripple(program, external, shown) for shown in (False, True))
            metrics[f'line_ripple_pct_{kind}_{name}'] = [before, after]
            if after > 0.6 * before:
                failures.append(f'{kind}_{name} shrunk line: {before}% -> {after}%')
            label = f'{kind}_{name}'
            seam = 0
            for vertical in (False, True):
                source = split_frame(vertical, external)
                # A solid frame is what each half should look like alone.
                for half, solid in enumerate((RED, GREEN)):
                    crop = (0, half / 2, 1, .5) if vertical else (half / 2, 0, .5, 1)
                    part = dict(u_texmatrix=matrix(crop), u_sourceSize=(64. * crop[2], 64. * crop[3]))
                    flat = texture(1, 1, bytes(solid), external=external)
                    want = draw(program, (1, 1))[0][0]
                    gl.glDeleteTextures(1, C.byref(flat))
                    gl.glActiveTexture(0x84C0)
                    gl.glBindTexture(TEX_OES if external else TEX_2D, source)
                    # Averaging for a shrunk screen must not reach the neighbour either.
                    for mode, eye in ((0, 0.), (1, float(half)), (2, float(half))):
                        if mode and vertical:
                            continue
                        got = draw(program, (80, 80), **(part if mode == 0 else {}), u_stereoMode=mode, u_eyeIndex=eye,
                                   u_shown=(16., 16.))
                        key = f'{label}_shrunk'
                        metrics[key] = max(metrics.get(key, 0), differs(got, want))
                    # Bigger than its source, as a secondary without a bezel is.
                    seam = max(seam, differs(draw(program, (80, 80), **part), want))
                    if vertical:
                        continue
                    for disparity in (0., .1, -.1):
                        stage = 1 if disparity else 0
                        got = draw(program, (80, 80), **part, u_disparity=disparity, u_depthProcessStage=stage)
                        key = f'{label}_crop_warped' if stage else f'{label}_crop'
                        metrics[key] = max(metrics.get(key, 0), differs(got, want))
                        for mode in (1, 2):
                            got = draw(program, (80, 80), u_stereoMode=mode, u_eyeIndex=float(half),
                                       u_disparity=disparity, u_depthProcessStage=stage)
                            key = f'{label}_eyes_{"warped_" if stage else ""}{mode}'
                            metrics[key] = max(metrics.get(key, 0), differs(got, want))
                gl.glDeleteTextures(1, C.byref(source))
            metrics[f'{label}_crop'] = max(seam, metrics[f'{label}_crop'])
            for key in [k for k in metrics if k.startswith(label)]:
                check(key, metrics[key])
    metrics['failures'] = failures
    return metrics


if __name__ == '__main__':
    result = run()
    print('NATIVE ' + json.dumps(result))
    sys.exit(bool(result['failures']))
