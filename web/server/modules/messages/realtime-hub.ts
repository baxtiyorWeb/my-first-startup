/**
 * Real-Time Event Dispatcher and Connection Hub for Direct Messaging (DM) & Community.
 * Provides Server-Sent Events (SSE) stream management, cross-instance fan-out via
 * PostgreSQL LISTEN/NOTIFY, ephemeral typing indicators, multi-device connection
 * tracking, backpressure & connection-cap protection, dead connection pruning,
 * privacy-aware presence detection, and graceful shutdown.
 */
import pg from "pg";
import { buildPgSslConfig, pool } from "@/server/db";
import { TtlLruCache } from "@/server/common/server-cache";

const PG_REALTIME_CHANNEL = "geters_realtime_v1";
const MAX_PG_NOTIFY_BYTES = 7200;
const MAX_CONNECTIONS_PER_USER_CHANNEL = 5;
const LISTENER_IDLE_GRACE_MS = 30_000;

const SSE_ENCODER = new TextEncoder();
const SSE_RETRY_CHUNK = SSE_ENCODER.encode("retry: 2000\n\n");

interface PgBridgeEnvelope {
  origin: string;
  target: "dm" | "community";
  userIds?: string[];
  event: RealtimeMessageEvent;
}

export interface RealtimeMessageEvent {
  type:
    | "connection:ack"
    | "message:new"
    | "message:read"
    | "typing:update"
    | "presence:update"
    | "conversation:update"
    | "message:updated"
    | "message:deleted"
    | "message:reaction"
    | "message:pin"
    | "call:update"
    | "typing:start"
    | "typing:stop"
    | "member:joined"
    | "member:left";
  data: any;
}

export type SSEController = ReadableStreamDefaultController<Uint8Array>;

export type RealtimeChannel = "dm" | "community";

interface ActiveClient {
  id: string;
  userId: string;
  channel: RealtimeChannel;
  controller: SSEController;
  showOnlineStatus: boolean;
  connectedAt: Date;
}

interface TypingState {
  conversationId: string;
  userId: string;
  timer: NodeJS.Timeout;
}

class RealtimeHubService {
  private readonly instanceId = `hub_${process.pid}_${Math.random().toString(36).slice(2, 10)}`;

  // Map of userId -> Map of connectionId -> ActiveClient
  private clients = new Map<string, Map<string, ActiveClient>>();

  // Map of `${conversationId}:${userId}` -> TypingState
  private typingStates = new Map<string, TypingState>();

  // Bounded LRU cache for lastSeen timestamps (prevents unbounded RAM growth)
  private lastSeenMap = new TtlLruCache<Date>({
    maxEntries: 5000,
    defaultTtlMs: 3_600_000,
  });

  // Cross-instance PostgreSQL LISTEN bridge (PUBLISH reuses shared `pool`)
  private pgListener: pg.Client | null = null;
  private pgConnecting = false;
  private pgReconnectTimer: NodeJS.Timeout | null = null;
  private pgIdleTeardownTimer: NodeJS.Timeout | null = null;
  private isShuttingDown = false;

  private getDirectConnectionString(): string | null {
    const direct = process.env.DIRECT_DATABASE_URL || process.env.DIRECT_URL;
    if (direct) return direct;
    const url = process.env.DATABASE_URL;
    if (!url) return null;
    // Neon pooler hostnames (`ep-xxx-pooler.region.aws.neon.tech`) use PgBouncer
    // transaction pooling which drops LISTEN/NOTIFY; stripping `-pooler.` connects
    // to Neon's direct session endpoint that supports LISTEN/NOTIFY natively.
    return url.includes("-pooler.") ? url.replace("-pooler.", ".") : url;
  }

