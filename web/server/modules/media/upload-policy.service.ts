import { eq } from "drizzle-orm";
import { db } from "@/server/db";
import { platformSettings, users } from "@/server/db/schema";
import { type AuthUserPayload } from "@/server/common/auth-guard";
import { AppError } from "@/server/common/errors";

export const STANDARD_MAX_UPLOAD_BYTES = 60 * 1024 * 1024; // 60 MB
export const DIRECT_VIDEO_THRESHOLD_BYTES = 2 * 1024 * 1024; // Bypass 4.5MB serverless limit safely
const UPLOAD_POLICY_SETTING_KEY = "upload_policy";
const CACHE_TTL_MS = 15_000;

/** Built-in VIP emails granted unlimited file upload quota across Web & Mobile. */
const BUILTIN_UNLIMITED_EMAILS = [
  "baxtiyorqurbonnazarov20@gmail.com",
  "baxtiyorqurbonnazarov33@gmail.com",
  "frontendd736@gmail.com",
] as const;

export interface UploadPolicyDTO {
  tier: "unlimited" | "standard";
  isUnlimited: boolean;
  maxFileSizeBytes: number | null;
  maxFileSizeLabel: string;
  directVideoThresholdBytes: number;
  supportsDirectVideoUpload: boolean;
}

export interface AdminUploadPolicySummary {
  standardMaxBytes: number;
  standardMaxLabel: string;
  unlimitedEmails: string[];
  directTusEnabled: boolean;
}

let cachedExtraEmails: string[] | null = null;
let cachedAt = 0;

function normalizeEmail(raw: string | null | undefined): string {
  return (raw || "").trim().toLowerCase();
}

export class UploadPolicyService {
  static hasBunnyStreamConfig(): boolean {
    const libraryId = (process.env.BUNNY_VIDEO_LIBRARY_ID || "").trim();
    const apiKey = (process.env.BUNNY_VIDEO_API_KEY || "").trim();
    const cdnHost = (process.env.BUNNY_CDN_HOSTNAME || "").trim();
    return Boolean(
      libraryId &&
        libraryId !== "[SENSITIVE]" &&
        apiKey &&
        apiKey !== "[SENSITIVE]" &&
        cdnHost &&
        cdnHost !== "[SENSITIVE]"
    );
  }

  static async getUnlimitedEmailSet(): Promise<Set<string>> {
    const result = new Set<string>(BUILTIN_UNLIMITED_EMAILS);

    const envList = (process.env.UNLIMITED_UPLOAD_EMAILS || "")
      .split(",")
      .map(normalizeEmail)
      .filter(Boolean);
    for (const email of envList) {
      result.add(email);
    }

    const now = Date.now();
    if (cachedExtraEmails !== null && now - cachedAt < CACHE_TTL_MS) {
      for (const email of cachedExtraEmails) result.add(email);
      return result;
    }

    try {
      const [row] = await db
        .select({ value: platformSettings.value })
        .from(platformSettings)
        .where(eq(platformSettings.key, UPLOAD_POLICY_SETTING_KEY))
        .limit(1);

      const rawList = Array.isArray(row?.value?.unlimitedEmails)
        ? (row.value.unlimitedEmails as unknown[])
            .map((v) => (typeof v === "string" ? normalizeEmail(v) : ""))
            .filter(Boolean)
        : [];
      cachedExtraEmails = rawList;
      cachedAt = now;
      for (const email of rawList) result.add(email);
    } catch {
      // Built-in + env allowlist remains active even if optional DB override is absent.
    }

    return result;
  }

  static async resolveUserEmail(authUser: AuthUserPayload): Promise<string> {
    const tokenEmail = normalizeEmail(authUser.email);
    if (tokenEmail) return tokenEmail;

    try {
      const [row] = await db
        .select({ email: users.email })
        .from(users)
        .where(eq(users.id, authUser.userId))
        .limit(1);
      return normalizeEmail(row?.email);
    } catch {
      return "";
    }
  }

  static async getPolicyForUser(authUser: AuthUserPayload): Promise<UploadPolicyDTO> {
    const [email, unlimitedSet] = await Promise.all([
      this.resolveUserEmail(authUser),
      this.getUnlimitedEmailSet(),
    ]);

    const isUnlimited = Boolean(email && unlimitedSet.has(email));

    return {
      tier: isUnlimited ? "unlimited" : "standard",
      isUnlimited,
      maxFileSizeBytes: isUnlimited ? null : STANDARD_MAX_UPLOAD_BYTES,
      maxFileSizeLabel: isUnlimited ? "Cheksiz" : "60 MB",
      directVideoThresholdBytes: DIRECT_VIDEO_THRESHOLD_BYTES,
      supportsDirectVideoUpload: this.hasBunnyStreamConfig(),
    };
  }

  static async assertCanUpload(
    authUser: AuthUserPayload,
    fileSizeBytes: number
  ): Promise<UploadPolicyDTO> {
    if (!Number.isFinite(fileSizeBytes) || fileSizeBytes <= 0) {
      throw AppError.badRequest("Yuklanayotgan fayl bo‘sh yoki yaroqsiz");
    }

    const policy = await this.getPolicyForUser(authUser);
    if (!policy.isUnlimited && fileSizeBytes > (policy.maxFileSizeBytes ?? STANDARD_MAX_UPLOAD_BYTES)) {
      throw AppError.payloadTooLarge(
        `Fayl hajmi ${policy.maxFileSizeLabel} dan oshmasligi kerak`
      );
    }

    return policy;
  }

  static async getAdminSummary(): Promise<AdminUploadPolicySummary> {
    const unlimitedEmails = Array.from(await this.getUnlimitedEmailSet()).sort();
    return {
      standardMaxBytes: STANDARD_MAX_UPLOAD_BYTES,
      standardMaxLabel: "60 MB",
      unlimitedEmails,
      directTusEnabled: this.hasBunnyStreamConfig(),
    };
  }
}
