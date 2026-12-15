"""One still from a live output: ffmpeg reads the playlist and writes the newest picture it can decode as a JPEG."""

import asyncio


class FrameGrabber:
    def __init__(self, source: str, ffmpeg: str = "ffmpeg", timeout: float = 15.0):
        self._source, self._ffmpeg, self._timeout = source, ffmpeg, timeout

    async def grab(self) -> bytes | None:
        """The frame, or None when the output has none to give (no ingest, a playlist not yet written, ffmpeg failing)."""
        proc = await asyncio.create_subprocess_exec(
            self._ffmpeg,
            "-v",
            "error",
            "-i",
            self._source,
            "-frames:v",
            "1",
            "-q:v",
            "3",
            "-f",
            "image2pipe",
            "-vcodec",
            "mjpeg",
            "-",
            stdin=asyncio.subprocess.DEVNULL,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.DEVNULL,
        )
        try:
            out, _ = await asyncio.wait_for(proc.communicate(), self._timeout)
        except TimeoutError:
            proc.kill()
            await proc.wait()
            return None
        return out if proc.returncode == 0 and out else None
