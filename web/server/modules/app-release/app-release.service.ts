import { eq } from "drizzle-orm";
import { z } from "zod";
import { db } from "@/server/db";
import { platformSettings } from "@/server/db/schema";

const MOBILE_RELEASE_SETTING_KEY = "mobile_app_release";
const CACHE_TTL_MS = 5_000;

const ALLOWED_STORE_HOSTS = new Set([
  "play.google.com",
  "apps.apple.com",
  "geters.uz",
  "www.geters.uz",
]);

const SEMVER_REGEX = /^\d+\.\d+\.\d+$/;

export interface MobileReleaseConfig {
  enabled: boolean;
  latestVersion: string;
  latestBuildNumber: number;
  minVersion: string;
  minBuildNumber: number;
  forceUpdate: boolean;
  title: string;
  releaseNotes: string;
  androidStoreUrl: string;
  iosStoreUrl: string;
  updatedAt: string | null;
}

export const DEFAULT_MOBILE_RELEASE_CONFIG: MobileReleaseConfig = {
  enabled: false,
  latestVersion: "1.0.4",
  latestBuildNumber: 5,
  minVersion: "1.0.0",
  minBuildNumber: 1,
  forceUpdate: false,
  title: "Geters yangilandi!",
  releaseNotes:
    "• Yangi WYSIWYG matn muharriri\n• Havolalar va formatlash yaxshilandi\n• Barqarorlik va tezlik oshirildi",
  androidStoreUrl:
    "https://play.google.com/store/apps/details?id=uz.kelishamizgroup.geters",
  iosStoreUrl: "",
  updatedAt: null,
};

export function isValidStoreUrl(raw: string): boolean {
  const trimmed = raw.trim();
  if (!trimmed) return true;
  try {
    const parsed = new URL(trimmed);
    return (
      parsed.protocol === "https:" &&
      ALLOWED_STORE_HOSTS.has(parsed.hostname.toLowerCase())
    );
  } catch {
    return false;
  }
}

export const UpdateMobileReleaseSchema = z.object({
  enabled: z.boolean(),
  latestVersion: z
    .string()
    .trim()
    .regex(SEMVER_REGEX, "Versiya 1.0.4 ko‘rinishida bo‘lishi kerak"),
  latestBuildNumber: z.coerce
    .number()
    .int()
    .min(1, "Build raqami musbat butun son bo‘lishi kerak")
    .max(1_000_000),
  minVersion: z
    .string()
    .trim()
    .regex(SEMVER_REGEX, "Minimal versiya 1.0.0 ko‘rinishida bo‘lishi kerak"),
  minBuildNumber: z.coerce
    .number()
    .int()
    .min(1, "Minimal build raqami musbat butun son bo‘lishi kerak")
    .max(1_000_000),
  forceUpdate: z.boolean(),
  title: z
    .string()
    .trim()
    .min(2, "Sarlavha kamida 2 ta belgidan iborat bo‘lishi kerak")
    .max(120, "Sarlavha 120 belgidan oshmasligi kerak"),
  releaseNotes: z
    .string()
    .trim()
    .min(2, "Yangiliklar matnini kiriting")
    .max(2000, "Yangiliklar matni 2000 belgidan oshmasligi kerak"),
  androidStoreUrl: z
    .string()
    .trim()
    .max(512)
    .refine(
      isValidStoreUrl,
      "Faqat play.google.com, apps.apple.com yoki geters.uz HTTPS havolasi ruxsat etiladi"
    ),
  iosStoreUrl: z
    .string()
    .trim()
    .max(512)
    .refine(
      isValidStoreUrl,
      "Faqat play.google.com, apps.apple.com yoki geters.uz HTTPS havolasi ruxsat etiladi"
    ),
});

export type UpdateMobileReleaseInput = z.infer<typeof UpdateMobileReleaseSchema>;

let cachedConfig: MobileReleaseConfig | null = null;
let cachedAt = 0;

