function parseAdminEmails(raw: string | undefined = process.env.ADMIN_EMAILS): string[] {
  return (raw || "")
    .split(",")
    .map((e) => e.trim().toLowerCase())
    .filter(Boolean);
}

export interface RbacIdentity {
  email?: string | null;
  systemRole?: string | null;
}

/**
 * Verifies system admin privileges strictly via server-controlled `systemRole`
 * (`admin` | `super_admin`) or configured `ADMIN_EMAILS`.
 * NEVER checks user-editable profile `role` (profession/job title).
 */
export function isSystemAdminUser(
  user: RbacIdentity,
  adminEmailsEnv?: string
): boolean {
  const sysRole = (user.systemRole || "").toLowerCase();
  if (sysRole === "admin" || sysRole === "super_admin") {
    return true;
  }

  const adminEmails = parseAdminEmails(adminEmailsEnv);
  const userEmail = (user.email || "").trim().toLowerCase();
  return Boolean(userEmail && adminEmails.length > 0 && adminEmails.includes(userEmail));
}

/**
 * Verifies community moderation privileges via server-controlled `systemRole`
 * (`moderator` | `admin` | `super_admin`) or configured `ADMIN_EMAILS`.
 */
export function isCommunityModeratorUser(
  user: RbacIdentity,
  adminEmailsEnv?: string
): boolean {
  const sysRole = (user.systemRole || "").toLowerCase();
  if (sysRole === "moderator" || sysRole === "admin" || sysRole === "super_admin") {
    return true;
  }

  const adminEmails = parseAdminEmails(adminEmailsEnv);
  const userEmail = (user.email || "").trim().toLowerCase();
  return Boolean(userEmail && adminEmails.length > 0 && adminEmails.includes(userEmail));
}
