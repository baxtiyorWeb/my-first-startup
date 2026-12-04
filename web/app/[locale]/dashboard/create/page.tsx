"use client";

import React, { useState, useRef, useEffect, useCallback, Suspense } from "react";
import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import {
  Bold,
  Italic,
  Heading2,
  Heading3,
  Quote,
  Code,
  FileCode2,
  List,
  ListOrdered,
  Link2,
  Highlighter,
  Undo2,
  Redo2,
  ArrowLeft,
  Eraser,
  Globe,
  ImageIcon,
  Film,
  Video as VideoIcon,
  X,
  Loader2,
  Sparkles,
  Paperclip,
} from "lucide-react";
import { toast } from "@/components/ui/toast";
import { api, ApiError } from "@/lib/api";
import { contentFormat } from "@/components/format/content-format-context";
import {
  htmlToDocument,
  renderDocumentToHtml,
  normalizeSafeHref,
  isInternalHref,
} from "@/lib/rich-text/document";
import { useI18n } from "@/lib/i18n/context";
import { compressContentImage } from "@/lib/image-compressor";
import { ACCEPTED_VIDEO_ACCEPT } from "@/lib/media/video-client";
import { useVideoAttachment } from "@/components/feed/use-video-attachment";
import { VideoAttachmentPreview } from "@/components/feed/video-attachment-preview";
import { generateSeoSlug, CONTENT_CATEGORIES } from "@/lib/seo/slugify";
import type { ContentKind } from "@/types/social";

interface FloatingToolbarState {
  visible: boolean;
  top: number;
  left: number;
}

