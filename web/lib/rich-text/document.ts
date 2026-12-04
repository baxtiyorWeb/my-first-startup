import { z } from "zod";

const BASIC_ENTITIES: Record<string, string> = {
  "&amp;": "&",
  "&lt;": "<",
  "&gt;": ">",
  "&quot;": '"',
  "&#39;": "'",
  "&apos;": "'",
  "&nbsp;": " ",
  "&hellip;": "…",
  "&mdash;": "—",
  "&ndash;": "–",
  "&bull;": "•",
};

function decodeHtmlEntities(str: string): string {
  if (!str || !str.includes("&")) return str;
  return str.replace(/&(?:[a-z\d]+|#\d+|#x[a-f\d]+);/gi, (match) => {
    const lower = match.toLowerCase();
    if (BASIC_ENTITIES[lower]) return BASIC_ENTITIES[lower];
    if (match.startsWith("&#") && !match.startsWith("&#x")) {
      const code = parseInt(match.slice(2, -1), 10);
      if (!isNaN(code) && code > 0 && code < 65536) return String.fromCharCode(code);
    }
    if (match.startsWith("&#x") || match.startsWith("&#X")) {
      const code = parseInt(match.slice(3, -1), 16);
      if (!isNaN(code) && code > 0 && code < 65536) return String.fromCharCode(code);
    }
    return match;
  });
}

export const RICH_TEXT_VERSION = 1 as const;
export const MAX_RICH_TEXT_CHARS = 100_000;

export const RICH_INLINE_MARKS = [
  "bold",
  "italic",
  "code",
  "strike",
  "highlight",
] as const;

export type RichInlineMark = (typeof RICH_INLINE_MARKS)[number];

export interface RichTextSpan {
  text: string;
  marks?: RichInlineMark[];
  href?: string;
}

export type RichTextBlock =
  | { type: "paragraph"; spans: RichTextSpan[] }
  | { type: "heading"; level: 2 | 3; spans: RichTextSpan[] }
  | { type: "blockquote"; spans: RichTextSpan[] }
  | { type: "bullet_list"; items: RichTextSpan[][] }
  | { type: "ordered_list"; items: RichTextSpan[][] }
  | { type: "code_block"; code: string };

export interface RichTextDocumentV1 {
  version: 1;
  blocks: RichTextBlock[];
}

const BARE_URL_CANDIDATE_REGEX =
  /^[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+(?:[/:?#][^\s]*)?$/;
const TRAILING_PUNCT_REGEX = /[.,;:!?]+$/;
const SAFE_RELATIVE_HREF_REGEX = /^\/(?!\/)[^\s]*$/;

/**
 * Validates and normalizes link targets for both Web and Mobile.
 * Allows http(s), mailto, internal `/path` (excluding `//`), and `#anchor`.
 * Auto-prepends `https://` for bare domains (`geters.uz` -> `https://geters.uz`).
 * Rejects empty placeholders (`https://`) and dangerous schemes (`javascript:`, `data:`, `vbscript:`).
 */
export function normalizeSafeHref(raw: string | null | undefined): string | null {
  if (!raw) return null;
  let cleaned = raw.trim().replace(TRAILING_PUNCT_REGEX, "");
  if (!cleaned.includes("(")) {
    cleaned = cleaned.replace(/\)+$/, "");
  }
  cleaned = cleaned.trim();
  if (!cleaned) return null;

  if (cleaned.startsWith("#")) {
    return /^#[a-zA-Z0-9_-]{1,120}$/.test(cleaned) ? cleaned : null;
  }

  if (SAFE_RELATIVE_HREF_REGEX.test(cleaned)) {
    return cleaned;
  }

  if (/^mailto:/i.test(cleaned)) {
    const emailPart = cleaned.slice(7).trim();
    return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(emailPart)
      ? `mailto:${emailPart}`
      : null;
  }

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

export function isInternalHref(href: string): boolean {
  if (href.startsWith("#") || (href.startsWith("/") && !href.startsWith("//"))) {
    return true;
  }
  try {
    const parsed = new URL(href);
    const host = parsed.hostname.toLowerCase();
    return host === "geters.uz" || host === "www.geters.uz";
  } catch {
    return false;
  }
}

const RichInlineMarkSchema = z.enum(RICH_INLINE_MARKS);

const RichTextSpanSchema: z.ZodType<RichTextSpan> = z
  .object({
    text: z.string().max(50_000),
    marks: z.array(RichInlineMarkSchema).max(5).optional(),
    href: z.string().max(2048).optional(),
  })
  .superRefine((span, ctx) => {
    if (span.href !== undefined && normalizeSafeHref(span.href) === null) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        path: ["href"],
        message: "Havola manzili yaroqsiz yoki xavfli sxemaga ega",
      });
    }
  })
  .transform((span) => {
    const cleanMarks = span.marks?.length
      ? Array.from(new Set(span.marks))
      : undefined;
    const cleanHref = span.href ? normalizeSafeHref(span.href) ?? undefined : undefined;
    return {
      text: span.text,
      ...(cleanMarks ? { marks: cleanMarks } : {}),
      ...(cleanHref ? { href: cleanHref } : {}),
    };
  });

