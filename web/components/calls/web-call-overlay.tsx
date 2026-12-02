"use client";

import React, { useEffect, useRef } from "react";
import {
  Mic,
  MicOff,
  Phone,
  PhoneOff,
  Video,
  VideoOff,
  X,
} from "lucide-react";
import type { LocalVideoTrack, RemoteVideoTrack } from "livekit-client";
import { CALLS_ENABLED, useCalls } from "./calls-context";
import { UserAvatar } from "@/components/ui/user-avatar";

function VideoSurface({
  track,
  mirror = false,
  className = "",
}: {
  track: LocalVideoTrack | RemoteVideoTrack | null;
  mirror?: boolean;
  className?: string;
}) {
  const videoRef = useRef<HTMLVideoElement | null>(null);

  useEffect(() => {
    const el = videoRef.current;
    if (!track || !el) return;
    track.attach(el);
    return () => {
      track.detach(el);
    };
  }, [track]);

  return (
    <video
      ref={videoRef}
      autoPlay
      playsInline
      muted={mirror}
      className={`${mirror ? "-scale-x-100" : ""} ${className}`}
    />
  );
}

function formatSec(total: number): string {
  const mins = Math.floor(total / 60)
    .toString()
    .padStart(2, "0");
  const secs = (total % 60).toString().padStart(2, "0");
  return `${mins}:${secs}`;
}

