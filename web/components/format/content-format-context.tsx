"use client";

import React, { createContext, useContext, useMemo, useCallback } from "react";
import { HighlightText, getSearchHighlightRegex } from "@/lib/highlight";
import {
  decodeHtmlEntities,
  stripHtmlToCleanText,
  createExcerpt,
  toCompactNumber,
} from "./format-utils";

export {
  decodeHtmlEntities,
  stripHtmlToCleanText,
  createExcerpt,
  toCompactNumber,
};

/**
 * Configuration options for content formatting
 */
export interface FormatOptions {
  searchQuery?: string;
  className?: string;
  maxLength?: number;
  lineClamp?: 1 | 2 | 3 | 4 | 5 | 6;
  preserveFormatting?: boolean;
}

export interface ContentFormatContextValue {
  /**
   * Safely render full rich content (HTML/Markdown) with styling, sanitized against XSS
   */
  format: (content: string, options?: FormatOptions) => React.ReactNode;

  /**
   * Strip all HTML tags and unescape entities, returning pure plain text
   */
  stripHtml: (content: string) => string;

  /**
   * Generate a clean preview/excerpt of text at word boundaries with ellipsis
   */
  getExcerpt: (content: string, maxLength?: number) => string;

  /**
   * Highlight search keywords inside plain text
   */
  highlight: (text: string, query?: string, className?: string) => React.ReactNode;

  /**
   * Format compact numbers (e.g. 1500 -> "1.5K", 2300000 -> "2.3M")
   */
  formatCompactNumber: (count: number) => string;
}

const HAS_HTML_REGEX = /<[a-z][\s\S]*>/i;
const HAS_LINKABLE_TEXT_REGEX =
  /\[[^\[\]\n]+\]\([^\s\)\n]+\)|(?:https?:\/\/|www\.)[^\s<>\[\]]+/i;
