"use client";

import React, {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useRef,
  useState,
} from "react";
import { Room, RoomEvent, Track, type RemoteTrack, type LocalVideoTrack, type RemoteVideoTrack } from "livekit-client";
import { apiClient } from "@/lib/api/client";
import { useAuth } from "@/components/auth/auth-context";
import { useMessages } from "@/components/messages/messages-context";
import { toast } from "@/components/ui/toast";

export const CALLS_ENABLED = process.env.NEXT_PUBLIC_CALLS_ENABLED === "true";

export type CallType = "audio" | "video";
export type CallStatus =
  | "ringing"
  | "active"
  | "ended"
  | "rejected"
  | "cancelled"
  | "missed"
  | "failed";

export interface CallPeer {
  id: string;
  name: string;
  handle: string;
  avatarUrl: string | null;
  verified: boolean;
}

export interface CallDTO {
  id: string;
  conversationId: string;
  type: CallType;
  status: CallStatus;
  role: "caller" | "callee";
  peer: CallPeer;
  startedAt: string;
  answeredAt: string | null;
  endedAt: string | null;
  durationSeconds: number;
  maxDurationSeconds?: number;
  expiresAt: string;
  endedReason: string | null;
}

export type WebCallPhase =
  | "idle"
  | "outgoing"
  | "incoming"
  | "connecting"
  | "active"
  | "reconnecting"
  | "ended"
  | "failed";

interface CallsContextValue {
  call: CallDTO | null;
  phase: WebCallPhase;
  error: string | null;
  isMuted: boolean;
  isCameraEnabled: boolean;
  elapsedSeconds: number;
  maxDurationSeconds: number;
  localVideoTrack: LocalVideoTrack | null;
  remoteVideoTrack: RemoteVideoTrack | null;
  startCall: (conversationId: string, type: CallType) => Promise<void>;
  acceptCall: () => Promise<void>;
  rejectCall: () => Promise<void>;
  cancelCall: () => Promise<void>;
  endCall: () => Promise<void>;
  toggleMute: () => Promise<void>;
  toggleCamera: () => Promise<void>;
  dismiss: () => Promise<void>;
}

const CallsContext = createContext<CallsContextValue | null>(null);