const RichTextBlockSchema: z.ZodType<RichTextBlock> = z.discriminatedUnion(
  "type",
  [
    z.object({
      type: z.literal("paragraph"),
      spans: z.array(RichTextSpanSchema).max(120),
    }),
    z.object({
      type: z.literal("heading"),
      level: z.union([z.literal(2), z.literal(3)]),
      spans: z.array(RichTextSpanSchema).max(60),
    }),
    z.object({
      type: z.literal("blockquote"),
      spans: z.array(RichTextSpanSchema).max(120),
    }),
    z.object({
      type: z.literal("bullet_list"),
      items: z.array(z.array(RichTextSpanSchema).max(80)).max(120),
    }),
    z.object({
      type: z.literal("ordered_list"),
      items: z.array(z.array(RichTextSpanSchema).max(80)).max(120),
    }),
    z.object({
      type: z.literal("code_block"),
      code: z.string().max(50_000),
    }),
  ]
);

export const RichTextDocumentSchema: z.ZodType<RichTextDocumentV1> = z
  .object({
    version: z.literal(1),
    blocks: z.array(RichTextBlockSchema).max(400),
  })
  .superRefine((doc, ctx) => {
    const plain = documentToPlainText(doc);
    if (plain.length > MAX_RICH_TEXT_CHARS) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        path: ["blocks"],
        message: `Kontent ${MAX_RICH_TEXT_CHARS} belgidan oshmasligi kerak`,
      });
    }
  });

