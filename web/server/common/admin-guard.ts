import { NextRequest, NextResponse } from "next/server";
import { requireAuth, type AuthUserPayload } from "./auth-guard";
import { isSystemAdminUser, isCommunityModeratorUser } from "../../lib/security/rbac";

export { isSystemAdminUser, isCommunityModeratorUser };

/**
 * Checks if admin access is allowed and verifies caller identity and role.
 * 1. In production, hides admin endpoints with 404 unless ENABLE_ADMIN_PANEL=true.
 * 2. Enforces authentication via requireAuth(req).
 * 3. Enforces RBAC via server-controlled `systemRole` or `ADMIN_EMAILS`.
 */
export async function enforceAdminGuard(
  req: NextRequest
): Promise<NextResponse | null> {
  const isProduction = process.env.NODE_ENV === "production";
  const isExplicitlyAllowed = process.env.ENABLE_ADMIN_PANEL === "true";

  // Disguise admin endpoint in production if not explicitly enabled
  if (isProduction && !isExplicitlyAllowed) {
    return NextResponse.json(
      { success: false, error: "Not found" },
      { status: 404 }
    );
  }

  // 1. Enforce Authentication
  let authUser: AuthUserPayload;
  try {
    authUser = await requireAuth(req);
  } catch {
    return NextResponse.json(
      { success: false, error: "Avtorizatsiya talab qilinadi" },
      { status: 401 }
    );
  }

  // 2. Enforce Role-Based Access Control (RBAC)
  const isAdmin = isSystemAdminUser(authUser);
  // Never grant admin implicitly: local/staging access requires an explicit opt-in.
  const isDevAllowed = !isProduction && process.env.ALLOW_DEV_ADMIN === "true";

  if (!isAdmin && !isDevAllowed) {
    return NextResponse.json(
      { success: false, error: "Taqiqlangan: Sizda admin huquqlari mavjud emas" },
      { status: 403 }
    );
  }

  return null;
}
