export const SHORTS_MIN_DURATION_SECONDS = 30;
export const SHORTS_MAX_DURATION_SECONDS = 180;
export const ACCEPTED_VIDEO_ACCEPT = "video/mp4,video/webm,video/quicktime,.mp4,.mov,.webm,.m4v";

const ACCEPTED_VIDEO_MIMES = new Set([
  "video/mp4",
  "video/webm",
  "video/quicktime",
  "video/x-m4v",
]);
const ACCEPTED_VIDEO_EXT_REGEX = /\.(mp4|mov|webm|m4v)$/i;

/**
 * Mirrors canonical backend Shorts classification:
 * 30s..180s (inclusive) -> true (Shorts + Post feed),
 * < 30s or > 180s       -> false (Regular Post only).
 */
export function isShortVideoDuration(durationSeconds: number | null | undefined): boolean {
  return (
    typeof durationSeconds === "number" &&
    Number.isFinite(durationSeconds) &&
    durationSeconds >= SHORTS_MIN_DURATION_SECONDS &&
    durationSeconds <= SHORTS_MAX_DURATION_SECONDS
  );
}

export function isSupportedVideoFile(file: File): boolean {
  const mime = (file.type || "").toLowerCase();
  if (ACCEPTED_VIDEO_MIMES.has(mime)) return true;
  if (!mime || mime === "application/octet-stream") {
    return ACCEPTED_VIDEO_EXT_REGEX.test(file.name || "");
  }
  return false;
}

export function formatVideoDuration(durationSeconds: number | null | undefined): string {
  if (typeof durationSeconds !== "number" || !Number.isFinite(durationSeconds) || durationSeconds <= 0) {
    return "0:00";
  }
  const total = Math.round(durationSeconds);
  const mins = Math.floor(total / 60);
  const secs = total % 60;
  return `${mins}:${secs.toString().padStart(2, "0")}`;
}

function scanMp4BufferDuration(view: DataView): number | null {
  const MAX_DEPTH = 12;
  let scannedBoxes = 0;

  const scanBox = (start: number, end: number, depth: number): number | null => {
    if (depth > MAX_DEPTH || scannedBoxes >= 4000) return null;
    let offset = start;
    while (offset + 8 <= end) {
      if (++scannedBoxes > 4000) return null;
      let size = view.getUint32(offset, false);
      const type = String.fromCharCode(
        view.getUint8(offset + 4),
        view.getUint8(offset + 5),
        view.getUint8(offset + 6),
        view.getUint8(offset + 7)
      );
      let headerSize = 8;

      if (size === 1) {
        if (offset + 16 > end) break;
        const hi = view.getUint32(offset + 8, false);
        const lo = view.getUint32(offset + 12, false);
        size = hi * 0x100000000 + lo;
        headerSize = 16;
      } else if (size === 0) {
        size = end - offset;
      }

      if (size < headerSize || offset + size > end) break;

      if (type === "moov" || type === "trak" || type === "mdia") {
        const nested = scanBox(offset + headerSize, offset + size, depth + 1);
        if (nested !== null) return nested;
      } else if (type === "mvhd") {
        const payload = offset + headerSize;
        if (payload + 20 > offset + size) return null;
        const version = view.getUint8(payload);
        if (version === 0 && payload + 20 <= end) {
          const timescale = view.getUint32(payload + 12, false);
          const duration = view.getUint32(payload + 16, false);
          if (timescale > 0 && duration > 0) {
            return Math.max(1, Math.round(duration / timescale));
          }
        } else if (version === 1 && payload + 32 <= end) {
          const timescale = view.getUint32(payload + 20, false);
          const hi = view.getUint32(payload + 24, false);
          const lo = view.getUint32(payload + 28, false);
          const duration = hi * 0x100000000 + lo;
          if (timescale > 0 && duration > 0) {
            return Math.max(1, Math.round(duration / timescale));
          }
        }
        return null;
      }
      offset += size;
    }
    return null;
  };

  return scanBox(0, view.byteLength, 0);
}

async function probeMp4ContainerDuration(file: File): Promise<number | null> {
  try {
    const SLICE_BYTES = 2 * 1024 * 1024;
    const headBuf = await file.slice(0, Math.min(file.size, SLICE_BYTES)).arrayBuffer();
    const headDuration = scanMp4BufferDuration(new DataView(headBuf));
    if (headDuration && headDuration > 0) return headDuration;

    if (file.size > SLICE_BYTES) {
      const tailStart = Math.max(0, file.size - SLICE_BYTES);
      const tailBuf = await file.slice(tailStart, file.size).arrayBuffer();
      const tailDuration = scanMp4BufferDuration(new DataView(tailBuf));
      if (tailDuration && tailDuration > 0) return tailDuration;
    }
  } catch {
    // Ignore non-MP4 files
  }
  return null;
}

/**
 * Extracts integer duration in seconds from a local File using an in-memory
 * HTML5 `<video preload="metadata">` element, falling back to binary MP4 `mvhd`
 * inspection so unsupported browser codecs still report accurate durations.
 */
export async function probeLocalVideoDuration(file: File): Promise<number | null> {
  if (typeof document === "undefined" || typeof URL === "undefined") {
    return probeMp4ContainerDuration(file);
  }

  const html5Duration = await new Promise<number | null>((resolve) => {
    const objectUrl = URL.createObjectURL(file);
    const video = document.createElement("video");
    video.preload = "metadata";
    video.muted = true;

    let settled = false;
    const cleanup = () => {
      video.onloadedmetadata = null;
      video.onerror = null;
      video.removeAttribute("src");
      try {
        video.load();
      } catch {
        // Ignore cleanup errors
      }
      URL.revokeObjectURL(objectUrl);
    };

    const finish = (seconds: number | null) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      cleanup();
      resolve(seconds);
    };

    const timer = setTimeout(() => finish(null), 6000);

    video.onloadedmetadata = () => {
      const dur = video.duration;
      if (Number.isFinite(dur) && dur > 0) {
        finish(Math.max(1, Math.round(dur)));
      } else {
        finish(null);
      }
    };

    video.onerror = () => finish(null);
    video.src = objectUrl;
  });

  if (html5Duration && html5Duration > 0) {
    return html5Duration;
  }

  return probeMp4ContainerDuration(file);
}
