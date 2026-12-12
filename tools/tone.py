"""Create a short stereo identification signal with a quiet gap between channels."""
import io
import math
from pathlib import Path
import struct
import sys
import wave


def generate(rate):
    """Return a 16-bit WAV with a -26 dBFS 440 Hz pulse in each channel."""
    pcm = bytearray(2 * rate * 4)
    duration = rate * 4 // 5
    for i in range(duration):
        gain = min(1, i / (rate * .025), (duration - 1 - i) / (rate * .025))
        value = round(1600 * gain * math.sin(2 * math.pi * 440 * i / rate))
        struct.pack_into("<h", pcm, i * 4, value)
        struct.pack_into("<h", pcm, (rate + i) * 4 + 2, value)
    output = io.BytesIO()
    with wave.open(output, "wb") as wav:
        wav.setparams((2, 2, rate, 0, "NONE", "not compressed"))
        wav.writeframes(pcm)
    return output.getvalue()


if __name__ == "__main__":
    for rate in (44100, 48000):
        (Path(sys.argv[1]) / f"check-{rate}.wav").write_bytes(generate(rate))
