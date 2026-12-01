export async function register() {
  if (process.env.NEXT_RUNTIME !== "nodejs") return;
  if (process.env.NEXT_PHASE === "phase-production-build") return;

  const isProduction = process.env.NODE_ENV === "production";

  // Fail-fast production configuration checks at server boot
  if (isProduction) {
    if (!process.env.DATABASE_URL?.trim()) {
      throw new Error("FATAL: DATABASE_URL must be configured in production.");
    }
    const jwtSecret = process.env.JWT_SECRET?.trim() || "";
    if (jwtSecret.length < 32) {
      throw new Error("FATAL: JWT_SECRET must be at least 32 characters in production.");
    }
    if (!process.env.NEXT_PUBLIC_APP_URL?.trim() && !process.env.APP_URL?.trim()) {
      console.warn("[BOOT WARNING] NEXT_PUBLIC_APP_URL is unset; reverse-proxy origin fallback active.");
    }
  }

  const { registerGracefulShutdown } = await import("@/server/common/shutdown");
  registerGracefulShutdown();
}