function StudioEditorWorkspace() {
  const router = useRouter();
  const searchParams = useSearchParams();
  const editId = searchParams.get("edit");
  const kindParam = searchParams.get("kind");

  const { t, localePath } = useI18n();
  const editorRef = useRef<HTMLDivElement>(null);
  const imageInputRef = useRef<HTMLInputElement>(null);
  const videoInputRef = useRef<HTMLInputElement>(null);
  const video = useVideoAttachment("videos");
  const hydrateVideo = video.hydrateVideo;

  const initialKind: ContentKind =
    kindParam === "news" ||
    kindParam === "article" ||
    kindParam === "thought" ||
    kindParam === "video"
      ? kindParam
      : "article";
  const [contentKind, setContentKind] = useState<ContentKind>(initialKind);
  const [title, setTitle] = useState("");
  const [slug, setSlug] = useState("");
  const [slugManuallyEdited, setSlugManuallyEdited] = useState(false);

  const [contentLocale, setContentLocale] = useState<"uz" | "ru" | "en">("uz");
  const [category, setCategory] = useState("umumiy");
  const [seoTitle, setSeoTitle] = useState("");
  const [seoDescription, setSeoDescription] = useState("");
  const [focusKeyword, setFocusKeyword] = useState("");
  const [coverImageAlt, setCoverImageAlt] = useState("");
  const [status, setStatus] = useState<"draft" | "published">("published");

  const [mediaUrls, setMediaUrls] = useState<string[]>([]);
  const [isUploadingImage, setIsUploadingImage] = useState(false);
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [isLoadingEdit, setIsLoadingEdit] = useState(false);
  const [initialContentHtml, setInitialContentHtml] = useState<string | null>(null);
  const contentLoadedRef = useRef(false);

  const [wordCount, setWordCount] = useState(0);
  const [readingTime, setReadingTime] = useState(1);

  const [isLinkModalOpen, setIsLinkModalOpen] = useState(false);
  const [linkModalText, setLinkModalText] = useState("");
  const [linkModalUrl, setLinkModalUrl] = useState("");
  const [savedRange, setSavedRange] = useState<Range | null>(null);

  const historyRef = useRef<string[]>([]);
  const historyIndexRef = useRef<number>(-1);
  const historyDebounceRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const [editingAnchor, setEditingAnchor] = useState(false);

  const [floatingToolbar, setFloatingToolbar] = useState<FloatingToolbarState>({
    visible: false,
    top: 0,
    left: 0,
  });

  const [activeFormats, setActiveFormats] = useState({
    bold: false,
    italic: false,
    h2: false,
    h3: false,
    quote: false,
    code: false,
    highlight: false,
    ul: false,
    ol: false,
    link: false,
  });

  // Load existing item if ?edit=<id>
  useEffect(() => {
    if (!editId) return;
    setIsLoadingEdit(true);
    api.posts
      .getPost(editId)
      .then((post) => {
        setTitle(post.title || "");
        setSlug(post.slug || "");
        setSlugManuallyEdited(Boolean(post.slug));
        setContentKind((post.contentKind as ContentKind) || "article");
        setContentLocale(
          post.locale === "ru" || post.locale === "en" ? post.locale : "uz"
        );
        setCategory(String(post.category || "umumiy"));
        setSeoTitle(post.seoTitle || "");
        setSeoDescription(post.seoDescription || "");
        setFocusKeyword(post.focusKeyword || "");
        setCoverImageAlt(post.coverImageAlt || "");
        setStatus(post.status === "draft" ? "draft" : "published");
        setMediaUrls(post.mediaUrls || []);
        hydrateVideo(post.videoUrl, post.videoDurationSeconds);
        const canonicalHtml = post.contentDoc
          ? renderDocumentToHtml(post.contentDoc)
          : renderDocumentToHtml(htmlToDocument(post.content || ""));
        setInitialContentHtml(
          contentFormat.sanitizeHtml(canonicalHtml || post.content || "")
        );
        contentLoadedRef.current = false;
      })
      .catch(() => toast.error("Tahrirlanadigan material topilmadi"))
      .finally(() => setIsLoadingEdit(false));
  }, [editId, hydrateVideo]);

  // Synchronize loaded initial content into editor when DOM mounts
  useEffect(() => {
    if (!isLoadingEdit && editorRef.current && initialContentHtml !== null && !contentLoadedRef.current) {
      editorRef.current.innerHTML = initialContentHtml;
      const text = editorRef.current.innerText.trim();
      const words = text ? text.split(/\s+/).length : 0;
      setWordCount(words);
      setReadingTime(Math.max(1, Math.ceil(words / 180)));
      historyRef.current = [initialContentHtml];
      historyIndexRef.current = 0;
      contentLoadedRef.current = true;
    }
  }, [isLoadingEdit, initialContentHtml]);

  // Auto-derive slug from title unless manually edited
  useEffect(() => {
    if (!slugManuallyEdited && title.trim()) {
      setSlug(generateSeoSlug(title));
    }
  }, [title, slugManuallyEdited]);

  const updateEditorStats = useCallback(() => {
    if (!editorRef.current) return;
    const text = editorRef.current.innerText.trim();
    const words = text ? text.split(/\s+/).length : 0;
    setWordCount(words);
    setReadingTime(Math.max(1, Math.ceil(words / 180)));
  }, []);

  const getActiveFormats = useCallback(() => {
    const result = {
      bold: false,
      italic: false,
      h2: false,
      h3: false,
      quote: false,
      code: false,
      highlight: false,
      ul: false,
      ol: false,
      link: false,
    };
    if (typeof window === "undefined" || !editorRef.current) return result;
    const selection = window.getSelection();
    if (!selection || selection.rangeCount === 0) return result;

    let node: Node | null = selection.anchorNode;
    while (node && node !== editorRef.current) {
      if (node instanceof HTMLElement) {
        const tag = node.tagName.toLowerCase();
        if (tag === "b" || tag === "strong" || node.style.fontWeight === "bold") result.bold = true;
        if (tag === "i" || tag === "em" || node.style.fontStyle === "italic") result.italic = true;
        if (tag === "h2") result.h2 = true;
        if (tag === "h3") result.h3 = true;
        if (tag === "blockquote") result.quote = true;
        if (tag === "code") result.code = true;
        if (tag === "mark") result.highlight = true;
        if (tag === "ul") result.ul = true;
        if (tag === "ol") result.ol = true;
        if (tag === "a") result.link = true;
      }
      node = node.parentNode;
    }

    try {
      if (document.queryCommandState("bold")) result.bold = true;
      if (document.queryCommandState("italic")) result.italic = true;
      if (document.queryCommandState("insertUnorderedList")) result.ul = true;
      if (document.queryCommandState("insertOrderedList")) result.ol = true;
    } catch {
      // ignore
    }

    return result;
  }, []);

  const saveHistory = useCallback(() => {
    if (!editorRef.current) return;
    if (historyDebounceRef.current) {
      clearTimeout(historyDebounceRef.current);
      historyDebounceRef.current = null;
    }
    const currentHtml = editorRef.current.innerHTML;
    const prevHtml = historyRef.current[historyIndexRef.current];
    if (currentHtml === prevHtml) return;

    const newHistory = historyRef.current.slice(0, historyIndexRef.current + 1);
    newHistory.push(currentHtml);
    if (newHistory.length > 50) newHistory.shift();
    historyRef.current = newHistory;
    historyIndexRef.current = newHistory.length - 1;
  }, []);

  const scheduleHistorySave = useCallback(() => {
    if (historyDebounceRef.current) clearTimeout(historyDebounceRef.current);
    historyDebounceRef.current = setTimeout(() => {
      saveHistory();
    }, 300);
  }, [saveHistory]);

  useEffect(() => {
    return () => {
      if (historyDebounceRef.current) clearTimeout(historyDebounceRef.current);
    };
  }, []);

  useEffect(() => {
    if (editorRef.current && historyRef.current.length === 0) {
      historyRef.current = [editorRef.current.innerHTML || ""];
      historyIndexRef.current = 0;
    }
  }, []);

  const checkSelection = useCallback(() => {
    if (typeof window === "undefined") return;
    const selection = window.getSelection();

    if (
      !selection ||
      selection.isCollapsed ||
      !editorRef.current ||
      !editorRef.current.contains(selection.anchorNode)
    ) {
      setFloatingToolbar((prev) => (prev.visible ? { ...prev, visible: false } : prev));
      setActiveFormats(getActiveFormats());
      return;
    }

    const text = selection.toString().trim();
    if (!text) {
      setFloatingToolbar((prev) => (prev.visible ? { ...prev, visible: false } : prev));
      setActiveFormats(getActiveFormats());
      return;
    }

    try {
      const range = selection.getRangeAt(0);
      const rect = range.getBoundingClientRect();
      const toolbarWidth = 320;
      const top = Math.max(8, rect.top - 46);
      const left = Math.max(
        8,
        Math.min(window.innerWidth - toolbarWidth - 8, rect.left + rect.width / 2 - toolbarWidth / 2)
      );

      setFloatingToolbar({ visible: true, top, left });
      setActiveFormats(getActiveFormats());
    } catch {
      setFloatingToolbar((prev) => (prev.visible ? { ...prev, visible: false } : prev));
    }
  }, [getActiveFormats]);

  useEffect(() => {
    document.addEventListener("selectionchange", checkSelection);
    window.addEventListener("resize", checkSelection);
    return () => {
      document.removeEventListener("selectionchange", checkSelection);
      window.removeEventListener("resize", checkSelection);
    };
  }, [checkSelection]);

  const executeUndo = useCallback(() => {
    if (!editorRef.current) return;
    if (historyIndexRef.current > 0) {
      historyIndexRef.current -= 1;
      editorRef.current.innerHTML = historyRef.current[historyIndexRef.current];
      updateEditorStats();
      checkSelection();
    } else {
      document.execCommand("undo");
      updateEditorStats();
    }
  }, [updateEditorStats, checkSelection]);

  const executeRedo = useCallback(() => {
    if (!editorRef.current) return;
    if (historyIndexRef.current < historyRef.current.length - 1) {
      historyIndexRef.current += 1;
      editorRef.current.innerHTML = historyRef.current[historyIndexRef.current];
      updateEditorStats();
      checkSelection();
    } else {
      document.execCommand("redo");
      updateEditorStats();
    }
  }, [updateEditorStats, checkSelection]);

  const findAncestorTag = (
    node: Node | null,
    root: HTMLElement,
    tags: string[]
  ): HTMLElement | null => {
    let cur = node;
    while (cur && cur !== root) {
      if (
        cur instanceof HTMLElement &&
        tags.includes(cur.tagName.toLowerCase())
      ) {
        return cur;
      }
      cur = cur.parentNode;
    }
    return null;
  };

  const placeCaretAfterNode = (el: Node) => {
    const sel = window.getSelection();
    if (!sel) return;
    const range = document.createRange();
    range.setStartAfter(el);
    range.collapse(true);
    sel.removeAllRanges();
    sel.addRange(range);
  };

  const unwrapElementPreservingChildren = (el: HTMLElement) => {
    const parent = el.parentNode;
    if (!parent) return;
    let lastChild: Node | null = el.lastChild;
    while (el.firstChild) {
      parent.insertBefore(el.firstChild, el);
    }
    parent.removeChild(el);
    if (lastChild) placeCaretAfterNode(lastChild);
  };

  const openLinkModal = useCallback(() => {
    if (typeof window === "undefined" || !editorRef.current) return;
    const selection = window.getSelection();
    let initialText = "";
    let initialUrl = "";
    let rangeToSave: Range | null = null;
    let foundAnchor = false;

    if (selection && selection.rangeCount > 0 && editorRef.current.contains(selection.anchorNode)) {
      rangeToSave = selection.getRangeAt(0).cloneRange();
      initialText = selection.toString();
      let node: Node | null = selection.anchorNode;
      while (node && node !== editorRef.current) {
        if (node instanceof HTMLAnchorElement) {
          foundAnchor = true;
          initialUrl = node.getAttribute("href") || "";
          if (!initialText) initialText = node.textContent || "";
          break;
        }
        node = node.parentNode;
      }
    }

    setSavedRange(rangeToSave);
    setEditingAnchor(foundAnchor);
    setLinkModalText(initialText);
    setLinkModalUrl(initialUrl);
    setIsLinkModalOpen(true);
  }, []);

  const executeCommand = (command: string, value?: string) => {
    if (!editorRef.current) return;
    const root = editorRef.current;
    root.focus();

    if (command === "undo") return executeUndo();
    if (command === "redo") return executeRedo();
    if (command === "link") return openLinkModal();

    saveHistory();
    const current = getActiveFormats();
    const sel = window.getSelection();

    if (command === "bold") {
      document.execCommand("bold", false);
    } else if (command === "italic") {
      document.execCommand("italic", false);
    } else if (command === "formatBlock" && (value === "<h2>" || value === "H2")) {
      document.execCommand("formatBlock", false, current.h2 ? "<p>" : "<h2>");
    } else if (command === "formatBlock" && (value === "<h3>" || value === "H3")) {
      document.execCommand("formatBlock", false, current.h3 ? "<p>" : "<h3>");
    } else if (command === "formatBlock" && (value === "<blockquote>" || value === "BLOCKQUOTE")) {
      const existingQuote = sel
        ? findAncestorTag(sel.anchorNode, root, ["blockquote"])
        : null;
      if (existingQuote) {
        const p = document.createElement("p");
        while (existingQuote.firstChild) p.appendChild(existingQuote.firstChild);
        if (!p.textContent?.trim()) p.appendChild(document.createElement("br"));
        existingQuote.parentNode?.replaceChild(p, existingQuote);
        placeCaretAfterNode(p.lastChild || p);
      } else {
        document.execCommand("formatBlock", false, "<blockquote>");
      }
    } else if (command === "codeblock") {
      const selected = sel?.toString().trim() || "// Kod misolini shu yerga yozing";
      const pre = document.createElement("pre");
      const code = document.createElement("code");
      code.textContent = selected;
      pre.appendChild(code);
      const afterP = document.createElement("p");
      afterP.appendChild(document.createElement("br"));
      if (sel && sel.rangeCount > 0) {
        const r = sel.getRangeAt(0);
        r.deleteContents();
        r.insertNode(afterP);
        r.insertNode(pre);
        const caretRange = document.createRange();
        caretRange.selectNodeContents(code);
        caretRange.collapse(false);
        sel.removeAllRanges();
        sel.addRange(caretRange);
      }
    } else if (command === "code") {
      const existingCode = sel
        ? findAncestorTag(sel.anchorNode, root, ["code"])
        : null;
      if (existingCode && existingCode.parentElement?.tagName.toLowerCase() !== "pre") {
        unwrapElementPreservingChildren(existingCode);
      } else if (sel && sel.rangeCount > 0) {
        const text = sel.toString();
        const el = document.createElement("code");
        el.textContent = text || "kod";
        const r = sel.getRangeAt(0);
        r.deleteContents();
        r.insertNode(el);
        placeCaretAfterNode(el);
      }
    } else if (command === "highlight") {
      const existingMark = sel
        ? findAncestorTag(sel.anchorNode, root, ["mark"])
        : null;
      if (existingMark) {
        unwrapElementPreservingChildren(existingMark);
      } else if (sel && sel.rangeCount > 0) {
        const text = sel.toString();
        if (text) {
          const mark = document.createElement("mark");
          mark.textContent = text;
          const r = sel.getRangeAt(0);
          r.deleteContents();
          r.insertNode(mark);
          placeCaretAfterNode(mark);
        }
      }
    } else if (command === "clearFormat") {
      document.execCommand("removeFormat", false);
      if (sel) {
        const codeEl = findAncestorTag(sel.anchorNode, root, ["code", "mark"]);
        if (codeEl && codeEl.parentElement?.tagName.toLowerCase() !== "pre") {
          unwrapElementPreservingChildren(codeEl);
        }
        const quoteEl = findAncestorTag(sel.anchorNode, root, ["blockquote"]);
        if (quoteEl) {
          const p = document.createElement("p");
          while (quoteEl.firstChild) p.appendChild(quoteEl.firstChild);
          quoteEl.parentNode?.replaceChild(p, quoteEl);
        }
      }
      document.execCommand("formatBlock", false, "<p>");
    } else {
      document.execCommand(command, false, value);
    }

    saveHistory();
    updateEditorStats();
    checkSelection();
  };

  const handleRemoveLink = () => {
    if (!editorRef.current) return;
    editorRef.current.focus();
    if (savedRange && window.getSelection()) {
      const sel = window.getSelection();
      sel?.removeAllRanges();
      sel?.addRange(savedRange);
    }
    const sel = window.getSelection();
    const anchor = sel
      ? findAncestorTag(sel.anchorNode, editorRef.current, ["a"])
      : null;
    if (anchor) {
      saveHistory();
      unwrapElementPreservingChildren(anchor);
      saveHistory();
      updateEditorStats();
    }
    setIsLinkModalOpen(false);
    toast.success("Havola olib tashlandi");
  };

  const handleApplyLink = (e: React.FormEvent) => {
    e.preventDefault();
    if (!editorRef.current) return;
    const normalizedUrl = normalizeSafeHref(linkModalUrl);
    if (!normalizedUrl) {
      toast.error("To‘g‘ri havola kiriting (masalan: https://geters.uz yoki /uz/hub/)");
      return;
    }

    editorRef.current.focus();
    if (savedRange && window.getSelection()) {
      const sel = window.getSelection();
      sel?.removeAllRanges();
      sel?.addRange(savedRange);
    }

    saveHistory();
    const displayText = linkModalText.trim() || normalizedUrl;
    const isInternal = isInternalHref(normalizedUrl);
    const sel = window.getSelection();
    const existingAnchor = sel
      ? findAncestorTag(sel.anchorNode, editorRef.current, ["a"])
      : null;

    if (existingAnchor) {
      existingAnchor.setAttribute("href", normalizedUrl);
      existingAnchor.textContent = displayText;
      if (isInternal) {
        existingAnchor.removeAttribute("target");
        existingAnchor.removeAttribute("rel");
      } else {
        existingAnchor.setAttribute("target", "_blank");
        existingAnchor.setAttribute("rel", "noopener noreferrer nofollow");
      }
      placeCaretAfterNode(existingAnchor);
    } else if (sel && sel.rangeCount > 0) {
      const anchor = document.createElement("a");
      anchor.setAttribute("href", normalizedUrl);
      if (!isInternal) {
        anchor.setAttribute("target", "_blank");
        anchor.setAttribute("rel", "noopener noreferrer nofollow");
      }
      anchor.textContent = displayText;
      const range = sel.getRangeAt(0);
      range.deleteContents();
      range.insertNode(anchor);
      placeCaretAfterNode(anchor);
    }

    saveHistory();
    updateEditorStats();
    checkSelection();
    setIsLinkModalOpen(false);
    toast.success("Havola qo‘shildi");
  };

  const handlePaste = (e: React.ClipboardEvent<HTMLDivElement>) => {
    e.preventDefault();
    const text = e.clipboardData.getData("text/plain");
    document.execCommand("insertText", false, text);
    saveHistory();
    updateEditorStats();
  };

  const MAX_POST_MEDIA = 4;

  const handleImageUpload = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const files = e.target.files;
    if (!files || files.length === 0) return;

    if (mediaUrls.length + files.length > MAX_POST_MEDIA) {
      toast.error(`Ko‘pi bilan ${MAX_POST_MEDIA} tagacha rasm yuklash mumkin`);
      return;
    }

    setIsUploadingImage(true);
    try {
      const newUrls: string[] = [];
      for (let i = 0; i < files.length; i++) {
        const file = files[i];
        try {
          await api.upload.validateSelectedFile(file);
        } catch (err) {
          toast.error(err instanceof Error ? err.message : "Fayl hajmi ruxsat etilgan chegaradan oshdi");
          continue;
        }
        // Compress while strictly preserving original aspect ratio (never square-crops!)
        const compressedFile = await compressContentImage(file);
        const uploadRes = await api.upload.uploadFile(compressedFile, "projects");
        newUrls.push(uploadRes.url);
      }
      setMediaUrls((prev) => [...prev, ...newUrls].slice(0, MAX_POST_MEDIA));
    } catch (err) {
      toast.error(err instanceof Error ? err.message : "Rasmni yuklashda xatolik yuz berdi");
    } finally {
      setIsUploadingImage(false);
      if (imageInputRef.current) imageInputRef.current.value = "";
    }
  };

  const handleVideoUpload = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;
    try {
      await video.selectVideoFile(file);
    } finally {
      if (videoInputRef.current) videoInputRef.current.value = "";
    }
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    const plainText = editorRef.current?.innerText.trim() || "";
    let htmlContent = editorRef.current?.innerHTML.trim() || "";

    if (!plainText && mediaUrls.length === 0 && !video.videoUrl) {
      toast.error("Iltimos, material matnini kiriting yoki media biriktiring");
      editorRef.current?.focus();
      return;
    }

    if (video.isUploading) {
      toast.info("Video yuklanishi tugashini kuting");
      return;
    }

    if (contentKind !== "thought" && !title.trim()) {
      toast.error("Maqola uchun sarlavha kiritish shart");
      return;
    }

    htmlContent = htmlContent
      .replace(/<div><br\s*\/?><\/div>/gi, "<p><br /></p>")
      .replace(/<div>([\s\S]*?)<\/div>/gi, "<p>$1</p>")
      .replace(/<p><\/p>/gi, "<p><br /></p>");

    const canonicalDoc = htmlToDocument(htmlContent || plainText);
    const canonicalHtml = renderDocumentToHtml(canonicalDoc) || htmlContent || plainText;

    setIsSubmitting(true);
    try {
      const payload = {
        title: title.trim() || undefined,
        slug: slug.trim() || undefined,
        content: canonicalHtml,
        contentDoc: canonicalDoc,
        postType: "thought" as const,
        contentKind,
        status,
        locale: contentLocale,
        category,
        coverImageUrl: mediaUrls[0] || undefined,
        coverImageAlt: coverImageAlt.trim() || undefined,
        seoTitle: seoTitle.trim() || undefined,
        seoDescription: seoDescription.trim() || undefined,
        focusKeyword: focusKeyword.trim() || undefined,
        mediaUrls: mediaUrls.length > 0 ? mediaUrls : undefined,
        videoUrl: video.videoUrl ?? (editId ? null : undefined),
        videoDurationSeconds:
          video.videoDurationSeconds ?? (editId ? null : undefined),
      };

      const saved = editId
        ? await api.posts.updatePost(editId, payload)
        : await api.posts.createPost(payload);

      toast.success(
        editId ? "Material muvaffaqiyatli yangilandi!" : "Material muvaffaqiyatli chop etildi!"
      );

      if (status === "published" && saved.slug && contentKind !== "thought") {
        const seg =
          contentKind === "video" ? "videos" : contentKind === "news" ? "news" : "articles";
        router.push(`/${contentLocale}/${seg}/${saved.slug}`);
      } else {
        if (typeof window !== "undefined" && window.history.length > 1) {
          router.back();
        } else {
          router.push(localePath("/feed"));
        }
      }
    } catch (err) {
      const msg =
        err instanceof ApiError
          ? err.message
          : "Saqlashda xatolik yuz berdi";
      toast.error(msg);
      setIsSubmitting(false);
    }
  };

  const toolBtn = (active: boolean) =>
    `p-1.5 rounded-lg transition-colors cursor-pointer ${
      active
        ? "bg-[#2dd4bf] text-white font-bold"
        : "text-slate-600 dark:text-slate-300 hover:bg-slate-200 dark:hover:bg-[#202327]"
    }`;

  const floatBtn = (active: boolean) =>
    `p-1.5 rounded-lg transition-colors cursor-pointer ${
      active
        ? "bg-[#2dd4bf] text-slate-950 font-bold"
        : "text-slate-200 hover:text-white hover:bg-white/15"
    }`;

  return (
    <div className="w-full max-w-6xl mx-auto space-y-5 pb-12 text-slate-800 dark:text-slate-200">
      {/* Top Studio Header */}
      <div className="flex flex-wrap items-center justify-between gap-3 pb-3 border-b border-slate-200 dark:border-[#2f3336]">
        <div className="flex items-center gap-3">
          <button
            type="button"
            onClick={() => router.back()}
            className="text-xs font-semibold text-slate-600 dark:text-slate-300 hover:text-slate-950 dark:hover:text-white flex items-center gap-1.5 rounded-xl px-3 py-1.5 bg-white dark:bg-[#000000] border border-slate-200 dark:border-[#2f3336] cursor-pointer"
          >
            <ArrowLeft className="w-3.5 h-3.5" />
            <span>Orqaga</span>
          </button>
          <div>
            <h1 className="text-base sm:text-lg font-extrabold text-slate-950 dark:text-white">
              {editId ? "Materialni tahrirlash" : "Yangi post"}
            </h1>
            <p className="text-[11px] text-slate-500 dark:text-slate-400">
              Maqola yoki yangilik yarating
            </p>
          </div>
        </div>

        <div className="text-xs font-mono font-semibold text-slate-600 dark:text-slate-300 bg-white dark:bg-[#000000] border border-slate-200 dark:border-[#2f3336] px-3 py-1.5 rounded-xl">
          {wordCount} {t("create.words") || "so‘z"} • ~{readingTime} min
        </div>
      </div>

      {/* Floating Selection Toolbar */}
      {floatingToolbar.visible && (
        <div
          style={{ position: "fixed", top: `${floatingToolbar.top}px`, left: `${floatingToolbar.left}px`, zIndex: 60 }}
          className="flex items-center gap-0.5 p-1 rounded-xl bg-[#000000] text-white shadow-xl border border-[#2f3336]"
        >
          <button type="button" onMouseDown={(e) => { e.preventDefault(); executeCommand("bold"); }} className={floatBtn(activeFormats.bold)}>
            <Bold className="w-3.5 h-3.5" />
          </button>
          <button type="button" onMouseDown={(e) => { e.preventDefault(); executeCommand("italic"); }} className={floatBtn(activeFormats.italic)}>
            <Italic className="w-3.5 h-3.5" />
          </button>
          <button type="button" onMouseDown={(e) => { e.preventDefault(); executeCommand("formatBlock", "<h2>"); }} className={`px-1.5 py-1 text-[11px] rounded-lg cursor-pointer ${activeFormats.h2 ? "bg-[#2dd4bf] text-slate-950 font-bold" : "text-slate-200 hover:bg-white/15"}`}>
            H2
          </button>
          <button type="button" onMouseDown={(e) => { e.preventDefault(); executeCommand("formatBlock", "<h3>"); }} className={`px-1.5 py-1 text-[11px] rounded-lg cursor-pointer ${activeFormats.h3 ? "bg-[#2dd4bf] text-slate-950 font-bold" : "text-slate-200 hover:bg-white/15"}`}>
            H3
          </button>
          <button type="button" onMouseDown={(e) => { e.preventDefault(); executeCommand("highlight"); }} className={floatBtn(activeFormats.highlight)}>
            <Highlighter className="w-3.5 h-3.5" />
          </button>
          <button type="button" onMouseDown={(e) => { e.preventDefault(); executeCommand("code"); }} className={floatBtn(activeFormats.code)}>
            <Code className="w-3.5 h-3.5" />
          </button>
          <button type="button" onMouseDown={(e) => { e.preventDefault(); executeCommand("link"); }} className={floatBtn(activeFormats.link)}>
            <Link2 className="w-3.5 h-3.5" />
          </button>
        </div>
      )}

      {/* Link Modal */}
      {isLinkModalOpen && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 backdrop-blur-xs p-4">
          <div className="w-full max-w-sm bg-white dark:bg-[#000000] border border-slate-200 dark:border-[#2f3336] rounded-2xl shadow-xl p-4 space-y-3">
            <div className="flex items-center justify-between pb-2 border-b border-slate-100 dark:border-[#202327]">
              <h3 className="text-xs font-bold text-slate-900 dark:text-white flex items-center gap-1.5">
                <Link2 className="w-3.5 h-3.5 text-[#2dd4bf]" />
                Havola qo‘shish (Ichki / Tashqi SEO)
              </h3>
              <button type="button" onClick={() => setIsLinkModalOpen(false)} className="text-slate-400 hover:text-white cursor-pointer">
                <X className="w-4 h-4" />
              </button>
            </div>
            <form onSubmit={handleApplyLink} className="space-y-3">
              <div>
                <label className="block text-[11px] font-semibold text-slate-500 dark:text-slate-400 mb-1">
                  Ankor matn (Anchor text)
                </label>
                <input
                  type="text"
                  value={linkModalText}
                  onChange={(e) => setLinkModalText(e.target.value)}
                  placeholder="Masalan: Next.js qo'llanmasi"
                  className="w-full rounded-lg bg-slate-50 dark:bg-[#16181c] border border-slate-200 dark:border-[#2f3336] px-3 py-1.5 text-xs text-slate-900 dark:text-white"
                />
              </div>
              <div>
                <label className="block text-[11px] font-semibold text-slate-500 dark:text-slate-400 mb-1">
                  URL (/uz/hub/nextjs yoki https://...)
                </label>
                <div className="relative">
                  <Globe className="w-3.5 h-3.5 absolute left-2.5 top-1/2 -translate-y-1/2 text-slate-400" />
                  <input
                    type="text"
                    required
                    value={linkModalUrl}
                    onChange={(e) => setLinkModalUrl(e.target.value)}
                    className="w-full rounded-lg bg-slate-50 dark:bg-[#16181c] border border-slate-200 dark:border-[#2f3336] pl-8 pr-3 py-1.5 text-xs text-slate-900 dark:text-white"
                  />
                </div>
              </div>
              <div className="flex items-center justify-between gap-2">
                {editingAnchor ? (
                  <button
                    type="button"
                    onClick={handleRemoveLink}
                    className="px-3 py-1.5 rounded-lg border border-rose-200 dark:border-rose-900/60 text-rose-600 dark:text-rose-400 hover:bg-rose-50 dark:hover:bg-rose-950/30 text-xs font-semibold cursor-pointer"
                  >
                    Olib tashlash
                  </button>
                ) : (
                  <span />
                )}
                <div className="flex items-center gap-2">
                  <button type="button" onClick={() => setIsLinkModalOpen(false)} className="px-3 py-1.5 rounded-lg border border-slate-200 dark:border-[#2f3336] text-xs cursor-pointer">
                    Bekor qilish
                  </button>
                  <button type="submit" className="px-3.5 py-1.5 rounded-lg bg-[#2dd4bf] hover:bg-teal-500 text-slate-950 text-xs font-bold cursor-pointer">
                    Saqlash
                  </button>
                </div>
              </div>
            </form>
          </div>
        </div>
      )}

      {isLoadingEdit ? (
        <div className="py-16 flex justify-center">
          <Loader2 className="w-6 h-6 animate-spin text-[#2dd4bf]" />
        </div>
      ) : (
        <form onSubmit={handleSubmit} className="space-y-4">
          <div className="space-y-4">
            {/* Nashr sozlamalari */}
            <div className="grid grid-cols-1 sm:grid-cols-3 gap-3 p-4 bg-white dark:bg-[#000000] rounded-[16px] border border-slate-200/90 dark:border-[#2f3336] shadow-xs">
              <div>
                <label className="block text-[11px] font-semibold text-slate-500 dark:text-slate-400 mb-1">
                  Holat
                </label>
                <select
                  value={status}
                  onChange={(e) => setStatus(e.target.value as "draft" | "published")}
                  className="w-full rounded-lg bg-slate-50 dark:bg-[#16181c] border border-slate-200 dark:border-[#2f3336] px-2.5 py-1.5 text-xs text-slate-900 dark:text-white focus:outline-none focus:ring-2 focus:ring-[#2dd4bf]"
                >
                  <option value="published">Nashr qilish</option>
                  <option value="draft">Qoralama</option>
                </select>
              </div>
              <div>
                <label className="block text-[11px] font-semibold text-slate-500 dark:text-slate-400 mb-1">
                  Til
                </label>
                <select
                  value={contentLocale}
                  onChange={(e) => setContentLocale(e.target.value as "uz" | "ru" | "en")}
                  className="w-full rounded-lg bg-slate-50 dark:bg-[#16181c] border border-slate-200 dark:border-[#2f3336] px-2.5 py-1.5 text-xs text-slate-900 dark:text-white focus:outline-none focus:ring-2 focus:ring-[#2dd4bf]"
                >
                  <option value="uz">O‘zbekcha</option>
                  <option value="ru">Русский</option>
                  <option value="en">English</option>
                </select>
              </div>
              <div>
                <label className="block text-[11px] font-semibold text-slate-500 dark:text-slate-400 mb-1">
                  Kategoriya
                </label>
                <input
                  type="text"
                  value={category}
                  onChange={(e) => setCategory(e.target.value)}
                  list="category-suggestions"
                  placeholder="Sohangizni yozing (masalan: marketing)"
                  className="w-full rounded-lg bg-slate-50 dark:bg-[#16181c] border border-slate-200 dark:border-[#2f3336] px-2.5 py-1.5 text-xs text-slate-900 dark:text-white placeholder-slate-400 focus:outline-none focus:ring-2 focus:ring-[#2dd4bf]"
                />
                <datalist id="category-suggestions">
                  {CONTENT_CATEGORIES.map((c) => (
                    <option key={c.slug} value={c.slug}>
                      {c.label.uz}
                    </option>
                  ))}
                </datalist>
              </div>
            </div>

            {/* Title (H1) & WYSIWYG Editor */}
            <div className="rounded-[16px] bg-white dark:bg-[#000000] border border-slate-200/90 dark:border-[#2f3336] overflow-hidden shadow-xs">
              <div className="p-4 sm:p-5 border-b border-slate-100 dark:border-[#202327]">
                <input
                  type="text"
                  value={title}
                  onChange={(e) => setTitle(e.target.value)}
                  placeholder={
                    contentKind === "thought"
                      ? "Fikr sarlavhasi (ixtiyoriy)..."
                      : "Asosiy Sarlavha (H1) — kalit so'z bilan aniq va jozibador yozing..."
                  }
                  className="w-full text-lg sm:text-2xl font-extrabold bg-transparent text-slate-950 dark:text-white placeholder-slate-400 focus:outline-none"
                />
              </div>

              {/* Editor Toolbar */}
              <div className="flex items-center flex-wrap gap-1 px-3 py-2 bg-slate-50 dark:bg-[#16181c] border-b border-slate-200 dark:border-[#2f3336]">
                <button type="button" onMouseDown={(e) => { e.preventDefault(); executeUndo(); }} title="Bekor qilish" className={toolBtn(false)}>
                  <Undo2 className="w-3.5 h-3.5" />
                </button>
                <button type="button" onMouseDown={(e) => { e.preventDefault(); executeRedo(); }} title="Qaytarish" className={toolBtn(false)}>
                  <Redo2 className="w-3.5 h-3.5" />
                </button>
                <span className="w-px h-4 bg-slate-200 dark:bg-[#2f3336] mx-1" />
                <button type="button" onMouseDown={(e) => { e.preventDefault(); executeCommand("bold"); }} title="Qalin" className={toolBtn(activeFormats.bold)}>
                  <Bold className="w-3.5 h-3.5" />
                </button>
                <button type="button" onMouseDown={(e) => { e.preventDefault(); executeCommand("italic"); }} title="Kursiv" className={toolBtn(activeFormats.italic)}>
                  <Italic className="w-3.5 h-3.5" />
                </button>
                <button type="button" onMouseDown={(e) => { e.preventDefault(); executeCommand("formatBlock", "<h2>"); }} title="H2 Sarlavha" className={`px-2 py-1 rounded-lg text-[11px] font-bold flex items-center gap-0.5 cursor-pointer ${activeFormats.h2 ? "bg-[#2dd4bf] text-white" : "text-slate-600 dark:text-slate-300 hover:bg-slate-200 dark:hover:bg-[#202327]"}`}>
                  <Heading2 className="w-3.5 h-3.5" /> H2
                </button>
                <button type="button" onMouseDown={(e) => { e.preventDefault(); executeCommand("formatBlock", "<h3>"); }} title="H3 Kichik sarlavha" className={`px-2 py-1 rounded-lg text-[11px] font-bold flex items-center gap-0.5 cursor-pointer ${activeFormats.h3 ? "bg-[#2dd4bf] text-white" : "text-slate-600 dark:text-slate-300 hover:bg-slate-200 dark:hover:bg-[#202327]"}`}>
                  <Heading3 className="w-3.5 h-3.5" /> H3
                </button>
                <button type="button" onMouseDown={(e) => { e.preventDefault(); executeCommand("formatBlock", "<blockquote>"); }} title="Iqtibos" className={toolBtn(activeFormats.quote)}>
                  <Quote className="w-3.5 h-3.5" />
                </button>
                <button type="button" onMouseDown={(e) => { e.preventDefault(); executeCommand("insertUnorderedList"); }} title="Ro'yxat" className={toolBtn(activeFormats.ul)}>
                  <List className="w-3.5 h-3.5" />
                </button>
                <button type="button" onMouseDown={(e) => { e.preventDefault(); executeCommand("insertOrderedList"); }} title="Raqamli ro'yxat" className={toolBtn(activeFormats.ol)}>
                  <ListOrdered className="w-3.5 h-3.5" />
                </button>
                <button type="button" onMouseDown={(e) => { e.preventDefault(); executeCommand("highlight"); }} title="Ajratib ko'rsatish" className={toolBtn(activeFormats.highlight)}>
                  <Highlighter className="w-3.5 h-3.5" />
                </button>
                <button type="button" onMouseDown={(e) => { e.preventDefault(); executeCommand("code"); }} title="Inline kod" className={toolBtn(activeFormats.code)}>
                  <Code className="w-3.5 h-3.5" />
                </button>
                <button type="button" onMouseDown={(e) => { e.preventDefault(); executeCommand("codeblock"); }} title="Ko'p qatorli kod bloki (<pre>)" className="px-2 py-1 rounded-lg text-[11px] font-semibold flex items-center gap-1 text-slate-600 dark:text-slate-300 hover:bg-slate-200 dark:hover:bg-[#202327] cursor-pointer">
                  <FileCode2 className="w-3.5 h-3.5 text-[#2dd4bf]" />
                  <span>Kod bloki</span>
                </button>
                <button type="button" onMouseDown={(e) => { e.preventDefault(); executeCommand("link"); }} title="Havola (Ctrl+K)" className="px-2 py-1 rounded-lg text-[11px] font-semibold flex items-center gap-1 text-[#2dd4bf] hover:bg-[#2dd4bf]/10 cursor-pointer">
                  <Link2 className="w-3.5 h-3.5" />
                  <span>Havola</span>
                </button>
                <button type="button" onMouseDown={(e) => { e.preventDefault(); executeCommand("clearFormat"); }} title="Formatni tozalash" className={toolBtn(false)}>
                  <Eraser className="w-3.5 h-3.5" />
                </button>
              </div>

              {/* Editor Content Area */}
              <div
                ref={(node) => {
                  editorRef.current = node;
                  if (node && initialContentHtml !== null && !contentLoadedRef.current) {
                    node.innerHTML = initialContentHtml;
                    const text = node.innerText.trim();
                    const words = text ? text.split(/\s+/).length : 0;
                    setWordCount(words);
                    setReadingTime(Math.max(1, Math.ceil(words / 180)));
                    historyRef.current = [initialContentHtml];
                    historyIndexRef.current = 0;
                    contentLoadedRef.current = true;
                  }
                }}
                contentEditable
                suppressContentEditableWarning
                onFocus={() => {
                  try {
                    document.execCommand("defaultParagraphSeparator", false, "p");
                  } catch {}
                }}
                onInput={() => {
                  updateEditorStats();
                  scheduleHistorySave();
                }}
                onKeyDown={(e) => {
                  if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "k") {
                    e.preventDefault();
                    openLinkModal();
                  } else if (
                    (e.ctrlKey || e.metaKey) &&
                    !e.shiftKey &&
                    e.key.toLowerCase() === "z"
                  ) {
                    e.preventDefault();
                    executeUndo();
                  } else if (
                    ((e.ctrlKey || e.metaKey) &&
                      e.shiftKey &&
                      e.key.toLowerCase() === "z") ||
                    ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "y")
                  ) {
                    e.preventDefault();
                    executeRedo();
                  }
                }}
                onKeyUp={checkSelection}
                onMouseUp={checkSelection}
                onPaste={handlePaste}
                data-placeholder="Chuqur tahlil, amaliy qo‘llanma yoki IT yangilik matnini shu yerga yozing. H2/H3 sarlavhalardan foydalansangiz avtomatik Mundarija shakllanadi..."
                className="gogetters-rich-editor p-4 sm:p-6 text-sm sm:text-base text-slate-900 dark:text-slate-100 cursor-text min-h-[340px] leading-relaxed"
              />
              <p className="px-4 sm:px-6 pb-3 text-[11px] text-slate-400 dark:text-slate-500">
                Teglar matn ichida #hashtag ko‘rinishida yoziladi.
              </p>
            </div>

            {/* Cover & Media Images */}
            <div className="p-4 bg-white dark:bg-[#000000] rounded-[16px] border border-slate-200/90 dark:border-[#2f3336] space-y-3 shadow-xs">
              <div className="flex items-center justify-between">
                <div className="flex items-center gap-1.5">
                  <ImageIcon className="w-4 h-4 text-[#2dd4bf]" />
                  <span className="text-xs font-bold text-slate-800 dark:text-white">
                    Muqova &amp; Illyustratsiyalar (Birinchi rasm — OG muqova bo‘ladi)
                  </span>
                </div>
                <span className="text-[11px] font-mono text-slate-400">{mediaUrls.length} / {MAX_POST_MEDIA}</span>
              </div>

              <div className="grid grid-cols-2 sm:grid-cols-4 gap-3">
                {mediaUrls.map((url, idx) => (
                  <div
                    key={url}
                    className="relative aspect-video rounded-xl overflow-hidden border border-slate-200 dark:border-[#2f3336] bg-slate-950/10"
                  >
                    {/* eslint-disable-next-line @next/next/no-img-element */}
                    <img src={url} alt={coverImageAlt || `Rasm ${idx + 1}`} className="w-full h-full object-cover" />
                    <button
                      type="button"
                      onClick={() => setMediaUrls((p) => p.filter((_, i) => i !== idx))}
                      className="absolute top-1.5 right-1.5 p-1 rounded-lg bg-black/75 text-white hover:bg-rose-600 cursor-pointer"
                    >
                      <X className="w-3 h-3" />
                    </button>
                  </div>
                ))}

                {mediaUrls.length < MAX_POST_MEDIA && (
                  <button
                    type="button"
                    disabled={isUploadingImage}
                    onClick={() => imageInputRef.current?.click()}
                    className="aspect-video rounded-xl border border-dashed border-slate-300 dark:border-[#3e4144] hover:border-[#2dd4bf] bg-slate-50 dark:bg-[#16181c] flex flex-col items-center justify-center gap-1.5 text-slate-500 hover:text-[#2dd4bf] transition-colors cursor-pointer disabled:opacity-50"
                  >
                    {isUploadingImage ? (
                      <Loader2 className="w-5 h-5 animate-spin text-[#2dd4bf]" />
                    ) : (
                      <>
                        <Paperclip className="w-4 h-4" />
                        <span className="text-[11px] font-semibold">Rasm yuklash (WebP)</span>
                      </>
                    )}
                  </button>
                )}
              </div>

              <input
                ref={imageInputRef}
                type="file"
                accept="image/jpeg,image/png,image/webp,image/gif"
                multiple
                className="hidden"
                onChange={handleImageUpload}
              />
            </div>

            {/* Video Attachment */}
            <div className="p-4 bg-white dark:bg-[#000000] rounded-[16px] border border-slate-200/90 dark:border-[#2f3336] space-y-3 shadow-xs">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div className="flex items-center gap-1.5">
                  <Film className="w-4 h-4 text-[#2dd4bf]" />
                  <span className="text-xs font-bold text-slate-800 dark:text-white">
                    Video biriktirish (MP4, MOV, WebM)
                  </span>
                </div>
                <span className="text-[11px] text-slate-400 dark:text-slate-500">
                  30s–3 daq → Shorts &amp; Post · &lt;30s yoki &gt;3 daq → Post
                </span>
              </div>

              {!video.hasVideo && (
                <button
                  type="button"
                  onClick={() => videoInputRef.current?.click()}
                  className="w-full py-6 rounded-xl border border-dashed border-slate-300 dark:border-[#3e4144] hover:border-[#2dd4bf] bg-slate-50 dark:bg-[#16181c] flex flex-col items-center justify-center gap-1.5 text-slate-500 hover:text-[#2dd4bf] transition-colors cursor-pointer"
                >
                  <VideoIcon className="w-5 h-5" />
                  <span className="text-xs font-semibold">
                    Video yuklash (Direct TUS)
                  </span>
                </button>
              )}

              <VideoAttachmentPreview
                video={video}
                onRemove={video.clearVideo}
              />

              <input
                ref={videoInputRef}
                type="file"
                accept={ACCEPTED_VIDEO_ACCEPT}
                className="hidden"
                onChange={handleVideoUpload}
              />
            </div>

            {/* Submit Bar */}
            <div className="flex items-center justify-between gap-3 pt-2">
              <button
                type="button"
                onClick={() => router.back()}
                className="px-4 py-2 rounded-xl border border-slate-200 dark:border-[#2f3336] text-xs font-semibold text-slate-600 dark:text-slate-300 hover:bg-white dark:hover:bg-[#000000] cursor-pointer"
              >
                Bekor qilish
              </button>
              <button
                type="submit"
                disabled={
                  isSubmitting ||
                  isUploadingImage ||
                  video.isUploading ||
                  (wordCount === 0 && mediaUrls.length === 0 && !video.videoUrl)
                }
                className="inline-flex items-center gap-2 px-6 py-2.5 rounded-xl bg-[#2dd4bf] hover:bg-blue-600 text-white text-xs sm:text-sm font-bold shadow-sm disabled:opacity-40 cursor-pointer transition-colors"
              >
                {isSubmitting ? (
                  <>
                    <Loader2 className="w-4 h-4 animate-spin" />
                    <span>Saqlanmoqda...</span>
                  </>
                ) : (
                  <>
                    <Sparkles className="w-4 h-4" />
                    <span>
                      {editId
                        ? "O‘zgarishlarni Saqlash"
                        : status === "draft"
                        ? "Qoralama Sifatida Saqlash"
                        : "Chop Etish & Indekslash"}
                    </span>
                  </>
                )}
              </button>
            </div>
          </div>
        </form>
      )}
    </div>
  );
}

export default function CreatePostPage() {
  return (
    <Suspense
      fallback={
        <div className="py-16 flex justify-center">
          <Loader2 className="w-6 h-6 animate-spin text-[#2dd4bf]" />
        </div>
      }
    >
      <StudioEditorWorkspace />
    </Suspense>
  );
}
