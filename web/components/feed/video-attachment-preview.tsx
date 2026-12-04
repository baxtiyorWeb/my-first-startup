"use client";

import React from "react";
import { Film, Loader2, Sparkles, X } from "lucide-react";
import { api } from "@/lib/api";
import { formatVideoDuration } from "@/lib/media/video-client";
import type { VideoAttachmentState } from "./use-video-attachment";

interface VideoAttachmentPreviewProps {
  video: VideoAttachmentState;
  onRemove: () => void;
  compact?: boolean;
}

export function VideoAttachmentPreview({
  video,
  onRemove,
  compact = false,
}: VideoAttachmentPreviewProps) {
  if (!video.videoUrl && !video.localPreviewUrl && !video.isUploading) {
    return null;
  }

  const embedUrl = !video.isUploading
    ? api.upload.resolveBunnyEmbedUrl(video.videoUrl)
    : null;
  const durationLabel = formatVideoDuration(video.videoDurationSeconds);
  const sizeLabel = video.fileSizeBytes
    ? api.upload.formatBytes(video.fileSizeBytes)
    : null;

  return (
    <div className="mt-2.5 rounded-xl border border-slate-200/90 dark:border-[#2f3336] bg-slate-950/5 dark:bg-[#0d0f12] overflow-hidden">
      <div
        className={`relative w-full bg-black ${
          compact ? "max-h-[260px]" : "max-h-[340px]"
        } aspect-video`}
      >
        {embedUrl ? (
          <iframe
            src={embedUrl}
            title={video.fileName || "Yuklangan video"}
            className="w-full h-full border-0"
            allow="accelerometer; autoplay; encrypted-media; gyroscope; picture-in-picture"
            allowFullScreen
          />
        ) : (
          <video
            src={video.localPreviewUrl || video.videoUrl || undefined}
            controls={!video.isUploading}
            playsInline
            muted={video.isUploading}
            className="w-full h-full object-contain"
          />
        )}

        {/* Top-left duration & Shorts classification badge */}
        <div className="absolute top-2 left-2 flex items-center gap-1.5 pointer-events-none">
          {video.isShort ? (
            <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-full bg-emerald-600/90 text-white text-[11px] font-bold shadow-xs">
              <Sparkles className="w-3 h-3" />
              <span>
                Shorts{video.videoDurationSeconds ? ` · ${durationLabel}` : ""}
              </span>
            </span>
          ) : (
            <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-full bg-black/75 text-white text-[11px] font-semibold">
              <Film className="w-3 h-3" />
              <span>
                Post video{video.videoDurationSeconds ? ` · ${durationLabel}` : ""}
              </span>
            </span>
          )}
        </div>

        {/* Remove button */}
        <button
          type="button"
          onClick={onRemove}
          aria-label="Videoni o‘chirish"
          className="absolute top-2 right-2 p-1.5 rounded-full bg-black/75 hover:bg-rose-600 text-white transition-colors cursor-pointer"
        >
          <X className="w-3.5 h-3.5" />
        </button>

        {/* Live upload overlay */}
        {video.isUploading && (
          <div className="absolute inset-0 bg-black/60 backdrop-blur-[2px] flex flex-col items-center justify-center px-6 text-center text-white">
            <Loader2 className="w-6 h-6 animate-spin text-[#2dd4bf] mb-2" />
            <p className="text-xs font-semibold">
              Video yuklanmoqda... {video.uploadProgress}%
            </p>
            {video.fileName && (
              <p className="mt-0.5 text-[11px] text-white/75 truncate max-w-full">
                {video.fileName}
                {sizeLabel ? ` (${sizeLabel})` : ""}
              </p>
            )}
            <div className="mt-2.5 w-full max-w-[240px] h-1.5 rounded-full bg-white/20 overflow-hidden">
              <div
                className="h-full bg-[#2dd4bf] transition-all duration-200"
                style={{ width: `${video.uploadProgress}%` }}
              />
            </div>
          </div>
        )}
      </div>

      {/* Footer classification hint */}
      <div className="px-3 py-1.5 flex items-center justify-between gap-2 text-[11px] text-slate-500 dark:text-[#8b98a5] border-t border-slate-200/70 dark:border-[#2f3336]">
        <span className="truncate">
          {video.isShort
            ? "30s–3 daq oralig‘i: Post va Shorts bo‘limida ko‘rinadi"
            : "30s dan qisqa yoki 3 daq dan uzun: faqat Postda turadi"}
        </span>
        {sizeLabel && <span className="font-mono shrink-0">{sizeLabel}</span>}
      </div>
    </div>
  );
}
