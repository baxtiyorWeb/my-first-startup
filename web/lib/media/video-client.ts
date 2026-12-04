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

/**
 * Extracts integer duration in seconds from a local File using an in-memory
 * HTML5 `<video preload="metadata">` element without uploading first.
 */
export function probeLocalVideoDuration(file: File): Promise<number | null> {
  if (typeof document === "undefined" || typeof URL === "undefined") {
    return Promise.resolve(null);
  }

  return new Promise((resolve) => {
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
}