export function CallsProvider({ children }: { children: React.ReactNode }) {
  const { session } = useAuth();
  const { subscribeCallEvents } = useMessages();
  const currentUserId = session.user?.id ?? null;

  const [call, setCall] = useState<CallDTO | null>(null);
  const [phase, setPhase] = useState<WebCallPhase>("idle");
  const [error, setError] = useState<string | null>(null);
  const [isMuted, setIsMuted] = useState(false);
  const [isCameraEnabled, setIsCameraEnabled] = useState(false);
  const [elapsedSeconds, setElapsedSeconds] = useState(0);
  const [localVideoTrack, setLocalVideoTrack] = useState<LocalVideoTrack | null>(null);
  const [remoteVideoTrack, setRemoteVideoTrack] = useState<RemoteVideoTrack | null>(null);

  const roomRef = useRef<Room | null>(null);
  const audioHostRef = useRef<HTMLDivElement | null>(null);
  const phaseRef = useRef<WebCallPhase>("idle");
  const callRef = useRef<CallDTO | null>(null);
  const endingRef = useRef(false);

  phaseRef.current = phase;
  callRef.current = call;

  const ensureAudioHost = useCallback(() => {
    if (typeof document === "undefined") return null;
    if (!audioHostRef.current) {
      const host = document.createElement("div");
      host.style.display = "none";
      document.body.appendChild(host);
      audioHostRef.current = host;
    }
    return audioHostRef.current;
  }, []);

  const disposeRoom = useCallback(async () => {
    const room = roomRef.current;
    roomRef.current = null;
    setLocalVideoTrack(null);
    setRemoteVideoTrack(null);
    setIsMuted(false);
    setIsCameraEnabled(false);
    if (audioHostRef.current) {
      audioHostRef.current.innerHTML = "";
    }
    if (room) {
      try {
        await room.disconnect();
      } catch {}
    }
  }, []);

  const refreshTracks = useCallback((room: Room) => {
    let nextLocal: LocalVideoTrack | null = null;
    for (const pub of room.localParticipant.videoTrackPublications.values()) {
      if (!pub.isMuted && pub.videoTrack) {
        nextLocal = pub.videoTrack as LocalVideoTrack;
        break;
      }
    }
    setLocalVideoTrack(nextLocal);

    let nextRemote: RemoteVideoTrack | null = null;
    for (const p of room.remoteParticipants.values()) {
      for (const pub of p.videoTrackPublications.values()) {
        if (!pub.isMuted && pub.videoTrack) {
          nextRemote = pub.videoTrack as RemoteVideoTrack;
          break;
        }
      }
      if (nextRemote) break;
    }
    setRemoteVideoTrack(nextRemote);
  }, []);

  const connectToRoom = useCallback(
    async (nextCall: CallDTO, livekitUrl: string, token: string) => {
      if (!livekitUrl || !token) {
        setPhase("failed");
        setError("Media tokeni olinmadi");
        return;
      }
      setPhase("connecting");
      setError(null);

      try {
        await disposeRoom();
        const room = new Room({
          adaptiveStream: true,
          dynacast: true,
        });
        roomRef.current = room;

        room.on(RoomEvent.TrackSubscribed, (track: RemoteTrack) => {
          if (track.kind === Track.Kind.Audio) {
            const el = track.attach();
            el.autoplay = true;
            ensureAudioHost()?.appendChild(el);
          } else if (track.kind === Track.Kind.Video) {
            refreshTracks(room);
          }
        });

        room.on(RoomEvent.TrackUnsubscribed, (track: RemoteTrack) => {
          track.detach().forEach((el) => el.remove());
          refreshTracks(room);
        });

        room.on(RoomEvent.TrackMuted, () => refreshTracks(room));
        room.on(RoomEvent.TrackUnmuted, () => refreshTracks(room));
        room.on(RoomEvent.LocalTrackPublished, () => refreshTracks(room));
        room.on(RoomEvent.LocalTrackUnpublished, () => refreshTracks(room));

        room.on(RoomEvent.Reconnecting, () => {
          if (phaseRef.current === "active") setPhase("reconnecting");
        });
        room.on(RoomEvent.Reconnected, () => {
          setPhase("active");
          refreshTracks(room);
        });
        room.on(RoomEvent.Disconnected, () => {
          if (
            !endingRef.current &&
            (phaseRef.current === "active" || phaseRef.current === "reconnecting")
          ) {
            setPhase("ended");
            setCall((prev) =>
              prev ? { ...prev, status: "ended" } : prev
            );
          }
        });

        await room.connect(livekitUrl, token);
        await room.startAudio().catch(() => {});
        await room.localParticipant.setMicrophoneEnabled(true);
        setIsMuted(false);

        if (nextCall.type === "video") {
          try {
            await room.localParticipant.setCameraEnabled(true);
            setIsCameraEnabled(true);
          } catch {
            setIsCameraEnabled(false);
          }
        }

        refreshTracks(room);
        setPhase("active");
      } catch (err) {
        await disposeRoom();
        setPhase("failed");
        setError(
          err instanceof Error ? err.message : "Media serverga ulanib bo‘lmadi"
        );
      }
    },
    [disposeRoom, ensureAudioHost, refreshTracks]
  );

  const isTerminalStatus = (status: CallStatus) =>
    status === "ended" ||
    status === "rejected" ||
    status === "cancelled" ||
    status === "missed" ||
    status === "failed";

  const applyServerCall = useCallback(
    async (incoming: CallDTO) => {
      setCall(incoming);

      if (isTerminalStatus(incoming.status)) {
        endingRef.current = true;
        await disposeRoom();
        setPhase("ended");
        return;
      }

      if (incoming.status === "ringing") {
        if (incoming.role === "callee") {
          setPhase("incoming");
        } else {
          setPhase("outgoing");
        }
        return;
      }

      if (incoming.status === "active") {
        if (
          incoming.role === "callee" &&
          (phaseRef.current === "incoming" || phaseRef.current === "idle") &&
          !roomRef.current
        ) {
          // Answered on another device
          setPhase("ended");
          return;
        }
        if (
          !roomRef.current &&
          (phaseRef.current === "outgoing" ||
            phaseRef.current === "connecting" ||
            phaseRef.current === "idle")
        ) {
          try {
            const res = await apiClient<{
              call: CallDTO;
              livekitUrl: string;
              token: string;
            }>(`/api/calls/${incoming.id}/token`);
            if (res.data?.livekitUrl && res.data?.token) {
              setCall(res.data.call);
              await connectToRoom(
                res.data.call,
                res.data.livekitUrl,
                res.data.token
              );
            }
          } catch {}
        }
      }
    },
    [connectToRoom, disposeRoom]
  );

  // Subscribe to SSE call:update events (Web<->Mobile & Web<->Web).
  useEffect(() => {
    if (!CALLS_ENABLED || !currentUserId) return;
    return subscribeCallEvents((payload) => {
      const incoming = payload?.call as CallDTO | undefined;
      if (!incoming?.id) return;
      void applyServerCall(incoming);
    });
  }, [currentUserId, subscribeCallEvents, applyServerCall]);

  // Reconcile active call on mount/focus so missed pushes still appear.
  useEffect(() => {
    if (!CALLS_ENABLED || !currentUserId) return;
    let cancelled = false;
    const syncActive = async () => {
      try {
        const res = await apiClient<{ call: CallDTO | null }>("/api/calls/active");
        const active = res.data?.call;
        if (!cancelled && active && phaseRef.current === "idle") {
          await applyServerCall(active);
        }
      } catch {}
    };
    void syncActive();
    window.addEventListener("focus", syncActive);
    return () => {
      cancelled = true;
      window.removeEventListener("focus", syncActive);
    };
  }, [currentUserId, applyServerCall]);

  // Fallback polling while ringing/outgoing.
  useEffect(() => {
    if (!call?.id || (phase !== "outgoing" && phase !== "incoming")) return;
    const timer = setInterval(async () => {
      try {
        const res = await apiClient<{ call: CallDTO }>(`/api/calls/${call.id}`);
        if (res.data?.call) {
          await applyServerCall(res.data.call);
        }
      } catch {}
    }, 2000);
    return () => clearInterval(timer);
  }, [call?.id, phase, applyServerCall]);

  // Live 1-second timer enforcing visual cap matching backend 60s max.
  useEffect(() => {
    if (phase !== "active" && phase !== "reconnecting") {
      setElapsedSeconds(0);
      return;
    }
    const maxSec = call?.maxDurationSeconds ?? 60;
    const tick = () => {
      const baseMs = call?.answeredAt
        ? new Date(call.answeredAt).getTime()
        : Date.now();
      const sec = Math.max(0, Math.min(maxSec, Math.floor((Date.now() - baseMs) / 1000)));
      setElapsedSeconds(sec);
    };
    tick();
    const timer = setInterval(tick, 1000);
    return () => clearInterval(timer);
  }, [phase, call?.answeredAt, call?.maxDurationSeconds]);

  const startCall = useCallback(
    async (conversationId: string, type: CallType) => {
      if (!CALLS_ENABLED) {
        toast.info("Audio va video qo‘ng‘iroqlar hozircha vaqtincha o‘chirilgan");
        return;
      }
      if (callRef.current && phaseRef.current !== "idle" && phaseRef.current !== "ended" && phaseRef.current !== "failed") {
        toast.error("Allaqachon faol qo‘ng‘iroq bor");
        return;
      }
      endingRef.current = false;
      setError(null);
      setPhase("outgoing");
      try {
        const res = await apiClient<{
          call: CallDTO;
          livekitUrl: string;
          token: string;
        }>("/api/calls", {
          method: "POST",
          body: JSON.stringify({ conversationId, type }),
        });
        if (res.data?.call) {
          setCall(res.data.call);
          setPhase("outgoing");
        }
      } catch (err) {
        const msg = err instanceof Error ? err.message : "Qo‘ng‘iroqni boshlab bo‘lmadi";
        setPhase("idle");
        setCall(null);
        toast.error(msg);
      }
    },
    []
  );

  const acceptCall = useCallback(async () => {
    const activeCall = callRef.current;
    if (!activeCall) return;
    endingRef.current = false;
    setPhase("connecting");
    setError(null);
    try {
      const res = await apiClient<{
        call: CallDTO;
        livekitUrl: string;
        token: string;
      }>(`/api/calls/${activeCall.id}/accept`, { method: "POST" });
      if (res.data?.call) {
        setCall(res.data.call);
        await connectToRoom(
          res.data.call,
          res.data.livekitUrl,
          res.data.token
        );
      }
    } catch (err) {
      setPhase("failed");
      setError(
        err instanceof Error ? err.message : "Qo‘ng‘iroqni qabul qilib bo‘lmadi"
      );
    }
  }, [connectToRoom]);

  const rejectCall = useCallback(async () => {
    const activeCall = callRef.current;
    endingRef.current = true;
    if (activeCall) {
      await apiClient(`/api/calls/${activeCall.id}/reject`, {
        method: "POST",
      }).catch(() => {});
    }
    await disposeRoom();
    setCall(null);
    setPhase("idle");
  }, [disposeRoom]);

  const cancelCall = useCallback(async () => {
    const activeCall = callRef.current;
    endingRef.current = true;
    if (activeCall) {
      await apiClient(`/api/calls/${activeCall.id}/cancel`, {
        method: "POST",
      }).catch(() => {});
    }
    await disposeRoom();
    setCall(null);
    setPhase("idle");
  }, [disposeRoom]);

  const endCall = useCallback(async () => {
    const activeCall = callRef.current;
    endingRef.current = true;
    if (activeCall && !isTerminalStatus(activeCall.status)) {
      try {
        const res = await apiClient<{ call: CallDTO }>(
          `/api/calls/${activeCall.id}/end`,
          { method: "POST" }
        );
        if (res.data?.call) setCall(res.data.call);
      } catch {}
    }
    await disposeRoom();
    setPhase("ended");
  }, [disposeRoom]);

  const toggleMute = useCallback(async () => {
    const room = roomRef.current;
    if (!room) return;
    const next = !isMuted;
    try {
      await room.localParticipant.setMicrophoneEnabled(!next);
      setIsMuted(next);
    } catch {}
  }, [isMuted]);

  const toggleCamera = useCallback(async () => {
    const room = roomRef.current;
    if (!room) return;
    const next = !isCameraEnabled;
    try {
      await room.localParticipant.setCameraEnabled(next);
      setIsCameraEnabled(next);
      refreshTracks(room);
    } catch {}
  }, [isCameraEnabled, refreshTracks]);

  const dismiss = useCallback(async () => {
    await disposeRoom();
    setCall(null);
    setPhase("idle");
    setError(null);
    endingRef.current = false;
  }, [disposeRoom]);

  useEffect(() => {
    return () => {
      void disposeRoom();
      if (audioHostRef.current) {
        audioHostRef.current.remove();
        audioHostRef.current = null;
      }
    };
  }, [disposeRoom]);

  return (
    <CallsContext.Provider
      value={{
        call,
        phase,
        error,
        isMuted,
        isCameraEnabled,
        elapsedSeconds,
        maxDurationSeconds: call?.maxDurationSeconds ?? 60,
        localVideoTrack,
        remoteVideoTrack,
        startCall,
        acceptCall,
        rejectCall,
        cancelCall,
        endCall,
        toggleMute,
        toggleCamera,
        dismiss,
      }}
    >
      {children}
    </CallsContext.Provider>
  );
}

export function useCalls(): CallsContextValue {
  const ctx = useContext(CallsContext);
  if (!ctx) {
    throw new Error("useCalls must be used within CallsProvider");
  }
  return ctx;
}
