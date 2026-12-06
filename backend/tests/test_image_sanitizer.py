"""Tests for streaming image validation, EXIF stripping, and sanitization."""

import io
import pytest
from PIL import Image

from app.ai.image_sanitizer import (
    ImageTooLargeError,
    UnsupportedImageError,
    read_upload_bytes,
    sanitize_image_bytes,
    sanitize_upload_file,
)


class FakeAsyncUpload:
    """Chunked async reader simulating FastAPI UploadFile."""

    def __init__(self, data: bytes) -> None:
        self._data = data
        self._offset = 0
        self.read_calls = 0

    async def read(self, size: int = -1) -> bytes:
        self.read_calls += 1
        if self._offset >= len(self._data):
            return b""
        if size < 0:
            chunk = self._data[self._offset :]
            self._offset = len(self._data)
            return chunk
        chunk = self._data[self._offset : self._offset + size]
        self._offset += len(chunk)
        return chunk


def _encode_image(img: Image.Image, fmt: str, **save_kwargs) -> bytes:
    buf = io.BytesIO()
    img.save(buf, format=fmt, **save_kwargs)
    return buf.getvalue()


@pytest.mark.anyio
async def test_stream_read_aborts_immediately_when_exceeding_max_bytes() -> None:
    payload = b"x" * (200 * 1024)
    upload = FakeAsyncUpload(payload)
    with pytest.raises(ImageTooLargeError):
        await read_upload_bytes(upload, max_bytes=100 * 1024, chunk_size=65_536)
    # 65536 + 65536 > 102400 -> aborts on the 2nd chunk without reading the rest
    assert upload.read_calls == 2


@pytest.mark.anyio
async def test_sanitize_upload_file_preserves_color_for_jpeg_png_webp() -> None:
    img = Image.new("RGB", (64, 48), (200, 80, 30))
    for fmt, expected_mime in (("JPEG", "image/jpeg"), ("PNG", "image/png"), ("WEBP", "image/webp")):
        raw = _encode_image(img, fmt)
        result = await sanitize_upload_file(FakeAsyncUpload(raw), max_bytes=1_000_000)
        assert result.mime_type == expected_mime
        assert result.width == 64
        assert result.height == 48
        assert result.image_rgb.mode == "RGB"
        with Image.open(io.BytesIO(result.sanitized_bytes)) as out_img:
            assert out_img.mode in ("RGB", "RGBA")
            pixel = out_img.convert("RGB").getpixel((10, 10))
            assert pixel[0] > 150 and pixel[2] < 80


def test_sanitize_applies_exif_transpose_and_strips_exif_gps() -> None:
    # Create a 60x30 image with EXIF Orientation=6 (rotate 270 -> 30x60) and GPS IFD
    img = Image.new("RGB", (60, 30), (10, 120, 220))
    exif = Image.Exif()
    exif[0x0112] = 6  # Orientation: Rotate 90 CW
    exif[0x8825] = {1: "N", 2: (33.0, 40.0, 0.0)}  # GPSInfo
    raw = _encode_image(img, "JPEG", exif=exif.tobytes())

    result = sanitize_image_bytes(raw)
    assert (result.width, result.height) == (30, 60)

    with Image.open(io.BytesIO(result.sanitized_bytes)) as clean:
        assert len(clean.getexif()) == 0
        assert "exif" not in clean.info


def test_sanitize_downscales_large_image_and_preserves_rgba_png() -> None:
    img = Image.new("RGBA", (3000, 1500), (50, 180, 90, 128))
    raw = _encode_image(img, "PNG")

    result = sanitize_image_bytes(raw, max_output_edge=1024)
    assert result.mime_type == "image/png"
    assert max(result.width, result.height) == 1024
    assert result.image_rgb.mode == "RGB"
    with Image.open(io.BytesIO(result.sanitized_bytes)) as clean:
        assert clean.mode == "RGBA"


def test_rejects_unsupported_corrupt_and_polyglot_inputs() -> None:
    assert_cases = [
        b"",
        b"%PDF-1.7\n...",
        _encode_image(Image.new("RGB", (16, 16)), "GIF"),
        b"\x89PNG\r\n\x1a\nnot-a-valid-png-body",
        b"\xff\xd8\xff\xe0corrupt-jpeg",
    ]
    for bad_bytes in assert_cases:
        with pytest.raises(UnsupportedImageError):
            sanitize_image_bytes(bad_bytes)


def test_rejects_decompression_bomb_dimensions_and_pixels() -> None:
    img = Image.new("RGB", (300, 300), (10, 20, 30))
    raw = _encode_image(img, "PNG")

    with pytest.raises(ImageTooLargeError):
        sanitize_image_bytes(raw, max_pixels=10_000)

    with pytest.raises(ImageTooLargeError):
        sanitize_image_bytes(raw, max_dimension=200)
