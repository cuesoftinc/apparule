"""Writes an MP4 whose frames sit at the given presentation times (ms).

Run in its own interpreter (`python make_mp4.py out.mp4 '[0, 100, ...]' [audio]`):
PyAV and OpenCV bundle the same FFmpeg libraries and must not share a process.
"""

import fractions
import json
import sys

import av
import numpy as np

out, times = sys.argv[1], json.loads(sys.argv[2])
with_audio = len(sys.argv) > 3 and sys.argv[3] == "audio"
ms = fractions.Fraction(1, 1000)
container = av.open(out, "w", format="mp4")
video = container.add_stream("mpeg4", rate=10)
video.width, video.height, video.pix_fmt, video.time_base = 96, 64, "yuv420p", ms
video.codec_context.time_base = ms
if with_audio:
    sound = container.add_stream("aac", rate=8000)
    sound.layout = "mono"
for i, at in enumerate(times):
    frame = av.VideoFrame.from_ndarray(np.full((64, 96, 3), 40 if i % 2 == 0 else 200, np.uint8), format="rgb24")
    frame.pts, frame.time_base = at, ms
    for packet in video.encode(frame):
        container.mux(packet)
for packet in video.encode():
    container.mux(packet)
if with_audio:
    samples = av.AudioFrame.from_ndarray(np.zeros((1, 1024), np.int16), format="s16", layout="mono")
    samples.sample_rate = 8000
    for packet in sound.encode(samples):
        container.mux(packet)
    for packet in sound.encode():
        container.mux(packet)
container.close()
