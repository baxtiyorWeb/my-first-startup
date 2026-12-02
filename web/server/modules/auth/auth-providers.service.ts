import { eq } from "drizzle-orm";
import { db } from "@/server/db";
import { platformSettings } from "@/server/db/schema";

const YULEMDO_SETTING_KEY = "auth_yulemdo_enabled";
const CACHE_TTL_MS = 5_000;

export interface PublicYulemdoProvider {
  enabled: boolean;
  configured: boolean;
  clientId: string | null;
  redirectUri: string;
  authorizeUrl: string;
  sdkUrl: string;
}

export interface AdminYulemdoProvider {
  enabled: boolean;
  configured: boolean;
  hasClientId: boolean;
  hasClientSecret: boolean;
  redirectUri: string;
}

let cachedYulemdoEnabled: boolean | null = null;
let cachedAt = 0;

export class AuthProvidersService {
  static resolveYulemdoConfig() {
    const clientId = (process.env.YULEMDO_CLIENT_ID || "").trim();
    const clientSecret = (process.env.YULEMDO_CLIENT_SECRET || "").trim();
    const baseUrl = (
      process.env.NEXT_PUBLIC_SITE_URL ||
      process.env.APP_URL ||
      "https://www.geters.uz"
    ).replace(/\/$/, "");
    const redirectUri = (
      process.env.YULEMDO_REDIRECT_URI || `${baseUrl}/api/auth/yulemdo/callback`
    ).trim();

    return {
      clientId,
      clientSecret,
      redirectUri,
      configured: Boolean(clientId && clientSecret),
      authorizeUrl: "https://yulemdo.uz/connect.html",
      sdkUrl: "https://yulemdo.uz/sdk/yulemdo-sdk.js",
    };
  }

  static async isYulemdoEnabled(): Promise<boolean> {
    const now = Date.now();
    if (cachedYulemdoEnabled !== null && now - cachedAt < CACHE_TTL_MS) {
      return cachedYulemdoEnabled;
    }

    try {
      const [row] = await db
        .select({ value: platformSettings.value })
        .from(platformSettings)
        .where(eq(platformSettings.key, YULEMDO_SETTING_KEY))
        .limit(1);

      const enabled = row?.value ? Boolean(row.value.enabled) : true;
      cachedYulemdoEnabled = enabled;
      cachedAt = now;
      return enabled;
    } catch {
      return true;
    }
  }

  static async setYulemdoEnabled(
    enabled: boolean,
    adminUserId?: string | null
  ): Promise<{ yulemdo: AdminYulemdoProvider }> {
    const payload = { enabled: Boolean(enabled) };
    await db
      .insert(platformSettings)
      .values({
        key: YULEMDO_SETTING_KEY,
        value: payload,
        updatedBy: adminUserId ?? null,
        updatedAt: new Date(),
      })
      .onConflictDoUpdate({
        target: platformSettings.key,
        set: {
          value: payload,
          updatedBy: adminUserId ?? null,
          updatedAt: new Date(),
        },
      });

    cachedYulemdoEnabled = Boolean(enabled);
    cachedAt = Date.now();
    return this.getAdminAuthProviders();
  }

  static async getPublicAuthProviders(): Promise<{
    google: { enabled: boolean };
    yulemdo: PublicYulemdoProvider;
  }> {
    const [enabled, cfg] = await Promise.all([
      this.isYulemdoEnabled(),
      Promise.resolve(this.resolveYulemdoConfig()),
    ]);

    return {
      google: { enabled: true },
      yulemdo: {
        enabled,
        configured: cfg.configured,
        clientId: enabled && cfg.clientId ? cfg.clientId : null,
        redirectUri: cfg.redirectUri,
        authorizeUrl: cfg.authorizeUrl,
        sdkUrl: cfg.sdkUrl,
      },
    };
  }

  static async getAdminAuthProviders(): Promise<{
    yulemdo: AdminYulemdoProvider;
  }> {
    const [enabled, cfg] = await Promise.all([
      this.isYulemdoEnabled(),
      Promise.resolve(this.resolveYulemdoConfig()),
    ]);

    return {
      yulemdo: {
        enabled,
        configured: cfg.configured,
        hasClientId: Boolean(cfg.clientId),
        hasClientSecret: Boolean(cfg.clientSecret),
        redirectUri: cfg.redirectUri,
      },
    };
  }
}
