"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { toast } from "@/components/ui/toast";
import { api } from "@/lib/api";
import {
  isShortVideoDuration,
  isSupportedVideoFile,
  probeLocalVideoDuration,
} from "@/lib/media/video-client";

export interface VideoAttachmentState {
  videoUrl: string | null;
  videoDurationSeconds: number | null;
  thumbnailUrl: string | null;
  localPreviewUrl: string | null;
  fileName: string | null;
  fileSizeBytes: number | null;
  isUploading: boolean;
  uploadProgress: number;
  isShort: boolean;
}

const INITIAL_STATE: VideoAttachmentState = {
  videoUrl: null,
  videoDurationSeconds: null,
  thumbnailUrl: null,
  localPreviewUrl: null,
  fileName: null,
  fileSizeBytes: null,
  isUploading: false,
  uploadProgress: 0,
  isShort: false,
};

export function useVideoAttachment(folder = "videos") {
  const [state, setState] = useState<VideoAttachmentState>(INITIAL_STATE);
  const previewUrlRef = useRef<string | null>(null);
  const uploadGenerationRef = useRef(0);

  const revokePreviewUrl = useCallback(() => {
    if (previewUrlRef.current) {
      URL.revokeObjectURL(previewUrlRef.current);
      previewUrlRef.current = null;
    }
  }, []);

  useEffect(() => {
    return () => {
      uploadGenerationRef.current += 1;
      revokePreviewUrl();
    };
  }, [revokePreviewUrl]);

  const clearVideo = useCallback(() => {
    uploadGenerationRef.current += 1;
    revokePreviewUrl();
    setState(INITIAL_STATE);
  }, [revokePreviewUrl]);

  const hydrateVideo = useCallback(
    (url?: string | null, durationSeconds?: number | null) => {
      revokePreviewUrl();
      const trimmed = url?.trim() || null;
      if (!trimmed) {
        setState(INITIAL_STATE);
        return;
      }
      const dur =
        typeof durationSeconds === "number" && durationSeconds > 0
          ? Math.round(durationSeconds)
          : null;
      setState({
        videoUrl: trimmed,
        videoDurationSeconds: dur,
        thumbnailUrl: null,
        localPreviewUrl: null,
        fileName: null,
        fileSizeBytes: null,
        isUploading: false,
        uploadProgress: 100,
        isShort: isShortVideoDuration(dur),
      });
    },
    [revokePreviewUrl]
  );

  const selectVideoFile = useCallback(
    async (file: File): Promise<boolean> => {
      if (!isSupportedVideoFile(file)) {
        toast.error("Faqat MP4, MOV yoki WebM formatidagi video yuklash mumkin");
        return false;
      }

      try {
        await api.upload.validateSelectedFile(file);
      } catch (err) {
        toast.error(
          err instanceof Error
            ? err.message
            : "Video hajmi ruxsat etilgan chegaradan oshdi"
        );
        return false;
      }

      const generation = ++uploadGenerationRef.current;
      revokePreviewUrl();
      const previewUrl =
        typeof URL !== "undefined" ? URL.createObjectURL(file) : null;
      previewUrlRef.current = previewUrl;

      const probedDuration = await probeLocalVideoDuration(file);
      if (generation !== uploadGenerationRef.current) {
        if (previewUrl) URL.revokeObjectURL(previewUrl);
        return false;
      }

      setState({
        videoUrl: null,
        videoDurationSeconds: probedDuration,
        thumbnailUrl: null,
        localPreviewUrl: previewUrl,
        fileName: file.name || "video.mp4",
        fileSizeBytes: file.size,
        isUploading: true,
        uploadProgress: 0,
        isShort: isShortVideoDuration(probedDuration),
      });

      try {
        const result = await api.upload.uploadFile(file, folder, {
          durationSeconds: probedDuration ?? undefined,
          onProgress: (percent) => {
            if (generation !== uploadGenerationRef.current) return;
            setState((prev) => ({
              ...prev,
              uploadProgress: Math.max(0, Math.min(100, percent)),
            }));
          },
        });

        if (generation !== uploadGenerationRef.current) {
          return false;
        }

        const resolvedDuration = result.durationSeconds ?? probedDuration ?? null;
        const qualifiesShort =
          result.isShort ?? isShortVideoDuration(resolvedDuration);

        setState((prev) => ({
          ...prev,
          videoUrl: result.url,
          videoDurationSeconds: resolvedDuration,
          thumbnailUrl: result.thumbnailUrl ?? null,
          isUploading: false,
          uploadProgress: 100,
          isShort: qualifiesShort,
        }));

        toast.success(
          qualifiesShort
            ? "Video yuklandi — 30s–3 daq oralig‘ida bo‘lgani uchun Shorts bo‘limida ham chiqadi!"
            : "Video yuklandi — post bilan birga lentada chiqadi"
        );
        return true;
      } catch (err) {
        if (generation === uploadGenerationRef.current) {
          revokePreviewUrl();
          setState(INITIAL_STATE);
          toast.error(
            err instanceof Error
              ? err.message
              : "Videoni yuklashda xatolik yuz berdi"
          );
        }
        return false;
      }
    },
    [folder, revokePreviewUrl]
  );

  return {
    ...state,
    hasVideo: Boolean(state.videoUrl || state.localPreviewUrl || state.isUploading),
    selectVideoFile,
    hydrateVideo,
    clearVideo,
  };
}