function normalizeStoredConfig(
  raw: Record<string, unknown> | null | undefined,
  updatedAt: Date | string | null | undefined
): MobileReleaseConfig {
  if (!raw) {
    return { ...DEFAULT_MOBILE_RELEASE_CONFIG };
  }

  const parsed = UpdateMobileReleaseSchema.safeParse({
    enabled:
      typeof raw.enabled === "boolean"
        ? raw.enabled
        : DEFAULT_MOBILE_RELEASE_CONFIG.enabled,
    latestVersion:
      typeof raw.latestVersion === "string"
        ? raw.latestVersion
        : DEFAULT_MOBILE_RELEASE_CONFIG.latestVersion,
    latestBuildNumber:
      raw.latestBuildNumber ?? DEFAULT_MOBILE_RELEASE_CONFIG.latestBuildNumber,
    minVersion:
      typeof raw.minVersion === "string"
        ? raw.minVersion
        : DEFAULT_MOBILE_RELEASE_CONFIG.minVersion,
    minBuildNumber:
      raw.minBuildNumber ?? DEFAULT_MOBILE_RELEASE_CONFIG.minBuildNumber,
    forceUpdate:
      typeof raw.forceUpdate === "boolean"
        ? raw.forceUpdate
        : DEFAULT_MOBILE_RELEASE_CONFIG.forceUpdate,
    title:
      typeof raw.title === "string"
        ? raw.title
        : DEFAULT_MOBILE_RELEASE_CONFIG.title,
    releaseNotes:
      typeof raw.releaseNotes === "string"
        ? raw.releaseNotes
        : DEFAULT_MOBILE_RELEASE_CONFIG.releaseNotes,
    androidStoreUrl:
      typeof raw.androidStoreUrl === "string"
        ? raw.androidStoreUrl
        : DEFAULT_MOBILE_RELEASE_CONFIG.androidStoreUrl,
    iosStoreUrl:
      typeof raw.iosStoreUrl === "string"
        ? raw.iosStoreUrl
        : DEFAULT_MOBILE_RELEASE_CONFIG.iosStoreUrl,
  });

  const base = parsed.success ? parsed.data : DEFAULT_MOBILE_RELEASE_CONFIG;
  const isoUpdated =
    updatedAt instanceof Date
      ? updatedAt.toISOString()
      : typeof updatedAt === "string"
        ? updatedAt
        : null;

  return {
    ...base,
    updatedAt: isoUpdated,
  };
}

/**
 * Persists and caches mobile app release announcements in `platform_settings`.
 */
export class AppReleaseService {
  static async getReleaseConfig(): Promise<MobileReleaseConfig> {
    const now = Date.now();
    if (cachedConfig !== null && now - cachedAt < CACHE_TTL_MS) {
      return cachedConfig;
    }

    try {
      const [row] = await db
        .select({
          value: platformSettings.value,
          updatedAt: platformSettings.updatedAt,
        })
        .from(platformSettings)
        .where(eq(platformSettings.key, MOBILE_RELEASE_SETTING_KEY))
        .limit(1);

      const normalized = normalizeStoredConfig(row?.value, row?.updatedAt);
      cachedConfig = normalized;
      cachedAt = now;
      return normalized;
    } catch {
      return { ...DEFAULT_MOBILE_RELEASE_CONFIG };
    }
  }

  static async updateReleaseConfig(
    input: UpdateMobileReleaseInput,
    adminUserId?: string | null
  ): Promise<MobileReleaseConfig> {
    const now = new Date();
    const payload: Record<string, unknown> = {
      enabled: Boolean(input.enabled),
      latestVersion: input.latestVersion.trim(),
      latestBuildNumber: input.latestBuildNumber,
      minVersion: input.minVersion.trim(),
      minBuildNumber: input.minBuildNumber,
      forceUpdate: Boolean(input.forceUpdate),
      title: input.title.trim(),
      releaseNotes: input.releaseNotes.trim(),
      androidStoreUrl: input.androidStoreUrl.trim(),
      iosStoreUrl: input.iosStoreUrl.trim(),
    };

    await db
      .insert(platformSettings)
      .values({
        key: MOBILE_RELEASE_SETTING_KEY,
        value: payload,
        updatedBy: adminUserId ?? null,
        updatedAt: now,
      })
      .onConflictDoUpdate({
        target: platformSettings.key,
        set: {
          value: payload,
          updatedBy: adminUserId ?? null,
          updatedAt: now,
        },
      });

    const normalized = normalizeStoredConfig(payload, now);
    cachedConfig = normalized;
    cachedAt = Date.now();
    return normalized;
  }
}
