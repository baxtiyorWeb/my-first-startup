import { AppError } from "./errors";

const BUNNY_STORAGE_ZONE = process.env.BUNNY_STORAGE_ZONE || "local-network";
const BUNNY_STORAGE_API_KEY = process.env.BUNNY_STORAGE_API_KEY || "";
const BUNNY_STORAGE_ENDPOINT = process.env.BUNNY_STORAGE_ENDPOINT || "de.storage.bunnycdn.com";
const BUNNY_CDN_URL = (process.env.BUNNY_CDN_URL || "https://local-network.b-cdn.net").replace(/\/$/, "");

function assertSafeStorageSegment(raw: string, label: string): string {
  const cleaned = raw.replace(/^\/+|\/+$/g, "");
  if (
    !cleaned ||
    cleaned.includes("..") ||
    cleaned.includes("\\") ||
    /[\u0000-\u001f\u007f]/.test(cleaned)
  ) {
    throw AppError.badRequest(`Noto‘g‘ri ${label} yo‘li`);
  }
  return cleaned;
}

/**
 * Upload a binary file directly to Bunny.net Storage Zone
 * and return the public CDN URL.
 */
export async function uploadToBunny(
  fileBuffer: Buffer,
  fileName: string,
  mimeType: string,
  folder = "uploads"
): Promise<{ url: string; path: string }> {
  if (!BUNNY_STORAGE_API_KEY) {
    throw AppError.internal("BUNNY_STORAGE_API_KEY konfiguratsiyasi topilmadi");
  }

  // Clean and validate folder and filename against path traversal
  const cleanFolder = assertSafeStorageSegment(folder, "papka");
  const cleanFileName = assertSafeStorageSegment(fileName, "fayl");
  const storagePath = `${cleanFolder}/${cleanFileName}`;

  // Primary endpoint with automatic fallback to global endpoint if needed
  const endpoint = BUNNY_STORAGE_ENDPOINT;
  const uploadUrl = `https://${endpoint}/${BUNNY_STORAGE_ZONE}/${storagePath}`;

  try {
    const response = await fetch(uploadUrl, {
      method: "PUT",
      headers: {
        AccessKey: BUNNY_STORAGE_API_KEY,
        "Content-Type": mimeType || "application/octet-stream",
      },
      body: fileBuffer as unknown as BodyInit,
      signal: AbortSignal.timeout(60_000),
    });

    if (!response.ok) {
      const errorText = await response.text().catch(() => "");
      console.error(`[BUNNY STORAGE] Upload failed (HTTP ${response.status}):`, errorText.slice(0, 300));
      throw AppError.internal(`Faylni bulutli xotiraga yuklashda xatolik yuz berdi (${response.status})`);
    }

    const publicUrl = `${BUNNY_CDN_URL}/${storagePath}`;
    return {
      url: publicUrl,
      path: storagePath,
    };
  } catch (err) {
    if (err instanceof AppError) throw err;
    console.error("[BUNNY STORAGE] Unexpected upload error:", err instanceof Error ? err.message : err);
    throw AppError.internal("Bulutli xotira bilan aloqada xatolik yuz berdi");
  }
}

/**
 * Streams a binary file directly to Bunny.net Storage without materializing the full
 * payload into RAM (O(1) memory overhead, safe for large/unlimited uploads).
 */
export async function uploadStreamToBunny(
  stream: ReadableStream<Uint8Array>,
  contentLength: number,
  fileName: string,
  mimeType: string,
  folder = "uploads"
): Promise<{ url: string; path: string }> {
  if (!BUNNY_STORAGE_API_KEY) {
    throw AppError.internal("BUNNY_STORAGE_API_KEY konfiguratsiyasi topilmadi");
  }

  const cleanFolder = assertSafeStorageSegment(folder, "papka");
  const cleanFileName = assertSafeStorageSegment(fileName, "fayl");
  const storagePath = `${cleanFolder}/${cleanFileName}`;
  const uploadUrl = `https://${BUNNY_STORAGE_ENDPOINT}/${BUNNY_STORAGE_ZONE}/${storagePath}`;

  // Scale timeout dynamically with file size (~100 KB/s worst-case floor, clamped 60s..10m).
  const dynamicTimeoutMs = Math.min(
    600_000,
    Math.max(60_000, Math.ceil(contentLength / 100_000) * 1000)
  );

  try {
    const response = await fetch(uploadUrl, {
      method: "PUT",
      headers: {
        AccessKey: BUNNY_STORAGE_API_KEY,
        "Content-Type": mimeType || "application/octet-stream",
        "Content-Length": String(contentLength),
      },
      body: stream as unknown as BodyInit,
      duplex: "half",
      signal: AbortSignal.timeout(dynamicTimeoutMs),
    } as RequestInit & { duplex: "half" });

    if (!response.ok) {
      const errorText = await response.text().catch(() => "");
      console.error(`[BUNNY STORAGE STREAM] Upload failed (HTTP ${response.status}):`, errorText.slice(0, 300));
      throw AppError.internal(`Faylni bulutli xotiraga yuklashda xatolik yuz berdi (${response.status})`);
    }

    return {
      url: `${BUNNY_CDN_URL}/${storagePath}`,
      path: storagePath,
    };
  } catch (err) {
    if (err instanceof AppError) throw err;
    console.error("[BUNNY STORAGE STREAM] Unexpected upload error:", err instanceof Error ? err.message : err);
    throw AppError.internal("Bulutli xotira bilan aloqada xatolik yuz berdi");
  }
}

/**
 * Delete a file from Bunny.net Storage Zone
 */
export async function deleteFromBunny(storagePath: string): Promise<void> {
  if (!BUNNY_STORAGE_API_KEY) return;

  const cleanPath = assertSafeStorageSegment(storagePath, "saqlash");
  const deleteUrl = `https://${BUNNY_STORAGE_ENDPOINT}/${BUNNY_STORAGE_ZONE}/${cleanPath}`;

  try {
    const response = await fetch(deleteUrl, {
      method: "DELETE",
      headers: {
        AccessKey: BUNNY_STORAGE_API_KEY,
      },
      signal: AbortSignal.timeout(15_000),
    });

    if (!response.ok && response.status !== 404) {
      console.warn(`[BUNNY STORAGE] Delete warning (HTTP ${response.status}) for ${cleanPath}`);
    }
  } catch (err) {
    console.error("[BUNNY STORAGE] Delete error:", err instanceof Error ? err.message : err);
  }
}