function escapeHtml(value: string): string {
  return value
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function sameMarksAndHref(a: RichTextSpan, b: RichTextSpan): boolean {
  if ((a.href || "") !== (b.href || "")) return false;
  const ma = a.marks ? [...a.marks].sort() : [];
  const mb = b.marks ? [...b.marks].sort() : [];
  if (ma.length !== mb.length) return false;
  for (let i = 0; i < ma.length; i++) {
    if (ma[i] !== mb[i]) return false;
  }
  return true;
}

export function normalizeSpans(spans: RichTextSpan[]): RichTextSpan[] {
  const result: RichTextSpan[] = [];
  for (const rawSpan of spans) {
    if (!rawSpan.text) continue;
    const cleanMarks = rawSpan.marks?.length
      ? (Array.from(new Set(rawSpan.marks)).sort() as RichInlineMark[])
      : undefined;
    const cleanHref = rawSpan.href
      ? normalizeSafeHref(rawSpan.href) ?? undefined
      : undefined;
    const normalized: RichTextSpan = {
      text: rawSpan.text,
      ...(cleanMarks ? { marks: cleanMarks } : {}),
      ...(cleanHref ? { href: cleanHref } : {}),
    };

    const prev = result[result.length - 1];
    if (prev && sameMarksAndHref(prev, normalized)) {
      prev.text += normalized.text;
    } else {
      result.push(normalized);
    }
  }
  return result;
}

function renderSpanHtml(span: RichTextSpan): string {
  if (!span.text) return "";
  let rendered = escapeHtml(span.text).replace(/\r?\n/g, "<br />");
  const marks = span.marks ?? [];

  if (marks.includes("code")) rendered = `<code>${rendered}</code>`;
  if (marks.includes("bold")) rendered = `<b>${rendered}</b>`;
  if (marks.includes("italic")) rendered = `<i>${rendered}</i>`;
  if (marks.includes("strike")) rendered = `<s>${rendered}</s>`;
  if (marks.includes("highlight")) rendered = `<mark>${rendered}</mark>`;

  if (span.href) {
    const safeHref = normalizeSafeHref(span.href);
    if (safeHref) {
      const attrs = isInternalHref(safeHref)
        ? `href="${escapeHtml(safeHref)}"`
        : `href="${escapeHtml(safeHref)}" target="_blank" rel="noopener noreferrer nofollow"`;
      rendered = `<a ${attrs}>${rendered}</a>`;
    }
  }
  return rendered;
}

function renderSpansHtml(spans: RichTextSpan[]): string {
  const normalized = normalizeSpans(spans);
  if (normalized.length === 0) return "<br />";
  return normalized.map(renderSpanHtml).join("") || "<br />";
}

/**
 * Deterministic semantic HTML serialization shared across Web Editor,
 * Backend persistence, and Flutter Mobile parity tests.
 */
export function renderDocumentToHtml(doc: RichTextDocumentV1): string {
  if (!doc || !Array.isArray(doc.blocks) || doc.blocks.length === 0) {
    return "";
  }

  const parts: string[] = [];
  for (const block of doc.blocks) {
    switch (block.type) {
      case "heading": {
        const tag = block.level === 3 ? "h3" : "h2";
        const inner = normalizeSpans(block.spans).map(renderSpanHtml).join("");
        if (inner.trim()) {
          parts.push(`<${tag}>${inner}</${tag}>`);
        }
        break;
      }
      case "paragraph": {
        parts.push(`<p>${renderSpansHtml(block.spans)}</p>`);
        break;
      }
      case "blockquote": {
        const inner = renderSpansHtml(block.spans);
        if (inner !== "<br />") {
          parts.push(`<blockquote>${inner}</blockquote>`);
        }
        break;
      }
      case "bullet_list": {
        const lis = block.items
          .map((item) => `<li>${normalizeSpans(item).map(renderSpanHtml).join("")}</li>`)
          .join("");
        if (lis) parts.push(`<ul>${lis}</ul>`);
        break;
      }
      case "ordered_list": {
        const lis = block.items
          .map((item) => `<li>${normalizeSpans(item).map(renderSpanHtml).join("")}</li>`)
          .join("");
        if (lis) parts.push(`<ol>${lis}</ol>`);
        break;
      }
      case "code_block": {
        const code = (block.code || "").replace(/\r\n/g, "\n");
        if (code.trim().length > 0) {
          parts.push(`<pre><code>${escapeHtml(code)}</code></pre>`);
        }
        break;
      }
    }
  }

  return parts.join("\n");
}

export function documentToPlainText(doc: RichTextDocumentV1): string {
  if (!doc || !Array.isArray(doc.blocks)) return "";
  return doc.blocks
    .map((block) => {
      switch (block.type) {
        case "heading":
        case "paragraph":
        case "blockquote":
          return block.spans.map((s) => s.text).join("");
        case "bullet_list":
        case "ordered_list":
          return block.items
            .map((item) => item.map((s) => s.text).join(""))
            .join("\n");
        case "code_block":
          return block.code;
      }
    })
    .filter((s) => s.length > 0)
    .join("\n\n")
    .trim();
}

const HAS_HTML_TAGS_REGEX = /<(?:h[1-6]|p|div|blockquote|pre|code|ul|ol|li|b|strong|i|em|s|del|mark|a|br)\b[^>]*>/i;

const INLINE_MD_OR_URL_PATTERN =
  String.raw`(\*\*[^*\n]+?\*\*)|(?<!\*)(\*[^*\n]+?\*)(?!\*)|(` +
  "`[^`\\n]+?`)" +
  String.raw`|(~~[^~\n]+?~~)|(\[[^[\]\n]+\]\([^\s)\n]+\))|((?:https?:\/\/|www\.)[^\s<>[\]]+)`;

function parseInlineMarkdownToSpans(
  text: string,
  inheritedMarks: RichInlineMark[] = [],
  inheritedHref?: string
): RichTextSpan[] {
  if (!text) return [];
  const regex = new RegExp(INLINE_MD_OR_URL_PATTERN, "gi");
  const out: RichTextSpan[] = [];
  let lastIndex = 0;
  let match: RegExpExecArray | null;

  while ((match = regex.exec(text)) !== null) {
    if (match.index > lastIndex) {
      out.push({
        text: text.slice(lastIndex, match.index),
        ...(inheritedMarks.length ? { marks: inheritedMarks } : {}),
        ...(inheritedHref ? { href: inheritedHref } : {}),
      });
    }

    const full = match[0];
    if (match[1]) {
      out.push(
        ...parseInlineMarkdownToSpans(
          full.slice(2, -2),
          [...inheritedMarks, "bold"],
          inheritedHref
        )
      );
    } else if (match[2]) {
      out.push(
        ...parseInlineMarkdownToSpans(
          full.slice(1, -1),
          [...inheritedMarks, "italic"],
          inheritedHref
        )
      );
    } else if (match[3]) {
      out.push({
        text: full.slice(1, -1),
        marks: [...inheritedMarks, "code"],
        ...(inheritedHref ? { href: inheritedHref } : {}),
      });
    } else if (match[4]) {
      out.push(
        ...parseInlineMarkdownToSpans(
          full.slice(2, -2),
          [...inheritedMarks, "strike"],
          inheritedHref
        )
      );
    } else if (match[5]) {
      const m = /^\[([^\[\]]+)\]\(([^\s\)]+)\)$/.exec(full);
      const label = (m?.[1] || "").trim();
      const normalized = normalizeSafeHref(m?.[2]);
      if (normalized && label) {
        out.push({
          text: label,
          ...(inheritedMarks.length ? { marks: inheritedMarks } : {}),
          href: normalized,
        });
      } else {
        out.push({
          text: label || full,
          ...(inheritedMarks.length ? { marks: inheritedMarks } : {}),
          ...(inheritedHref ? { href: inheritedHref } : {}),
        });
      }
    } else if (match[6]) {
      let bare = full;
      let trailing = "";
      const punct = bare.match(TRAILING_PUNCT_REGEX);
      if (punct) {
        trailing = punct[0];
        bare = bare.slice(0, bare.length - trailing.length);
      }
      if (bare.endsWith(")") && !bare.includes("(")) {
        trailing = `)${trailing}`;
        bare = bare.slice(0, -1);
      }
      const normalized = normalizeSafeHref(bare);
      if (normalized) {
        out.push({
          text: bare,
          ...(inheritedMarks.length ? { marks: inheritedMarks } : {}),
          href: normalized,
        });
      } else {
        out.push({ text: bare });
      }
      if (trailing) {
        out.push({ text: trailing });
      }
    }

    lastIndex = regex.lastIndex;
  }

  if (lastIndex < text.length) {
    out.push({
      text: text.slice(lastIndex),
      ...(inheritedMarks.length ? { marks: inheritedMarks } : {}),
      ...(inheritedHref ? { href: inheritedHref } : {}),
    });
  }

  return normalizeSpans(out);
}

