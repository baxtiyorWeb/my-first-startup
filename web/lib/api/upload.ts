import { ApiError } from "./client";

export const STANDARD_MAX_UPLOAD_BYTES = 60 * 1024 * 1024; // 60 MB
const DIRECT_PROXY_SAFE_CAP_BYTES = 3.5 * 1024 * 1024; // Safest ceiling below Vercel 4.5MB limit
const TUS_CHUNK_SIZE_BYTES = 5 * 1024 * 1024; // 5 MB chunks for resilient Direct TUS uploads

export interface UploadPolicy {
  tier: "unlimited" | "standard";
  isUnlimited: boolean;
  maxFileSizeBytes: number | null;
  maxFileSizeLabel: string;
  directVideoThresholdBytes: number;
  supportsDirectVideoUpload: boolean;
}

export interface UploadResult {
  url: string;
  path: string;
  fileName: string;
  size: number;
  mimeType: string;
  mediaType?: string;
  durationSeconds?: number | null;
  isShort?: boolean;
  thumbnailUrl?: string;
}

export interface UploadFileOptions {
  onProgress?: (percent: number) => void;
  durationSeconds?: number;
}

const DEFAULT_POLICY: UploadPolicy = {
  tier: "standard",
  isUnlimited: false,
  maxFileSizeBytes: STANDARD_MAX_UPLOAD_BYTES,
  maxFileSizeLabel: "60 MB",
  directVideoThresholdBytes: 2 * 1024 * 1024,
  supportsDirectVideoUpload: false,
};

let cachedPolicy: UploadPolicy | null = null;
let cachedPolicyAt = 0;
let inFlightPolicy: Promise<UploadPolicy> | null = null;

export function clearUploadPolicyCache(): void {
  cachedPolicy = null;
  cachedPolicyAt = 0;
  inFlightPolicy = null;
}

export async function getUploadPolicy(forceRefresh = false): Promise<UploadPolicy> {
  const now = Date.now();
  if (!forceRefresh && cachedPolicy && now - cachedPolicyAt < 60_000) {
    return cachedPolicy;
  }
  if (!forceRefresh && inFlightPolicy) {
    return inFlightPolicy;
  }

  inFlightPolicy = (async () => {
    try {
      const res = await fetch("/api/upload/policy", {
        method: "GET",
        credentials: "include",
        cache: "no-store",
      });
      const json = await res.json().catch(() => null);
      if (res.ok && json?.success && json?.data) {
        const policy = json.data as UploadPolicy;
        cachedPolicy = policy;
        cachedPolicyAt = Date.now();
        return policy;
      }
    } catch {
      // Fall back to standard 60MB policy if offline or unauthenticated.
    }
    return DEFAULT_POLICY;
  })().finally(() => {
    inFlightPolicy = null;
  });

  return inFlightPolicy;
}

export function validateFileAgainstPolicy(file: File, policy: UploadPolicy): void {
  if (file.size <= 0) {
    throw new ApiError("Yuklanayotgan fayl bo‘sh", "BAD_REQUEST", 400);
  }
  if (policy.isUnlimited) return;

  const cap = policy.maxFileSizeBytes ?? STANDARD_MAX_UPLOAD_BYTES;
  if (file.size > cap) {
    throw new ApiError(
      `Fayl hajmi ${policy.maxFileSizeLabel} dan oshmasligi kerak`,
      "PAYLOAD_TOO_LARGE",
      413
    );
  }
}

export function formatBytes(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes <= 0) return "0 B";
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  if (bytes < 1024 * 1024 * 1024) return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
  return `${(bytes / (1024 * 1024 * 1024)).toFixed(2)} GB`;
}

export async function validateSelectedFile(file: File): Promise<UploadPolicy> {
  const policy = await getUploadPolicy();
  validateFileAgainstPolicy(file, policy);
  return policy;
}

/**
 * Extracts Bunny Stream iframe embed URL from stored HLS playlist URLs (`.../playlist.m3u8?lib=...`)
 * so Web renders an adaptive Bunny Stream player while Mobile ExoPlayer plays the HLS URL natively.
 */
export function resolveBunnyEmbedUrl(videoUrl?: string | null): string | null {
  if (!videoUrl) return null;
  if (videoUrl.includes("iframe.mediadelivery.net/embed/")) {
    return videoUrl;
  }
  try {
    const parsed = new URL(videoUrl);
    const lib = parsed.searchParams.get("lib")?.trim();
    const match = parsed.pathname.match(/\/([0-9a-fA-F-]{16,})\/playlist\.m3u8$/);
    if (lib && match?.[1]) {
      return `https://iframe.mediadelivery.net/embed/${encodeURIComponent(lib)}/${encodeURIComponent(match[1])}`;
    }
  } catch {
    // Not a full URL
  }
  return null;
}

function encodeBase64Utf8(value: string): string {
  const bytes = new TextEncoder().encode(value);
  let binary = "";
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary);
}