export function WebCallOverlay() {
  const {
    call,
    phase,
    error,
    isMuted,
    isCameraEnabled,
    elapsedSeconds,
    maxDurationSeconds,
    localVideoTrack,
    remoteVideoTrack,
    acceptCall,
    rejectCall,
    cancelCall,
    endCall,
    toggleMute,
    toggleCamera,
    dismiss,
  } = useCalls();

  if (!CALLS_ENABLED || phase === "idle" || !call) return null;

  const isVideoSurface =
    call.type === "video" &&
    (phase === "active" || phase === "reconnecting") &&
    Boolean(remoteVideoTrack);

  let statusText = "";
  if (phase === "outgoing") statusText = "Qo‘ng‘iroq qilinmoqda...";
  else if (phase === "incoming") {
    statusText =
      call.type === "video"
        ? "Kiruvchi video qo‘ng‘iroq"
        : "Kiruvchi audio qo‘ng‘iroq";
  } else if (phase === "connecting") statusText = "Ulanmoqda...";
  else if (phase === "active") {
    statusText = `${formatSec(elapsedSeconds)} / ${formatSec(maxDurationSeconds)}`;
  } else if (phase === "reconnecting") statusText = "Qayta ulanmoqda...";
  else if (phase === "failed") statusText = error || "Qo‘ng‘iroq amalga oshmadi";
  else if (call.endedReason === "duration_limit") {
    statusText = "Qo‘ng‘iroq vaqti (1 daqiqa) tugadi";
  } else if (call.status === "rejected") statusText = "Qo‘ng‘iroq rad etildi";
  else if (call.status === "cancelled") statusText = "Qo‘ng‘iroq bekor qilindi";
  else if (call.status === "missed") statusText = "Javob berilmadi";
  else statusText = "Qo‘ng‘iroq yakunlandi";

  return (
    <div
      role="dialog"
      aria-modal="true"
      className="fixed inset-0 z-[100] bg-[#06100E] text-white flex flex-col justify-between overflow-hidden select-none"
    >
      {isVideoSurface ? (
        <VideoSurface
          track={remoteVideoTrack}
          className="absolute inset-0 w-full h-full object-cover"
        />
      ) : (
        <div
          className="absolute inset-0 pointer-events-none"
          style={{
            background:
              "radial-gradient(circle at 50% 42%, rgba(20,184,154,0.16), rgba(6,16,14,0.98) 68%)",
          }}
        />
      )}

      {isVideoSurface && localVideoTrack && (
        <div className="absolute top-16 right-4 z-20 w-28 h-40 rounded-2xl overflow-hidden bg-black/50 shadow-2xl border border-white/15">
          <VideoSurface
            track={localVideoTrack}
            mirror
            className="w-full h-full object-cover"
          />
        </div>
      )}

      {/* Top Bar */}
      <div className="relative z-10 flex items-center justify-between px-4 pt-4">
        <div className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-full bg-white/10 text-xs font-semibold text-white/85">
          {call.type === "video" ? <Video size={13} /> : <Phone size={13} />}
          <span>{call.type === "video" ? "Video" : "Audio"} · Maks. 01:00</span>
        </div>

        {(phase === "ended" || phase === "failed") && (
          <button
            type="button"
            onClick={dismiss}
            className="w-9 h-9 rounded-full bg-white/10 hover:bg-white/20 flex items-center justify-center cursor-pointer"
            aria-label="Yopish"
          >
            <X size={18} />
          </button>
        )}
      </div>

      {/* Center Static Identity (No pulsing/shaking animation) */}
      {!isVideoSurface && (
        <div className="relative z-10 flex flex-col items-center justify-center text-center px-6">
          <div className="p-2 rounded-full border-2 border-emerald-400/40 bg-emerald-950/30">
            <UserAvatar
              name={call.peer.name}
              avatarUrl={call.peer.avatarUrl}
              size="xl"
            />
          </div>
          <h2 className="mt-5 text-2xl font-bold tracking-tight">
            {call.peer.name}
          </h2>
          {call.peer.handle && (
            <p className="mt-1 text-xs text-white/60">
              @{call.peer.handle.replace(/^@+/, "")}
            </p>
          )}
          <p className="mt-4 text-sm font-medium text-emerald-200 tabular-nums">
            {statusText}
          </p>
        </div>
      )}

      {isVideoSurface && (
        <div className="relative z-10 text-center pt-2">
          <span className="inline-block px-3 py-1 rounded-full bg-black/45 text-xs font-semibold tabular-nums">
            {call.peer.name} · {statusText}
          </span>
        </div>
      )}

      {/* Bottom Controls */}
      <div className="relative z-10 pb-8 pt-6 px-6 flex items-center justify-center gap-5 bg-gradient-to-t from-black/70 to-transparent">
        {phase === "ended" || phase === "failed" ? (
          <button
            type="button"
            onClick={dismiss}
            className="w-full max-w-xs h-12 rounded-2xl bg-emerald-600 hover:bg-emerald-500 text-white text-sm font-bold cursor-pointer"
          >
            Yopish
          </button>
        ) : phase === "incoming" ? (
          <>
            <button
              type="button"
              onClick={rejectCall}
              className="flex flex-col items-center gap-2 cursor-pointer"
            >
              <span className="w-16 h-16 rounded-full bg-rose-600 hover:bg-rose-500 flex items-center justify-center shadow-lg">
                <PhoneOff size={24} />
              </span>
              <span className="text-[11px] font-semibold text-white/80">
                Rad etish
              </span>
            </button>
            <button
              type="button"
              onClick={acceptCall}
              className="flex flex-col items-center gap-2 cursor-pointer"
            >
              <span className="w-16 h-16 rounded-full bg-emerald-600 hover:bg-emerald-500 flex items-center justify-center shadow-lg">
                {call.type === "video" ? <Video size={24} /> : <Phone size={24} />}
              </span>
              <span className="text-[11px] font-semibold text-white/80">
                Qabul qilish
              </span>
            </button>
          </>
        ) : phase === "outgoing" || phase === "connecting" ? (
          <button
            type="button"
            onClick={phase === "outgoing" ? cancelCall : endCall}
            className="flex flex-col items-center gap-2 cursor-pointer"
          >
            <span className="w-16 h-16 rounded-full bg-rose-600 hover:bg-rose-500 flex items-center justify-center shadow-lg">
              <PhoneOff size={24} />
            </span>
            <span className="text-[11px] font-semibold text-white/80">
              {phase === "outgoing" ? "Bekor qilish" : "Tugatish"}
            </span>
          </button>
        ) : (
          <>
            <button
              type="button"
              onClick={toggleMute}
              className="flex flex-col items-center gap-2 cursor-pointer"
            >
              <span
                className={`w-14 h-14 rounded-full flex items-center justify-center ${
                  isMuted
                    ? "bg-white text-slate-900"
                    : "bg-white/15 hover:bg-white/25 text-white"
                }`}
              >
                {isMuted ? <MicOff size={22} /> : <Mic size={22} />}
              </span>
              <span className="text-[11px] font-semibold text-white/80">
                {isMuted ? "Ovoz o‘chiq" : "Mikrofon"}
              </span>
            </button>

            {call.type === "video" && (
              <button
                type="button"
                onClick={toggleCamera}
                className="flex flex-col items-center gap-2 cursor-pointer"
              >
                <span
                  className={`w-14 h-14 rounded-full flex items-center justify-center ${
                    !isCameraEnabled
                      ? "bg-white text-slate-900"
                      : "bg-white/15 hover:bg-white/25 text-white"
                  }`}
                >
                  {isCameraEnabled ? <Video size={22} /> : <VideoOff size={22} />}
                </span>
                <span className="text-[11px] font-semibold text-white/80">
                  Kamera
                </span>
              </button>
            )}

            <button
              type="button"
              onClick={endCall}
              className="flex flex-col items-center gap-2 cursor-pointer"
            >
              <span className="w-16 h-16 rounded-full bg-rose-600 hover:bg-rose-500 flex items-center justify-center shadow-lg">
                <PhoneOff size={24} />
              </span>
              <span className="text-[11px] font-semibold text-white/80">
                Tugatish
              </span>
            </button>
          </>
        )}
      </div>
    </div>
  );
}