interface HtmlStyleFrame {
  tag: string;
  marks: RichInlineMark[];
  href?: string;
}

function parseInlineHtmlFragment(fragment: string): RichTextSpan[] {
  const spans: RichTextSpan[] = [];
  const stack: HtmlStyleFrame[] = [];
  const tokenRegex = /<[^>]+>|[^<]+/g;
  let match: RegExpExecArray | null;

  const currentMarks = (): RichInlineMark[] => {
    const s = new Set<RichInlineMark>();
    for (const f of stack) {
      for (const m of f.marks) s.add(m);
    }
    return Array.from(s);
  };

  const currentHref = (): string | undefined => {
    for (let i = stack.length - 1; i >= 0; i--) {
      if (stack[i].href) return stack[i].href;
    }
    return undefined;
  };

  while ((match = tokenRegex.exec(fragment)) !== null) {
    const token = match[0];
    if (!token.startsWith("<")) {
      const decoded = decodeHtmlEntities(token);
      if (decoded) {
        spans.push(
          ...parseInlineMarkdownToSpans(decoded, currentMarks(), currentHref())
        );
      }
      continue;
    }

    if (/^<br\b[^>]*\/?>$/i.test(token)) {
      spans.push({
        text: "\n",
        ...(currentMarks().length ? { marks: currentMarks() } : {}),
        ...(currentHref() ? { href: currentHref() } : {}),
      });
      continue;
    }

    const closeMatch = /^<\/([a-z0-9]+)/i.exec(token);
    if (closeMatch) {
      const closeTag = closeMatch[1].toLowerCase();
      for (let i = stack.length - 1; i >= 0; i--) {
        if (stack[i].tag === closeTag) {
          stack.splice(i, 1);
          break;
        }
      }
      continue;
    }

    const openMatch = /^<([a-z0-9]+)([^>]*)>/i.exec(token);
    if (!openMatch) continue;
    const tag = openMatch[1].toLowerCase();
    const attrs = openMatch[2] || "";
    if (/\/>\s*$/.test(token)) continue;

    const frameMarks: RichInlineMark[] = [];
    let frameHref: string | undefined;

    if (tag === "b" || tag === "strong") frameMarks.push("bold");
    else if (tag === "i" || tag === "em") frameMarks.push("italic");
    else if (tag === "code") frameMarks.push("code");
    else if (tag === "s" || tag === "del") frameMarks.push("strike");
    else if (tag === "mark") frameMarks.push("highlight");
    else if (tag === "a") {
      const hrefMatch =
        /href\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/i.exec(attrs);
      const rawHref = decodeHtmlEntities(
        hrefMatch?.[1] ?? hrefMatch?.[2] ?? hrefMatch?.[3] ?? ""
      );
      frameHref = normalizeSafeHref(rawHref) ?? undefined;
    }

    stack.push({ tag, marks: frameMarks, href: frameHref });
  }

  return normalizeSpans(spans);
}

