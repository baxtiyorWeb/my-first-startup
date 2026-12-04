export const SHORTS_MIN_DURATION_SECONDS = 30;
export const SHORTS_MAX_DURATION_SECONDS = 180;

/**
 * Canonical Shorts classification rule:
 * - 30s <= duration <= 180s (3 min) -> true (appears in both normal feed and Shorts feed)
 * - duration < 30s or > 180s       -> false (remains in regular post feed only)
 * - missing/invalid                 -> false
 */
export function isShortVideoDuration(durationSeconds: number | null | undefined): boolean {
  return (
    typeof durationSeconds === "number" &&
    Number.isFinite(durationSeconds) &&
    durationSeconds >= SHORTS_MIN_DURATION_SECONDS &&
    durationSeconds <= SHORTS_MAX_DURATION_SECONDS
  );
}

/**
 * Extract integer duration in seconds from an MP4/MOV buffer by locating the `mvhd` atom.
 * Supports both version 0 (32-bit) and version 1 (64-bit) `mvhd` boxes.
 */
export function parseMp4DurationSeconds(buffer: Buffer): number | null {
  if (buffer.length < 32) return null;

  const MAX_DEPTH = 16;
  const MAX_BOXES = 10_000;
  let scannedBoxes = 0;

  const scanBox = (start: number, end: number, depth: number): number | null => {
    if (depth > MAX_DEPTH || scannedBoxes >= MAX_BOXES) return null;
    let offset = start;
    while (offset + 8 <= end) {
      if (++scannedBoxes > MAX_BOXES) return null;
      let size = buffer.readUInt32BE(offset);
      const type = buffer.toString("ascii", offset + 4, offset + 8);
      let headerSize = 8;

      if (size === 1) {
        if (offset + 16 > end) break;
        const hi = buffer.readUInt32BE(offset + 8);
        const lo = buffer.readUInt32BE(offset + 12);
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
        const version = buffer.readUInt8(payload);
        if (version === 0) {
          if (payload + 20 > end) return null;
          const timescale = buffer.readUInt32BE(payload + 12);
          const duration = buffer.readUInt32BE(payload + 16);
          if (timescale > 0 && duration > 0) {
            return Math.max(1, Math.round(duration / timescale));
          }
        } else if (version === 1) {
          if (payload + 32 > end) return null;
          const timescale = buffer.readUInt32BE(payload + 20);
          const durHi = buffer.readUInt32BE(payload + 24);
          const durLo = buffer.readUInt32BE(payload + 28);
          const duration = durHi * 0x100000000 + durLo;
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

  return scanBox(0, buffer.length, 0);
}

/**
 * Extract integer duration in seconds from a WebM (EBML/Matroska) buffer
 * by reading TimecodeScale (0x2AD7B1) and Duration (0x4489) inside Segment -> Info.
 */
export function parseWebmDurationSeconds(buffer: Buffer): number | null {
  if (buffer.length < 16) return null;
  // Locate Duration element ID (0x44 0x89) and TimecodeScale (0x2A 0xD7 0xB1)
  let timecodeScaleNs = 1_000_000; // default 1ms in nanoseconds

  for (let i = 0; i < Math.min(buffer.length - 8, 65536); i++) {
    if (buffer[i] === 0x2a && buffer[i + 1] === 0xd7 && buffer[i + 2] === 0xb1) {
      const sizeByte = buffer[i + 3];
      const len = sizeByte & 0x7f;
      if (len >= 1 && len <= 4 && i + 4 + len <= buffer.length) {
        let val = 0;
        for (let b = 0; b < len; b++) {
          val = (val << 8) | buffer[i + 4 + b];
        }
        if (val > 0) timecodeScaleNs = val;
      }
    }
    if (buffer[i] === 0x44 && buffer[i + 1] === 0x89) {
      const sizeByte = buffer[i + 2];
      const len = sizeByte & 0x7f;
      if (len === 4 && i + 7 <= buffer.length) {
        const raw = buffer.readFloatBE(i + 3);
        if (Number.isFinite(raw) && raw > 0) {
          return Math.max(1, Math.round((raw * timecodeScaleNs) / 1_000_000_000));
        }
      } else if (len === 8 && i + 11 <= buffer.length) {
        const raw = buffer.readDoubleBE(i + 3);
        if (Number.isFinite(raw) && raw > 0) {
          return Math.max(1, Math.round((raw * timecodeScaleNs) / 1_000_000_000));
        }
      }
    }
  }
  return null;
}

export function extractVideoDurationSeconds(buffer: Buffer, mimeType: string): number | null {
  const normalized = mimeType.toLowerCase();
  if (normalized === "video/mp4" || normalized === "video/quicktime") {
    return parseMp4DurationSeconds(buffer);
  }
  if (normalized === "video/webm") {
    return parseWebmDurationSeconds(buffer);
  }
  return null;
}

const UUID_PATTERN = /[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/;

export function extractBunnyVideoIdFromUrl(videoUrl: string | null | undefined): {
  videoId: string | null;
  libraryId: string | null;
} {
  if (!videoUrl) return { videoId: null, libraryId: null };
  try {
    const parsed = new URL(videoUrl);
    const lib = parsed.searchParams.get("lib")?.trim() || null;
    const match = parsed.pathname.match(UUID_PATTERN);
    if (match) {
      return { videoId: match[0], libraryId: lib };
    }
  } catch {
    // Ignore non-URL strings
  }
  return { videoId: null, libraryId: null };
}

/**
 * Resolves exact video duration in seconds from Bunny Stream API (`length`),
 * falling back to summing `#EXTINF:` segments in the Bunny HLS variant manifest.
 */
export async function fetchBunnyVideoDurationSeconds(
  videoUrl: string | null | undefined,
  explicitBunnyVideoId?: string | null
): Promise<number | null> {
  const extracted = extractBunnyVideoIdFromUrl(videoUrl);
  const videoId = explicitBunnyVideoId?.trim() || extracted.videoId;
  const libraryId =
    extracted.libraryId || (process.env.BUNNY_VIDEO_LIBRARY_ID || "").trim();
  const apiKey = (process.env.BUNNY_VIDEO_API_KEY || "").trim();

  if (videoId && libraryId && apiKey && apiKey !== "[SENSITIVE]") {
    try {
      const infoRes = await fetch(
        `https://video.bunnycdn.com/library/${encodeURIComponent(libraryId)}/videos/${encodeURIComponent(videoId)}`,
        {
          headers: { AccessKey: apiKey, Accept: "application/json" },
          signal: AbortSignal.timeout(5_000),
        }
      );
      if (infoRes.ok) {
        const info = (await infoRes.json().catch(() => ({}))) as { length?: number };
        if (typeof info.length === "number" && Number.isFinite(info.length) && info.length > 0) {
          return Math.max(1, Math.round(info.length));
        }
      }
    } catch {
      // Fall back to HLS manifest probe below
    }
  }

  if (!videoUrl || !videoUrl.includes(".m3u8")) return null;
  try {
    const parsed = new URL(videoUrl);
    if (!parsed.hostname.endsWith(".b-cdn.net")) return null;
    const siteUrl = (process.env.NEXT_PUBLIC_SITE_URL || "https://www.geters.uz").trim();
    const masterRes = await fetch(parsed.toString(), {
      headers: { Referer: `${siteUrl.replace(/\/$/, "")}/` },
      signal: AbortSignal.timeout(5_000),
    });
    if (!masterRes.ok) return null;
    const masterText = await masterRes.text();
    const variantLine = masterText
      .split(/\r?\n/)
      .map((l) => l.trim())
      .find((l) => l && !l.startsWith("#") && l.includes(".m3u8"));
    const targetText = variantLine
      ? await (async () => {
          const variantUrl = new URL(variantLine, parsed.toString()).toString();
          const vRes = await fetch(variantUrl, {
            headers: { Referer: `${siteUrl.replace(/\/$/, "")}/` },
            signal: AbortSignal.timeout(5_000),
          });
          return vRes.ok ? vRes.text() : "";
        })()
      : masterText;

    let total = 0;
    for (const line of targetText.split(/\r?\n/)) {
      const m = /^#EXTINF:([\d.]+)/.exec(line.trim());
      if (m) total += Number(m[1]);
    }
    if (Number.isFinite(total) && total > 0) {
      return Math.max(1, Math.round(total));
    }
  } catch {
    // Non-blocking fallback
  }

  return null;
}