interface PresignTusResponse {
  strategy: "bunny_tus" | "proxy";
  tusEndpoint?: string;
  headers?: {
    AuthorizationSignature: string;
    AuthorizationExpire: string;
    VideoId: string;
    LibraryId: string;
  };
  videoId?: string;
  folder?: string;
  presignError?: string;
}

function resolveVideoMimeType(file: File): string {
  const raw = (file.type || "").toLowerCase();
  if (raw === "video/x-m4v") return "video/mp4";
  if (raw === "video/mp4" || raw === "video/quicktime" || raw === "video/webm") {
    return raw;
  }
  const name = (file.name || "").toLowerCase();
  if (name.endsWith(".mov")) return "video/quicktime";
  if (name.endsWith(".webm")) return "video/webm";
  if (name.endsWith(".mp4") || name.endsWith(".m4v")) return "video/mp4";
  return raw;
}

function buildProxyUploadError(status: number, json: any): ApiError {
  const serverMessage = json?.error?.message;
  if (status === 413 && !serverMessage) {
    return new ApiError(
      "Server proksisi 4.5 MB dan katta faylni qabul qilmadi (HTTP 413). Direct Bunny Stream sozlamalarini (BUNNY_VIDEO_*) tekshiring.",
      "PAYLOAD_TOO_LARGE",
      413
    );
  }
  return new ApiError(
    serverMessage || "Faylni yuklashda xatolik yuz berdi",
    json?.error?.code || "UPLOAD_FAILED",
    status || 500,
    json?.error?.details
  );
}

async function uploadChunkWithRetry(
  url: string,
  headers: Record<string, string>,
  chunk: Blob,
  offset: number,
  maxRetries = 3
): Promise<number> {
  let lastError: Error | null = null;
  for (let attempt = 1; attempt <= maxRetries; attempt++) {
    try {
      const res = await fetch(url, {
        method: "PATCH",
        headers: {
          ...headers,
          "Tus-Resumable": "1.0.0",
          "Upload-Offset": String(offset),
          "Content-Type": "application/offset+octet-stream",
        },
        body: chunk,
      });

      if (res.ok || res.status === 204) {
        const nextOffsetHeader = res.headers.get("Upload-Offset");
        return nextOffsetHeader ? Number(nextOffsetHeader) : offset + chunk.size;
      }

      if (res.status === 409) {
        // Re-sync offset from server if a previous attempt partially succeeded.
        const headRes = await fetch(url, {
          method: "HEAD",
          headers: { ...headers, "Tus-Resumable": "1.0.0" },
        });
        const serverOffset = Number(headRes.headers.get("Upload-Offset"));
        if (Number.isFinite(serverOffset)) {
          return serverOffset;
        }
      }

      lastError = new Error(`TUS PATCH HTTP ${res.status}`);
    } catch (err) {
      lastError = err instanceof Error ? err : new Error("Tarmoq xatosi");
    }

    if (attempt < maxRetries) {
      await new Promise((r) => setTimeout(r, 400 * attempt));
    }
  }
  throw lastError || new Error("Fayl bo‘lagini yuklab bo‘lmadi");
}

async function uploadViaDirectBunnyTus(
  file: File,
  folder: string,
  presign: PresignTusResponse,
  options?: UploadFileOptions
): Promise<UploadResult> {
  const tusEndpoint = presign.tusEndpoint!;
  const tusHeaders = presign.headers!;
  const videoId = presign.videoId!;

  const metadata = [
    `filename ${encodeBase64Utf8(file.name || "video.mp4")}`,
    `filetype ${encodeBase64Utf8(file.type || "video/mp4")}`,
  ].join(",");

  const createRes = await fetch(tusEndpoint, {
    method: "POST",
    headers: {
      ...tusHeaders,
      "Tus-Resumable": "1.0.0",
      "Upload-Length": String(file.size),
      "Upload-Metadata": metadata,
    },
  });

  if (!createRes.ok) {
    throw new Error(`TUS sessiyasi ochilmadi (HTTP ${createRes.status})`);
  }

  const locationHeader = createRes.headers.get("Location");
  const uploadUrl = locationHeader
    ? new URL(locationHeader, tusEndpoint).toString()
    : tusEndpoint;

  let offset = Number(createRes.headers.get("Upload-Offset") || "0");
  if (!Number.isFinite(offset) || offset < 0) offset = 0;

  while (offset < file.size) {
    const end = Math.min(offset + TUS_CHUNK_SIZE_BYTES, file.size);
    const chunk = file.slice(offset, end);
    const nextOffset = await uploadChunkWithRetry(
      uploadUrl,
      tusHeaders,
      chunk,
      offset
    );
    offset = nextOffset > offset ? nextOffset : end;
    const pct = Math.min(98, Math.round((offset / file.size) * 98));
    options?.onProgress?.(pct);
  }

  const completeRes = await fetch("/api/upload/complete", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    credentials: "include",
    body: JSON.stringify({
      videoId,
      fileName: file.name || "video.mp4",
      mimeType: file.type || "video/mp4",
      fileSizeBytes: file.size,
      folder: presign.folder || folder,
      durationSeconds: options?.durationSeconds,
    }),
  });

  const json = await completeRes.json().catch(() => null);
  if (!completeRes.ok || !json?.success) {
    throw new ApiError(
      json?.error?.message || "Videoni yakunlashda xatolik yuz berdi",
      json?.error?.code || "UPLOAD_COMPLETE_FAILED",
      completeRes.status
    );
  }

  options?.onProgress?.(100);
  return json.data as UploadResult;
}

