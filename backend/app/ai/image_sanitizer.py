"""Image upload streaming, validation, EXIF stripping, and safe re-encoding."""

from dataclasses import dataclass
import hashlib
import io
from typing import Protocol
import warnings

from PIL import Image, ImageOps, UnidentifiedImageError

CHUNK_SIZE_BYTES = 65_536
DEFAULT_MAX_IMAGE_BYTES = 5_242_880
MAX_IMAGE_PIXELS = 25_000_000
MAX_IMAGE_DIMENSION = 8_192
MAX_OUTPUT_EDGE = 2_048

FORMAT_TO_MIME: dict[str, str] = {
    "JPEG": "image/jpeg",
    "PNG": "image/png",
    "WEBP": "image/webp",
}


class ImageValidationError(ValueError):
    """Base error for rejected image uploads."""


class ImageTooLargeError(ImageValidationError):
    """Raised when an upload exceeds byte, pixel, or dimension limits."""


class UnsupportedImageError(ImageValidationError):
    """Raised when an upload is empty, corrupt, polyglot, or an unsupported format."""


class AsyncChunkReader(Protocol):
    """Minimal async reader protocol compatible with FastAPI UploadFile."""

    async def read(self, size: int = -1) -> bytes: ...


@dataclass(frozen=True, slots=True)
class SanitizedImage:
    """Validated, EXIF-stripped, re-encoded image ready for hashing and AI vision."""

    raw_bytes: bytes
    sanitized_bytes: bytes
    mime_type: str
    width: int
    height: int
    original_sha256: str
    image_rgb: Image.Image


def _detect_magic_format(data: bytes) -> str | None:
    """Identify JPEG, PNG, or WebP from leading magic bytes."""
    if data.startswith(b"\xff\xd8\xff"):
        return "JPEG"
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return "PNG"
    if len(data) >= 12 and data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "WEBP"
    return None


def _to_rgb_image(img: Image.Image) -> Image.Image:
    """Convert an image to RGB, compositing alpha onto white if present."""
    if img.mode == "RGB":
        return img.copy()
    if img.mode in ("RGBA", "LA") or (img.mode == "P" and "transparency" in img.info):
        rgba = img.convert("RGBA")
        background = Image.new("RGB", rgba.size, (255, 255, 255))
        background.paste(rgba, mask=rgba.getchannel("A"))
        return background
    return img.convert("RGB")


def _normalize_output_mode(img: Image.Image, fmt: str) -> Image.Image:
    """Normalize color mode for safe re-encoding without converting color to grayscale."""
    if fmt == "PNG":
        if img.mode in ("RGBA", "LA") or (img.mode == "P" and "transparency" in img.info):
            return img.convert("RGBA")
        return _to_rgb_image(img)
    return _to_rgb_image(img)


def _downscale_if_needed(img: Image.Image, max_edge: int) -> Image.Image:
    """Downscale image proportionally if either dimension exceeds max_edge."""
    width, height = img.size
    if max(width, height) <= max_edge:
        return img
    resized = img.copy()
    resized.thumbnail((max_edge, max_edge), Image.Resampling.LANCZOS)
    return resized


async def read_upload_bytes(
    upload: AsyncChunkReader,
    *,
    max_bytes: int = DEFAULT_MAX_IMAGE_BYTES,
    chunk_size: int = CHUNK_SIZE_BYTES,
) -> bytes:
    """Stream-read an async upload in fixed chunks, aborting immediately above max_bytes."""
    if max_bytes <= 0:
        raise ValueError("max_bytes must be positive")
    if chunk_size <= 0:
        raise ValueError("chunk_size must be positive")

    buffer = bytearray()
    while True:
        chunk = await upload.read(chunk_size)
        if not chunk:
            break
        if len(buffer) + len(chunk) > max_bytes:
            raise ImageTooLargeError(
                f"Uploaded image exceeds maximum allowed size of {max_bytes} bytes"
            )
        buffer.extend(chunk)
    return bytes(buffer)