  private ensurePgListener(): void {
    if (this.isShuttingDown || this.pgListener || this.pgConnecting) return;

    if (this.pgIdleTeardownTimer) {
      clearTimeout(this.pgIdleTeardownTimer);
      this.pgIdleTeardownTimer = null;
    }

    const connectionString = this.getDirectConnectionString();
    if (!connectionString) return;

    this.pgConnecting = true;
    const client = new pg.Client({
      connectionString,
      ssl: buildPgSslConfig(connectionString),
      keepAlive: true,
      keepAliveInitialDelayMillis: 10_000,
      application_name: "geters-realtime-listener",
    });

    client
      .connect()
      .then(async () => {
        if (this.isShuttingDown || this.clients.size === 0) {
          this.pgConnecting = false;
          await client.end().catch(() => {});
          return;
        }

        await client.query(`LISTEN ${PG_REALTIME_CHANNEL}`);
        this.pgListener = client;
        this.pgConnecting = false;

        client.on("notification", (msg) => {
          if (msg.channel !== PG_REALTIME_CHANNEL || !msg.payload) return;
          try {
            const envelope = JSON.parse(msg.payload) as PgBridgeEnvelope;
            if (!envelope || envelope.origin === this.instanceId || !envelope.event) return;
            if (envelope.target === "community") {
              this.deliverCommunityLocal(envelope.event);
            } else if (envelope.target === "dm" && Array.isArray(envelope.userIds)) {
              for (const uid of envelope.userIds) {
                this.deliverDmLocal(uid, envelope.event);
              }
            }
          } catch {
            // Ignore malformed cross-instance notification
          }
        });

        client.on("error", () => {
          this.teardownPgListener();
          if (!this.isShuttingDown && this.clients.size > 0) {
            this.schedulePgReconnect();
          }
        });

        client.on("end", () => {
          this.teardownPgListener();
          if (!this.isShuttingDown && this.clients.size > 0) {
            this.schedulePgReconnect();
          }
        });
      })
      .catch(() => {
        this.pgConnecting = false;
        try {
          client.end().catch(() => {});
        } catch {}
        if (!this.isShuttingDown && this.clients.size > 0) {
          this.schedulePgReconnect();
        }
      });
  }

  private teardownPgListener(): void {
    const existing = this.pgListener;
    this.pgListener = null;
    this.pgConnecting = false;
    if (existing) {
      try {
        existing.removeAllListeners();
        existing.end().catch(() => {});
      } catch {}
    }
  }

  private scheduleIdleListenerTeardown(): void {
    if (this.pgIdleTeardownTimer || this.clients.size > 0) return;
    this.pgIdleTeardownTimer = setTimeout(() => {
      this.pgIdleTeardownTimer = null;
      if (this.clients.size === 0) {
        this.teardownPgListener();
      }
    }, LISTENER_IDLE_GRACE_MS);
    if (typeof this.pgIdleTeardownTimer.unref === "function") {
      this.pgIdleTeardownTimer.unref();
    }
  }

  private schedulePgReconnect(): void {
    if (this.isShuttingDown || this.pgReconnectTimer || this.clients.size === 0) return;
    this.pgReconnectTimer = setTimeout(() => {
      this.pgReconnectTimer = null;
      if (!this.isShuttingDown && this.clients.size > 0) {
        this.ensurePgListener();
      }
    }, 5000);
    if (typeof this.pgReconnectTimer.unref === "function") {
      this.pgReconnectTimer.unref();
    }
  }

  private publishCrossInstance(envelope: Omit<PgBridgeEnvelope, "origin">): void {
    if (this.isShuttingDown) return;

    try {
      const payload = JSON.stringify({ ...envelope, origin: this.instanceId });
      if (Buffer.byteLength(payload, "utf8") > MAX_PG_NOTIFY_BYTES) {
        // PostgreSQL NOTIFY limit is 8KB; skip oversized payload (clients resync via HTTP)
        return;
      }
      // Reuse shared primary pool (pg_notify works safely over PgBouncer transaction pooling)
      pool
        .query("SELECT pg_notify($1, $2)", [PG_REALTIME_CHANNEL, payload])
        .catch(() => {});
    } catch {
      // Never block local delivery on pub/sub errors
    }
  }

  /**
   * Register a new active client stream (enforces per-user channel cap & presence privacy)
   */
  public registerClient(
    userId: string,
    controller: SSEController,
    channel: RealtimeChannel = "dm",
    options?: { showOnlineStatus?: boolean }
  ): string {
    const connectionId = `conn_${Date.now()}_${Math.random().toString(36).slice(2, 9)}`;
    const showOnlineStatus = options?.showOnlineStatus ?? true;

    const wasOffline = !this.isUserOnline(userId);

    if (!this.clients.has(userId)) {
      this.clients.set(userId, new Map());
    }

    const userClients = this.clients.get(userId)!;

    // Enforce bounded connections per user+channel by evicting the oldest connection
    const sameChannelClients = Array.from(userClients.values()).filter(
      (c) => c.channel === channel
    );
    while (sameChannelClients.length >= MAX_CONNECTIONS_PER_USER_CHANNEL) {
      const oldest = sameChannelClients.shift();
      if (!oldest) break;
      userClients.delete(oldest.id);
      try {
        oldest.controller.close();
      } catch {}
    }

    userClients.set(connectionId, {
      id: connectionId,
      userId,
      channel,
      controller,
      showOnlineStatus,
      connectedAt: new Date(),
    });

    if (wasOffline && showOnlineStatus) {
      this.broadcastPresence(userId, true);
    }

    // Ensure cross-instance Postgres LISTEN is active while at least one client is connected
    this.ensurePgListener();

    try {
      controller.enqueue(SSE_RETRY_CHUNK);
    } catch {}

    // Only include users whose presence is visible (`showOnlineStatus === true`)
    // and bound list size on ack to prevent O(N^2) reconnect payloads on large chats.
    const onlineUserIds: string[] = [];
    if (channel === "dm") {
      for (const [uid, map] of this.clients.entries()) {
        if (this.hasVisibleOnlineClient(map)) {
          onlineUserIds.push(uid);
          if (onlineUserIds.length >= 250) break;
        }
      }
    }

    this.sendToController(userId, connectionId, controller, {
      type: "connection:ack",
      data: {
        connectionId,
        userId,
        onlineUserIds,
        timestamp: new Date().toISOString(),
      },
    });

    return connectionId;
  }