function uploadViaProxyXhr(
  file: File,
  folder: string,
  options?: UploadFileOptions
): Promise<UploadResult> {
  return new Promise((resolve, reject) => {
    const formData = new FormData();
    formData.append("file", file);
    formData.append("folder", folder);
    if (options?.durationSeconds && options.durationSeconds > 0) {
      formData.append("durationSeconds", String(Math.round(options.durationSeconds)));
    }

    const xhr = new XMLHttpRequest();
    xhr.open("POST", "/api/upload");
    xhr.withCredentials = true;
    xhr.responseType = "json";

    xhr.upload.onprogress = (event) => {
      if (!event.lengthComputable) return;
      const pct = Math.min(99, Math.round((event.loaded / event.total) * 100));
      options?.onProgress?.(pct);
    };

    xhr.onload = () => {
      const json = xhr.response;
      if (xhr.status >= 200 && xhr.status < 300 && json?.success && json?.data) {
        options?.onProgress?.(100);
        resolve(json.data as UploadResult);
      } else {
        reject(buildProxyUploadError(xhr.status, json));
      }
    };

    xhr.onerror = () => {
      reject(new ApiError("Tarmoq xatosi: faylni yuklab bo‘lmadi", "UPLOAD_FAILED", 0));
    };

    xhr.send(formData);
  });
}

export async function uploadFile(
  file: File,
  folder = "uploads",
  options?: UploadFileOptions
): Promise<UploadResult> {
  const policy = await validateSelectedFile(file);
  const resolvedVideoMime = resolveVideoMimeType(file);
  const isVideo = resolvedVideoMime.startsWith("video/");

  // Direct-to-Bunny TUS upload for videos above threshold (bypasses Vercel 4.5MB serverless limit)
  if (
    isVideo &&
    file.size > policy.directVideoThresholdBytes &&
    policy.supportsDirectVideoUpload
  ) {
    let shouldAllowProxyFallback = file.size <= DIRECT_PROXY_SAFE_CAP_BYTES;
    try {
      const presignRes = await fetch("/api/upload/presign", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        credentials: "include",
        body: JSON.stringify({
          fileName: file.name || "video.mp4",
          mimeType: resolvedVideoMime || "video/mp4",
          fileSizeBytes: file.size,
          folder,
          durationSeconds: options?.durationSeconds,
        }),
      });
      const presignJson = await presignRes.json().catch(() => null);
      if (!presignRes.ok) {
        throw new ApiError(
          presignJson?.error?.message || "Yuklash ruxsatini olib bo‘lmadi",
          presignJson?.error?.code || "UPLOAD_FAILED",
          presignRes.status
        );
      }
      const presignData = presignJson?.data as PresignTusResponse | undefined;
      if (
        presignData?.strategy === "bunny_tus" &&
        presignData.tusEndpoint &&
        presignData.headers &&
        presignData.videoId
      ) {
        shouldAllowProxyFallback = false;
        return await uploadViaDirectBunnyTus(
          file,
          folder,
          presignData,
          options
        );
      }
      if (!shouldAllowProxyFallback) {
        throw new ApiError(
          presignData?.presignError ||
            "Katta videoni to‘g‘ridan-to‘g‘ri Bunny Stream ga yuklab bo‘lmadi",
          "DIRECT_UPLOAD_UNAVAILABLE",
          502
        );
      }
    } catch (err) {
      if (
        !shouldAllowProxyFallback ||
        (err instanceof ApiError && err.status >= 400 && err.status < 500)
      ) {
        throw err instanceof ApiError
          ? err
          : new ApiError(
              err instanceof Error
                ? err.message
                : "Videoni to‘g‘ridan-to‘g‘ri yuklashda xatolik yuz berdi",
              "UPLOAD_FAILED",
              502
            );
      }
    }
  }

  if (options?.onProgress) {
    return uploadViaProxyXhr(file, folder, options);
  }

  const formData = new FormData();
  formData.append("file", file);
  formData.append("folder", folder);
  if (options?.durationSeconds && options.durationSeconds > 0) {
    formData.append("durationSeconds", String(Math.round(options.durationSeconds)));
  }

  const response = await fetch("/api/upload", {
    method: "POST",
    body: formData,
    credentials: "include",
  });

  const json = await response.json().catch(() => null);

  if (!response.ok || !json?.success) {
    throw buildProxyUploadError(response.status, json);
  }

  return json.data as UploadResult;
}

export async function uploadAvatar(file: File): Promise<UploadResult> {
  return uploadFile(file, "avatars");
}