function parseMarkdownToBlocks(md: string): RichTextBlock[] {
  const lines = md.replace(/\r\n/g, "\n").split("\n");
  const blocks: RichTextBlock[] = [];
  let paraLines: string[] = [];
  let quoteLines: string[] = [];
  let bulletItems: string[] = [];
  let orderedItems: string[] = [];
  let codeLines: string[] = [];
  let inCode = false;

  const flushPara = () => {
    if (!paraLines.length) return;
    blocks.push({
      type: "paragraph",
      spans: parseInlineMarkdownToSpans(paraLines.join("\n")),
    });
    paraLines = [];
  };
  const flushQuote = () => {
    if (!quoteLines.length) return;
    blocks.push({
      type: "blockquote",
      spans: parseInlineMarkdownToSpans(quoteLines.join("\n")),
    });
    quoteLines = [];
  };
  const flushBullet = () => {
    if (!bulletItems.length) return;
    blocks.push({
      type: "bullet_list",
      items: bulletItems.map((item) => parseInlineMarkdownToSpans(item)),
    });
    bulletItems = [];
  };
  const flushOrdered = () => {
    if (!orderedItems.length) return;
    blocks.push({
      type: "ordered_list",
      items: orderedItems.map((item) => parseInlineMarkdownToSpans(item)),
    });
    orderedItems = [];
  };
  const flushCode = () => {
    if (!codeLines.length) return;
    blocks.push({ type: "code_block", code: codeLines.join("\n") });
    codeLines = [];
  };

  for (const rawLine of lines) {
    const trimmed = rawLine.trim();
    if (trimmed.startsWith("```")) {
      flushPara();
      flushQuote();
      flushBullet();
      flushOrdered();
      if (inCode) {
        flushCode();
        inCode = false;
      } else {
        inCode = true;
      }
      continue;
    }
    if (inCode) {
      codeLines.push(rawLine);
      continue;
    }
    if (!trimmed) {
      flushPara();
      flushQuote();
      flushBullet();
      flushOrdered();
      continue;
    }
    if (trimmed.startsWith("### ")) {
      flushPara();
      flushQuote();
      flushBullet();
      flushOrdered();
      blocks.push({
        type: "heading",
        level: 3,
        spans: parseInlineMarkdownToSpans(trimmed.slice(4).trim()),
      });
    } else if (trimmed.startsWith("## ") || trimmed.startsWith("# ")) {
      flushPara();
      flushQuote();
      flushBullet();
      flushOrdered();
      const text = trimmed.startsWith("## ")
        ? trimmed.slice(3).trim()
        : trimmed.slice(2).trim();
      blocks.push({
        type: "heading",
        level: 2,
        spans: parseInlineMarkdownToSpans(text),
      });
    } else if (trimmed.startsWith(">")) {
      flushPara();
      flushBullet();
      flushOrdered();
      quoteLines.push(
        trimmed.startsWith("> ") ? trimmed.slice(2).trim() : trimmed.slice(1).trim()
      );
    } else if (/^[•\-]\s+/.test(trimmed)) {
      flushPara();
      flushQuote();
      flushOrdered();
      bulletItems.push(trimmed.replace(/^[•\-]\s+/, "").trim());
    } else if (/^\d+\.\s+/.test(trimmed)) {
      flushPara();
      flushQuote();
      flushBullet();
      orderedItems.push(trimmed.replace(/^\d+\.\s+/, "").trim());
    } else {
      flushQuote();
      flushBullet();
      flushOrdered();
      paraLines.push(rawLine);
    }
  }

  flushPara();
  flushQuote();
  flushBullet();
  flushOrdered();
  flushCode();

  return blocks;
}