def _decode_validated_image(
    raw_bytes: bytes,
    *,
    max_bytes: int,
    max_pixels: int,
    max_dimension: int,
) -> tuple[str, Image.Image]:
    """Validate magic bytes, dimensions, decompression limits, and EXIF-transpose."""
    if not raw_bytes:
        raise UnsupportedImageError("Image file is empty")
    if len(raw_bytes) > max_bytes:
        raise ImageTooLargeError(
            f"Uploaded image exceeds maximum allowed size of {max_bytes} bytes"
        )

    magic_format = _detect_magic_format(raw_bytes)
    if magic_format is None:
        raise UnsupportedImageError("Unsupported image format; only JPEG, PNG, and WebP are allowed")

    previous_max_pixels = Image.MAX_IMAGE_PIXELS
    Image.MAX_IMAGE_PIXELS = max_pixels
    try:
        with warnings.catch_warnings():
            warnings.simplefilter("error", Image.DecompressionBombWarning)
            try:
                with Image.open(io.BytesIO(raw_bytes)) as probe:
                    if probe.format != magic_format:
                        raise UnsupportedImageError(
                            "Image header does not match file signature"
                        )
                    width, height = probe.size
                    if width <= 0 or height <= 0:
                        raise UnsupportedImageError("Image has invalid dimensions")
                    if width > max_dimension or height > max_dimension:
                        raise ImageTooLargeError(
                            f"Image dimensions {width}x{height} exceed max {max_dimension}px"
                        )
                    if width * height > max_pixels:
                        raise ImageTooLargeError(
                            f"Image pixel count {width * height} exceeds max {max_pixels}"
                        )
                    probe.verify()

                with Image.open(io.BytesIO(raw_bytes)) as decoded:
                    if decoded.format != magic_format:
                        raise UnsupportedImageError(
                            "Image format mismatch during decode"
                        )
                    decoded.load()
                    transposed = ImageOps.exif_transpose(decoded)
            except (Image.DecompressionBombError, Image.DecompressionBombWarning) as exc:
                raise ImageTooLargeError("Image exceeds decompression bomb pixel limits") from exc
            except (UnidentifiedImageError, OSError, SyntaxError, ValueError) as exc:
                if isinstance(exc, ImageValidationError):
                    raise
                raise UnsupportedImageError("Corrupt or unreadable image file") from exc
    finally:
        Image.MAX_IMAGE_PIXELS = previous_max_pixels

    return magic_format, transposed


def sanitize_image_bytes(
    raw_bytes: bytes,
    *,
    max_bytes: int = DEFAULT_MAX_IMAGE_BYTES,
    max_pixels: int = MAX_IMAGE_PIXELS,
    max_dimension: int = MAX_IMAGE_DIMENSION,
    max_output_edge: int = MAX_OUTPUT_EDGE,
) -> SanitizedImage:
    """Validate, EXIF-transpose, strip metadata, and re-encode JPEG/PNG/WebP bytes."""
    magic_format, transposed = _decode_validated_image(
        raw_bytes,
        max_bytes=max_bytes,
        max_pixels=max_pixels,
        max_dimension=max_dimension,
    )

    normalized = _normalize_output_mode(transposed, magic_format)
    resized = _downscale_if_needed(normalized, max_output_edge)
    resized.info.clear()

    output = io.BytesIO()
    if magic_format == "JPEG":
        resized.save(output, format="JPEG", quality=90, optimize=True)
    elif magic_format == "WEBP":
        resized.save(output, format="WEBP", quality=90)
    else:
        resized.save(output, format="PNG", optimize=True)

    sanitized_bytes = output.getvalue()
    image_rgb = _to_rgb_image(resized)
    out_width, out_height = resized.size
    original_sha256 = hashlib.sha256(raw_bytes).hexdigest()

    return SanitizedImage(
        raw_bytes=raw_bytes,
        sanitized_bytes=sanitized_bytes,
        mime_type=FORMAT_TO_MIME[magic_format],
        width=out_width,
        height=out_height,
        original_sha256=original_sha256,
        image_rgb=image_rgb,
    )


def sanitize_avatar_bytes(
    raw_bytes: bytes,
    *,
    max_bytes: int = DEFAULT_MAX_IMAGE_BYTES,
    max_pixels: int = MAX_IMAGE_PIXELS,
    max_dimension: int = MAX_IMAGE_DIMENSION,
) -> SanitizedImage:
    """Validate, EXIF-strip, and square-crop (512x512) a user avatar into JPEG or PNG."""
    magic_format, transposed = _decode_validated_image(
        raw_bytes,
        max_bytes=max_bytes,
        max_pixels=max_pixels,
        max_dimension=max_dimension,
    )
    out_format = "PNG" if magic_format == "PNG" else "JPEG"
    normalized = _normalize_output_mode(transposed, out_format)
    fitted = ImageOps.fit(normalized, (512, 512), method=Image.Resampling.LANCZOS)
    fitted.info.clear()

    output = io.BytesIO()
    if out_format == "PNG":
        fitted.save(output, format="PNG", optimize=True)
    else:
        fitted.save(output, format="JPEG", quality=90, optimize=True)

    sanitized_bytes = output.getvalue()
    image_rgb = _to_rgb_image(fitted)
    original_sha256 = hashlib.sha256(raw_bytes).hexdigest()

    return SanitizedImage(
        raw_bytes=raw_bytes,
        sanitized_bytes=sanitized_bytes,
        mime_type=FORMAT_TO_MIME[out_format],
        width=512,
        height=512,
        original_sha256=original_sha256,
        image_rgb=image_rgb,
    )


async def sanitize_upload_file(
    upload: AsyncChunkReader,
    *,
    max_bytes: int = DEFAULT_MAX_IMAGE_BYTES,
    max_pixels: int = MAX_IMAGE_PIXELS,
    max_dimension: int = MAX_IMAGE_DIMENSION,
    max_output_edge: int = MAX_OUTPUT_EDGE,
) -> SanitizedImage:
    """Stream-read an uploaded file and return a sanitized image."""
    raw_bytes = await read_upload_bytes(upload, max_bytes=max_bytes)
    return sanitize_image_bytes(
        raw_bytes,
        max_bytes=max_bytes,
        max_pixels=max_pixels,
        max_dimension=max_dimension,
        max_output_edge=max_output_edge,
    )