  private hasVisibleOnlineClient(userClients: Map<string, ActiveClient> | undefined): boolean {
    if (!userClients || userClients.size === 0) return false;
    for (const c of userClients.values()) {
      if (c.showOnlineStatus) return true;
    }
    return false;
  }

  /**
   * Unregister an active client stream on close/disconnect
   */
  public unregisterClient(userId: string, connectionId: string): void {
    const userClients = this.clients.get(userId);
    if (!userClients) return;

    const removed = userClients.get(connectionId);
    if (!removed) return;

    userClients.delete(connectionId);

    if (userClients.size === 0) {
      this.clients.delete(userId);
      if (removed.showOnlineStatus) {
        this.lastSeenMap.set(userId, new Date());
        this.broadcastPresence(userId, false);
      }
    }

    if (this.clients.size === 0) {
      this.scheduleIdleListenerTeardown();
    }
  }

  /**
   * Immediately terminate all active connections of a user on logout / suspension
   */
  public forceUserOffline(userId: string): void {
    const userClients = this.clients.get(userId);
    let wasVisible = false;
    if (userClients) {
      wasVisible = this.hasVisibleOnlineClient(userClients);
      for (const client of userClients.values()) {
        try {
          client.controller.close();
        } catch {}
      }
      this.clients.delete(userId);
    }
    if (wasVisible) {
      this.lastSeenMap.set(userId, new Date());
      this.broadcastPresence(userId, false);
    }
    if (this.clients.size === 0) {
      this.scheduleIdleListenerTeardown();
    }
  }

  /**
   * Check if a user currently has at least one active connection
   */
  public isUserOnline(userId: string): boolean {
    const userClients = this.clients.get(userId);
    return Boolean(userClients && userClients.size > 0);
  }

  /**
   * Get last seen timestamp for a user
   */
  public getLastSeen(userId: string): Date | null {
    return this.lastSeenMap.get(userId) || null;
  }

  private deliverDmLocal(userId: string, event: RealtimeMessageEvent): void {
    const userClients = this.clients.get(userId);
    if (!userClients || userClients.size === 0) return;

    const deadConnections: string[] = [];

    for (const [connId, client] of userClients.entries()) {
      if (client.channel !== "dm") continue;
      const ok = this.sendToController(userId, connId, client.controller, event);
      if (!ok) {
        deadConnections.push(connId);
      }
    }

    for (const connId of deadConnections) {
      this.unregisterClient(userId, connId);
    }
  }

  private deliverCommunityLocal(event: RealtimeMessageEvent): void {
    for (const [userId, userClients] of this.clients.entries()) {
      const deadConnections: string[] = [];
      for (const [connId, client] of userClients.entries()) {
        if (client.channel !== "community") continue;
        const ok = this.sendToController(userId, connId, client.controller, event);
        if (!ok) deadConnections.push(connId);
      }
      for (const connId of deadConnections) {
        this.unregisterClient(userId, connId);
      }
    }
  }

  /**
   * Send a real-time event to all active DM devices of a specific user
   */
  public emitToUser(userId: string, event: RealtimeMessageEvent): void {
    this.deliverDmLocal(userId, event);
    this.publishCrossInstance({ target: "dm", userIds: [userId], event });
  }

  /**
   * Send a real-time event to a list of users
   */
  public emitToUsers(userIds: string[], event: RealtimeMessageEvent): void {
    for (const userId of userIds) {
      this.deliverDmLocal(userId, event);
    }
    if (userIds.length > 0) {
      this.publishCrossInstance({ target: "dm", userIds, event });
    }
  }