/**
 * Parses sanitized HTML, plain text with `\n`, or legacy Markdown into the
 * canonical version-1 `RichTextDocumentV1` structure.
 */
export function htmlToDocument(raw: string): RichTextDocumentV1 {
  const input = (raw || "").trim();
  if (!input) {
    return { version: 1, blocks: [] };
  }

  if (!HAS_HTML_TAGS_REGEX.test(input)) {
    return {
      version: 1,
      blocks: parseMarkdownToBlocks(decodeHtmlEntities(input)),
    };
  }

  const blocks: RichTextBlock[] = [];
  const blockRegex =
    /<(h[1-6]|blockquote|pre|ul|ol|p|div)\b[^>]*>([\s\S]*?)<\/\1>/gi;

  let lastIndex = 0;
  let match: RegExpExecArray | null;

  const pushLooseText = (segment: string) => {
    const cleaned = segment.trim();
    if (!cleaned) return;
    const inline = parseInlineHtmlFragment(cleaned);
    if (inline.length > 0) {
      blocks.push({ type: "paragraph", spans: inline });
    }
  };

  while ((match = blockRegex.exec(input)) !== null) {
    if (match.index > lastIndex) {
      pushLooseText(input.slice(lastIndex, match.index));
    }

    const tag = match[1].toLowerCase();
    const inner = match[2] || "";

    if (tag === "h1" || tag === "h2") {
      const spans = parseInlineHtmlFragment(inner);
      if (spans.length > 0) {
        blocks.push({ type: "heading", level: 2, spans });
      }
    } else if (tag === "h3" || tag === "h4" || tag === "h5" || tag === "h6") {
      const spans = parseInlineHtmlFragment(inner);
      if (spans.length > 0) {
        blocks.push({ type: "heading", level: 3, spans });
      }
    } else if (tag === "blockquote") {
      const innerNoOuterP = inner
        .replace(/<\/p>\s*<p[^>]*>/gi, "<br />")
        .replace(/^<p[^>]*>|<\/p>$/gi, "");
      const spans = parseInlineHtmlFragment(innerNoOuterP);
      if (spans.length > 0) {
        blocks.push({ type: "blockquote", spans });
      }
    } else if (tag === "pre") {
      const codeInner = inner.replace(/^<code[^>]*>|<\/code>$/gi, "");
      const code = decodeHtmlEntities(
        codeInner.replace(/<br\s*\/?>/gi, "\n").replace(/<[^>]+>/g, "")
      ).trim();
      if (code) {
        blocks.push({ type: "code_block", code });
      }
    } else if (tag === "ul" || tag === "ol") {
      const items: RichTextSpan[][] = [];
      const liRegex = /<li\b[^>]*>([\s\S]*?)<\/li>/gi;
      let liMatch: RegExpExecArray | null;
      while ((liMatch = liRegex.exec(inner)) !== null) {
        const liSpans = parseInlineHtmlFragment(liMatch[1] || "");
        if (liSpans.length > 0) items.push(liSpans);
      }
      if (items.length > 0) {
        blocks.push({
          type: tag === "ol" ? "ordered_list" : "bullet_list",
          items,
        });
      }
    } else {
      // <p> or <div>
      const spans = parseInlineHtmlFragment(inner);
      if (spans.length > 0) {
        blocks.push({ type: "paragraph", spans });
      } else if (/<br\s*\/?>/i.test(inner) || inner.trim() === "") {
        blocks.push({ type: "paragraph", spans: [] });
      }
    }

    lastIndex = blockRegex.lastIndex;
  }

  if (lastIndex < input.length) {
    pushLooseText(input.slice(lastIndex));
  }

  return { version: 1, blocks };
}
