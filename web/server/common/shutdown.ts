const globalShutdownHost = globalThis as unknown as {
  __getersShutdownRegistered?: boolean;
};

export function registerGracefulShutdown(): void {
  if (globalShutdownHost.__getersShutdownRegistered) return;
  globalShutdownHost.__getersShutdownRegistered = true;

  const gracefulShutdown = async (signal: string) => {
    console.info(`[SHUTDOWN] Received ${signal}, draining realtime streams and DB pool...`);
    try {
      const [{ realtimeHub }, { pool }] = await Promise.all([
        import("@/server/modules/messages/realtime-hub"),
        import("@/server/db"),
      ]);
      await realtimeHub.shutdown();
      await pool.end();
    } catch (err) {
      console.error("[SHUTDOWN] Error during graceful drain:", err instanceof Error ? err.message : err);
    }
  };

  process.once("SIGTERM", () => {
    void gracefulShutdown("SIGTERM");
  });
  process.once("SIGINT", () => {
    void gracefulShutdown("SIGINT");
  });
}