  /**
   * Broadcast an event to every connected Community client.
   */
  public broadcast(event: RealtimeMessageEvent): void {
    this.deliverCommunityLocal(event);
    this.publishCrossInstance({ target: "community", event });
  }

  /**
   * Number of users with at least one live connection
   */
  public getOnlineCount(): number {
    let total = 0;
    for (const userClients of this.clients.values()) {
      if (userClients.size > 0) total += 1;
    }
    return total;
  }

  /**
   * Handle ephemeral typing indicators with automatic timeout expiration
   */
  public setTyping(
    conversationId: string,
    userId: string,
    recipientUserIds: string[],
    isTyping: boolean
  ): void {
    const key = `${conversationId}:${userId}`;
    const existing = this.typingStates.get(key);

    if (existing) {
      clearTimeout(existing.timer);
      this.typingStates.delete(key);
    }

    if (isTyping) {
      const timer = setTimeout(() => {
        this.typingStates.delete(key);
        this.emitToUsers(recipientUserIds, {
          type: "typing:update",
          data: { conversationId, userId, isTyping: false },
        });
      }, 3500);
      if (typeof timer.unref === "function") {
        timer.unref();
      }

      this.typingStates.set(key, { conversationId, userId, timer });
    }

    this.emitToUsers(recipientUserIds, {
      type: "typing:update",
      data: { conversationId, userId, isTyping },
    });
  }

  /**
   * Internal helper to format SSE message, enforce backpressure, and detect dead sockets
   */
  private sendToController(
    _userId: string,
    _connectionId: string,
    controller: SSEController,
    event: RealtimeMessageEvent
  ): boolean {
    try {
      if (controller.desiredSize !== null && controller.desiredSize <= 0) {
        try {
          controller.close();
        } catch {}
        return false;
      }
      const payload = `event: ${event.type}\ndata: ${JSON.stringify(event.data)}\n\n`;
      controller.enqueue(SSE_ENCODER.encode(payload));
      return true;
    } catch {
      return false;
    }
  }

  /**
   * Broadcast presence update to DM clients (respects showOnlineStatus privacy)
   */
  private broadcastPresence(userId: string, isOnline: boolean): void {
    const event: RealtimeMessageEvent = {
      type: "presence:update",
      data: {
        userId,
        status: isOnline ? "online" : "offline",
        lastSeenAt: isOnline
          ? null
          : (this.lastSeenMap.get(userId) || new Date()).toISOString(),
      },
    };

    for (const [clientUserId, userClients] of this.clients.entries()) {
      if (clientUserId === userId) continue;

      const deadConnections: string[] = [];
      for (const [connId, client] of userClients.entries()) {
        if (client.channel !== "dm") continue;
        const ok = this.sendToController(clientUserId, connId, client.controller, event);
        if (!ok) {
          deadConnections.push(connId);
        }
      }
      for (const connId of deadConnections) {
        this.unregisterClient(clientUserId, connId);
      }
    }
  }

  /**
   * Gracefully closes all SSE streams, timers, and the PostgreSQL LISTEN socket.
   */
  public async shutdown(): Promise<void> {
    this.isShuttingDown = true;

    if (this.pgReconnectTimer) {
      clearTimeout(this.pgReconnectTimer);
      this.pgReconnectTimer = null;
    }
    if (this.pgIdleTeardownTimer) {
      clearTimeout(this.pgIdleTeardownTimer);
      this.pgIdleTeardownTimer = null;
    }

    for (const state of this.typingStates.values()) {
      clearTimeout(state.timer);
    }
    this.typingStates.clear();

    for (const userClients of this.clients.values()) {
      for (const client of userClients.values()) {
        try {
          client.controller.close();
        } catch {}
      }
    }
    this.clients.clear();

    this.teardownPgListener();
  }
}

const GLOBAL_HUB_KEY = "__gogetters_realtime_hub_v4";
const existingRealtimeHub = (globalThis as Record<string, unknown>)[GLOBAL_HUB_KEY] as
  | RealtimeHubService
  | undefined;
const globalRealtimeHub: RealtimeHubService =
  existingRealtimeHub &&
  typeof existingRealtimeHub.broadcast === "function" &&
  typeof existingRealtimeHub.getOnlineCount === "function" &&
  typeof existingRealtimeHub.shutdown === "function"
    ? existingRealtimeHub
    : new RealtimeHubService();
(globalThis as Record<string, unknown>)[GLOBAL_HUB_KEY] = globalRealtimeHub;

export const realtimeHub: RealtimeHubService = globalRealtimeHub;