const BARE_URL_CANDIDATE_REGEX =
  /^[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+(?:[/:?#][^\s]*)?$/;
const TRAILING_PUNCT_REGEX = /[.,;:!?]+$/;
const INLINE_LINK_TOKEN_REGEX =
  /\[([^\[\]\n]+)\]\(([^\s\)\n]+)\)|((?:https?:\/\/|www\.)[^\s<>\[\]]+)/gi;

function escapeHtmlText(text: string): string {
  return text
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

/**
 * Normalizes user-entered or pasted external URLs (`geters.uz` -> `https://geters.uz`)
 * and rejects placeholders (`https://`) or unsafe schemes (`javascript:`, `data:`).
 */
export function normalizeExternalUrl(raw: string): string | null {
  let cleaned = (raw || "").trim().replace(TRAILING_PUNCT_REGEX, "");
  if (!cleaned.includes("(")) {
    cleaned = cleaned.replace(/\)+$/, "");
  }
  cleaned = cleaned.trim();
  if (!cleaned) return null;

  if (cleaned.includes("://")) {
    try {
      const parsed = new URL(cleaned);
      const scheme = parsed.protocol.toLowerCase();
      if (scheme !== "http:" && scheme !== "https:") return null;
      const host = parsed.hostname.trim();
      if (!host || (!host.includes(".") && host !== "localhost")) return null;
      return parsed.toString();
    } catch {
      return null;
    }
  }

  if (cleaned.includes(":") || !BARE_URL_CANDIDATE_REGEX.test(cleaned)) {
    return null;
  }

  try {
    const parsed = new URL(`https://${cleaned}`);
    const host = parsed.hostname.trim();
    if (!host || !host.includes(".")) return null;
    return parsed.toString();
  } catch {
    return null;
  }
}

function linkifyPlainTextToFragment(
  doc: Document,
  text: string
): DocumentFragment | null {
  INLINE_LINK_TOKEN_REGEX.lastIndex = 0;
  if (!INLINE_LINK_TOKEN_REGEX.test(text)) return null;
  INLINE_LINK_TOKEN_REGEX.lastIndex = 0;

  const fragment = doc.createDocumentFragment();
  let lastIndex = 0;
  let match: RegExpExecArray | null;

  while ((match = INLINE_LINK_TOKEN_REGEX.exec(text)) !== null) {
    if (match.index > lastIndex) {
      fragment.appendChild(
        doc.createTextNode(text.slice(lastIndex, match.index))
      );
    }

    if (match[1] !== undefined && match[2] !== undefined) {
      const label = match[1].trim();
      const normalized = normalizeExternalUrl(match[2]);
      if (normalized && label) {
        const a = doc.createElement("a");
        a.setAttribute("href", normalized);
        a.setAttribute("target", "_blank");
        a.setAttribute("rel", "noopener noreferrer nofollow");
        a.textContent = label;
        fragment.appendChild(a);
      } else {
        fragment.appendChild(doc.createTextNode(label || match[0]));
      }
    } else if (match[3] !== undefined) {
      let bare = match[3];
      let trailing = "";
      const punctMatch = bare.match(TRAILING_PUNCT_REGEX);
      if (punctMatch) {
        trailing = punctMatch[0];
        bare = bare.slice(0, bare.length - trailing.length);
      }
      if (bare.endsWith(")") && !bare.includes("(")) {
        trailing = `)${trailing}`;
        bare = bare.slice(0, -1);
      }
      const normalized = normalizeExternalUrl(bare);
      if (normalized) {
        const a = doc.createElement("a");
        a.setAttribute("href", normalized);
        a.setAttribute("target", "_blank");
        a.setAttribute("rel", "noopener noreferrer nofollow");
        a.textContent = bare;
        fragment.appendChild(a);
      } else {
        fragment.appendChild(doc.createTextNode(bare));
      }
      if (trailing) {
        fragment.appendChild(doc.createTextNode(trailing));
      }
    }

    lastIndex = INLINE_LINK_TOKEN_REGEX.lastIndex;
  }

  if (lastIndex < text.length) {
    fragment.appendChild(doc.createTextNode(text.slice(lastIndex)));
  }
  return fragment;
}

function linkifySsrTextSegment(segment: string): string {
  return segment.replace(
    INLINE_LINK_TOKEN_REGEX,
    (full, mdLabel?: string, mdUrl?: string, bareUrl?: string) => {
      if (mdLabel !== undefined && mdUrl !== undefined) {
        const label = mdLabel.trim();
        const normalized = normalizeExternalUrl(mdUrl);
        if (!normalized) return escapeHtmlText(label || full);
        return `<a href="${escapeHtmlText(normalized)}" target="_blank" rel="noopener noreferrer nofollow">${escapeHtmlText(label || normalized)}</a>`;
      }
      if (bareUrl !== undefined) {
        let bare = bareUrl;
        let trailing = "";
        const punctMatch = bare.match(TRAILING_PUNCT_REGEX);
        if (punctMatch) {
          trailing = punctMatch[0];
          bare = bare.slice(0, bare.length - trailing.length);
        }
        if (bare.endsWith(")") && !bare.includes("(")) {
          trailing = `)${trailing}`;
          bare = bare.slice(0, -1);
        }
        const normalized = normalizeExternalUrl(bare);
        if (!normalized) return full;
        return `<a href="${escapeHtmlText(normalized)}" target="_blank" rel="noopener noreferrer nofollow">${escapeHtmlText(bare)}</a>${trailing}`;
      }
      return full;
    }
  );
}

/**
 * Client-side DOM Sanitizer for rich HTML
 */
function sanitizeHtmlSafe(html: string, searchQuery?: string): string {
  if (!html) return "";
  if (typeof window === "undefined") {
    // Robust server-side regex strip of dangerous tags, unquoted/quoted event handlers, and javascript: schemes
    const cleaned = html
      .replace(
        /<\/?(script|iframe|object|embed|svg|style|link|meta|base|form|input|button)\b[^>]*>/gi,
        ""
      )
      .replace(/\s+on[a-z0-9_-]+(\s*=\s*("[^"]*"|'[^']*'|[^\s>]+))?/gi, "")
      .replace(/href\s*=\s*(['"])\s*javascript:[^'"]*\1/gi, 'href="#"');

    // Convert Markdown/bare links only in text segments outside HTML tags & <a>/<code>/<pre>
    let insideProtectedTag = 0;
    return cleaned
      .split(/(<[^>]+>)/g)
      .map((part) => {
        if (!part) return "";
        if (part.startsWith("<")) {
          if (/^<(a|code|pre)\b/i.test(part) && !part.endsWith("/>")) {
            insideProtectedTag++;
          } else if (/^<\/(a|code|pre)\b/i.test(part) && insideProtectedTag > 0) {
            insideProtectedTag--;
          }
          return part;
        }
        return insideProtectedTag > 0 ? part : linkifySsrTextSegment(part);
      })
      .join("");
  }

  try {
    const parser = new DOMParser();
    const doc = parser.parseFromString(html, "text/html");

    const allowedTags = new Set([
      "h2",
      "h3",
      "h4",
      "p",
      "div",
      "blockquote",
      "pre",
      "code",
      "mark",
      "strong",
      "b",
      "em",
      "i",
      "s",
      "del",
      "ul",
      "ol",
      "li",
      "a",
      "br",
      "span",
      "img",
      "table",
      "thead",
      "tbody",
      "tr",
      "th",
      "td",
      "hr",
    ]);

    const safeClassRegex =
      /^(?:language-[a-z0-9_-]{1,32}|hljs(?:-[a-z0-9_-]{1,32})?|bg-amber-[a-z0-9\/_-]{1,32})$/i;

    const cleanNode = (node: Node) => {
      const children = Array.from(node.childNodes);
      for (const child of children) {
        if (child.nodeType === Node.ELEMENT_NODE) {
          const el = child as HTMLElement;
          const tagName = el.tagName.toLowerCase();

          if (!allowedTags.has(tagName)) {
            while (el.firstChild) {
              node.insertBefore(el.firstChild, el);
            }
            node.removeChild(el);
            continue;
          }

          if (
            (tagName === "p" || tagName === "div") &&
            !el.textContent?.trim() &&
            !el.querySelector("br")
          ) {
            el.appendChild(doc.createElement("br"));
          }

          const attrs = Array.from(el.attributes);
          for (const attr of attrs) {
            const attrName = attr.name.toLowerCase();
            if (
              tagName === "a" &&
              (attrName === "href" || attrName === "title")
            ) {
              if (attrName === "href") {
                const safeHref = normalizeExternalUrl(attr.value) ||
                  (/^(\/(?!\/)[^\s]*|#[a-zA-Z0-9_-]{1,120}|mailto:[^\s@]+@[^\s@]+\.[^\s@]+)$/.test(
                    attr.value.trim()
                  )
                    ? attr.value.trim()
                    : null);
                if (!safeHref) {
                  el.removeAttribute(attr.name);
                } else {
                  el.setAttribute("href", safeHref);
                  const isInternal =
                    safeHref.startsWith("#") ||
                    (safeHref.startsWith("/") && !safeHref.startsWith("//")) ||
                    /^(?:https?:\/\/)?(?:www\.)?geters\.uz(?:\/|$)/i.test(safeHref);
                  if (isInternal) {
                    el.removeAttribute("target");
                    el.removeAttribute("rel");
                  } else {
                    el.setAttribute("target", "_blank");
                    el.setAttribute("rel", "noopener noreferrer nofollow");
                  }
                }
              }
            } else if (
              tagName === "img" &&
              (attrName === "src" ||
                attrName === "alt" ||
                attrName === "title" ||
                attrName === "width" ||
                attrName === "height" ||
                attrName === "loading")
            ) {
              if (attrName === "src") {
                const safeSrc = normalizeExternalUrl(attr.value);
                if (!safeSrc) {
                  el.removeAttribute(attr.name);
                } else {
                  el.setAttribute("src", safeSrc);
                }
              }
            } else if (
              attrName === "class" &&
              (tagName === "mark" || tagName === "pre" || tagName === "code")
            ) {
              const safeClasses = attr.value
                .split(/\s+/)
                .filter((c) => safeClassRegex.test(c));
              if (safeClasses.length > 0) {
                el.setAttribute("class", safeClasses.join(" "));
              } else {
                el.removeAttribute("class");
              }
            } else {
              el.removeAttribute(attr.name);
            }
          }

          cleanNode(child);
        }
      }
    };

    cleanNode(doc.body);

    // Linkify Markdown `[label](url)` and bare URLs in text nodes outside <a>/<code>/<pre>
    if (HAS_LINKABLE_TEXT_REGEX.test(doc.body.textContent || "")) {
      const linkWalker = doc.createTreeWalker(
        doc.body,
        NodeFilter.SHOW_TEXT,
        null
      );
      const candidateTextNodes: Text[] = [];
      while (linkWalker.nextNode()) {
        const tn = linkWalker.currentNode as Text;
        const parentEl = tn.parentElement;
        if (parentEl && parentEl.closest("a, code, pre")) continue;
        if (tn.nodeValue && HAS_LINKABLE_TEXT_REGEX.test(tn.nodeValue)) {
          candidateTextNodes.push(tn);
        }
      }
      for (const tn of candidateTextNodes) {
        if (!tn.nodeValue) continue;
        const frag = linkifyPlainTextToFragment(doc, tn.nodeValue);
        if (frag) {
          tn.parentNode?.replaceChild(frag, tn);
        }
      }
    }

    // Apply search query highlight if present
    if (searchQuery && searchQuery.trim()) {
      const regex = getSearchHighlightRegex(searchQuery);
      if (regex) {
        const walker = doc.createTreeWalker(
          doc.body,
          NodeFilter.SHOW_TEXT,
          null
        );
        const textNodes: Text[] = [];
        while (walker.nextNode()) {
          textNodes.push(walker.currentNode as Text);
        }

        for (const textNode of textNodes) {
          if (!textNode.nodeValue) continue;
          regex.lastIndex = 0;
          if (!regex.test(textNode.nodeValue)) continue;

          regex.lastIndex = 0;
          const parts = textNode.nodeValue.split(regex);
          const fragment = doc.createDocumentFragment();

          for (const part of parts) {
            if (!part) continue;
            regex.lastIndex = 0;
            if (regex.test(part)) {
              const mark = doc.createElement("mark");
              mark.className =
                "bg-amber-300/40 dark:bg-amber-400/30 text-amber-950 dark:text-amber-100 font-semibold px-1 py-0.5 rounded ring-1 ring-amber-400/40 inline-block";
              mark.textContent = part;
              fragment.appendChild(mark);
            } else {
              fragment.appendChild(doc.createTextNode(part));
            }
          }

          textNode.parentNode?.replaceChild(fragment, textNode);
        }
      }
    }

    return doc.body.innerHTML;
  } catch {
    return escapeHtmlText(html);
  }
}

/**
 * Universal content formatting utility instance (can be imported directly anywhere)
 */
export const contentFormat = {
  stripHtml: stripHtmlToCleanText,
  getExcerpt: createExcerpt,
  decodeEntities: decodeHtmlEntities,
  formatCompactNumber: toCompactNumber,
  sanitizeHtml: sanitizeHtmlSafe,
};

const ContentFormatContext = createContext<ContentFormatContextValue | null>(
  null
);

export function ContentFormatProvider({
  children,
}: {
  children: React.ReactNode;
}) {
  const stripHtml = useCallback((content: string) => {
    return stripHtmlToCleanText(content);
  }, []);

  const getExcerpt = useCallback((content: string, maxLength?: number) => {
    return createExcerpt(content, maxLength);
  }, []);

  const highlight = useCallback(
    (text: string, query?: string, className?: string) => {
      return <HighlightText text={text} query={query} className={className} />;
    },
    []
  );

  const formatCompactNumber = useCallback((count: number) => {
    return toCompactNumber(count);
  }, []);

  const format = useCallback(
    (content: string, options?: FormatOptions) => {
      if (!content) return null;
      const isHtml = HAS_HTML_REGEX.test(content);
      const hasLinksInPlain = !isHtml && HAS_LINKABLE_TEXT_REGEX.test(content);

      if (!isHtml && !hasLinksInPlain) {
        return (
          <p
            className={`whitespace-pre-wrap break-words leading-relaxed ${options?.className || ""}`}
          >
            <HighlightText text={content} query={options?.searchQuery} />
          </p>
        );
      }

      const normalizedInput = isHtml
        ? content
        : `<p>${escapeHtmlText(content).replace(/\r?\n/g, "<br />")}</p>`;
      const sanitized = sanitizeHtmlSafe(normalizedInput, options?.searchQuery);

      return (
        <div
          className={`rich-content prose prose-slate dark:prose-invert max-w-none leading-relaxed text-slate-800 dark:text-slate-200
            [&_b]:font-bold [&_b]:text-slate-900 [&_b]:dark:text-slate-100
            [&_strong]:font-bold [&_strong]:text-slate-900 [&_strong]:dark:text-slate-100
            [&_i]:italic [&_em]:italic
            [&_s]:line-through [&_del]:line-through
            [&_h2]:text-base [&_h2]:sm:text-lg [&_h2]:font-bold [&_h2]:text-slate-950 [&_h2]:dark:text-slate-50 [&_h2]:mt-2.5 [&_h2]:mb-1.5
            [&_h3]:text-sm [&_h3]:sm:text-base [&_h3]:font-semibold [&_h3]:text-slate-900 [&_h3]:dark:text-slate-100 [&_h3]:mt-2 [&_h3]:mb-1
            [&_blockquote]:border-l-2 [&_blockquote]:border-slate-300 [&_blockquote]:dark:border-slate-700 [&_blockquote]:pl-3.5 [&_blockquote]:my-2 [&_blockquote]:italic [&_blockquote]:text-slate-600 [&_blockquote]:dark:text-slate-400 [&_blockquote]:bg-slate-50/60 [&_blockquote]:dark:bg-slate-800/30 [&_blockquote]:py-1 [&_blockquote]:rounded-r
            [&_pre]:font-mono [&_pre]:text-[12px] [&_pre]:bg-slate-900 [&_pre]:dark:bg-black [&_pre]:text-slate-100 [&_pre]:border [&_pre]:border-slate-800 [&_pre]:rounded-lg [&_pre]:px-3.5 [&_pre]:py-2.5 [&_pre]:my-2 [&_pre]:overflow-x-auto
            [&_code]:font-mono [&_code]:text-[12px] [&_code]:px-1.5 [&_code]:py-0.5 [&_code]:rounded [&_code]:bg-slate-100 [&_code]:dark:bg-slate-800 [&_code]:text-slate-800 [&_code]:dark:text-slate-200 [&_code]:border [&_code]:border-slate-200/80 [&_code]:dark:border-slate-700
            [&_pre_code]:bg-transparent [&_pre_code]:dark:bg-transparent [&_pre_code]:border-0 [&_pre_code]:p-0 [&_pre_code]:text-inherit
            [&_mark]:bg-amber-100 [&_mark]:dark:bg-amber-950/60 [&_mark]:text-amber-950 [&_mark]:dark:text-amber-200 [&_mark]:px-1 [&_mark]:py-0.5 [&_mark]:rounded
            [&_ul]:list-disc [&_ul]:list-inside [&_ul]:my-1.5 [&_ul]:space-y-0.5
            [&_ol]:list-decimal [&_ol]:list-inside [&_ol]:my-1.5 [&_ol]:space-y-0.5
            [&_p]:my-1 [&_p]:min-h-[1.5em]
            [&_div]:min-h-[1.5em]
            [&_p:empty]:min-h-[1.5em]
            [&_div:empty]:min-h-[1.5em]
            [&_a]:text-blue-600 [&_a]:dark:text-[#2dd4bf] [&_a]:underline [&_a]:underline-offset-2 hover:[&_a]:opacity-80
            ${options?.className || ""}`}
          dangerouslySetInnerHTML={{ __html: sanitized }}
        />
      );
    },
    []
  );

  const value = useMemo<ContentFormatContextValue>(
    () => ({
      format,
      stripHtml,
      getExcerpt,
      highlight,
      formatCompactNumber,
    }),
    [format, stripHtml, getExcerpt, highlight, formatCompactNumber]
  );

  return (
    <ContentFormatContext.Provider value={value}>
      {children}
    </ContentFormatContext.Provider>
  );
}

/**
 * Senior hook to access content formatting anywhere in the React tree.
 * Gracefully falls back to pure utility methods if used outside Provider!
 */
export function useContentFormat(): ContentFormatContextValue {
  const ctx = useContext(ContentFormatContext);
  if (ctx) return ctx;

  // Graceful standalone fallback (can be used anywhere without crashing)
  return {
    format: (content: string, options?: FormatOptions) => {
      const isHtml = HAS_HTML_REGEX.test(content);
      const hasLinksInPlain = !isHtml && HAS_LINKABLE_TEXT_REGEX.test(content);
      if (!isHtml && !hasLinksInPlain) {
        return <HighlightText text={content} query={options?.searchQuery} />;
      }
      const normalizedInput = isHtml
        ? content
        : `<p>${escapeHtmlText(content).replace(/\r?\n/g, "<br />")}</p>`;
      const sanitized = sanitizeHtmlSafe(normalizedInput, options?.searchQuery);
      return (
        <div
          className={`rich-content [&_a]:text-blue-600 [&_a]:dark:text-[#2dd4bf] [&_a]:underline [&_a]:underline-offset-2 hover:[&_a]:opacity-80 ${options?.className || ""}`}
          dangerouslySetInnerHTML={{ __html: sanitized }}
        />
      );
    },
    stripHtml: stripHtmlToCleanText,
    getExcerpt: createExcerpt,
    highlight: (text: string, query?: string, className?: string) => (
      <HighlightText text={text} query={query} className={className} />
    ),
    formatCompactNumber: toCompactNumber,
  };
}

/**
 * Reusable <FormattedContent /> Component
 * Safely renders rich HTML or plain text with styling and optional search highlights
 */
export function FormattedContent({
  content,
  className = "",
  searchQuery,
}: {
  content: string;
  className?: string;
  searchQuery?: string;
}) {
  const { format } = useContentFormat();
  return format(content, { className, searchQuery });
}

/**
 * Reusable <ContentPreview /> Component
 * Ideal for cards, explore feeds, search results, and notification items.
 * Guaranteed to NEVER leak raw HTML tags (e.g. <p><em>) to the UI!
 */
export function ContentPreview({
  content,
  lineClamp,
  maxLength,
  searchQuery,
  className = "",
}: {
  content: string;
  lineClamp?: 1 | 2 | 3 | 4 | 5 | 6;
  maxLength?: number;
  searchQuery?: string;
  className?: string;
}) {
  const { stripHtml, getExcerpt, highlight } = useContentFormat();

  const cleanText = useMemo(() => {
    if (maxLength && maxLength > 0) {
      return getExcerpt(content, maxLength);
    }
    return stripHtml(content);
  }, [content, maxLength, getExcerpt, stripHtml]);

  const clampClass = lineClamp
    ? lineClamp === 1
      ? "line-clamp-1"
      : lineClamp === 2
      ? "line-clamp-2"
      : lineClamp === 3
      ? "line-clamp-3"
      : lineClamp === 4
      ? "line-clamp-4"
      : lineClamp === 5
      ? "line-clamp-5"
      : "line-clamp-6"
    : "";

  return (
    <p
      className={`break-words leading-relaxed text-slate-600 dark:text-slate-300 ${clampClass} ${className}`}
    >
      {highlight(cleanText, searchQuery)}
    </p>
  );
}
