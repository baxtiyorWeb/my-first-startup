import sanitizeHtml from "sanitize-html";

const ALLOWED_TAGS = [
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
];

const ALLOWED_ATTRIBUTES = {
  a: ["href", "title", "target", "rel"],
  mark: ["class"],
  pre: ["class"],
  code: ["class"],
  img: ["src", "alt", "title", "width", "height", "loading"],
  h2: ["id"],
  h3: ["id"],
  h4: ["id"],
};

const SAFE_HEADING_ID_REGEX = /^[a-z0-9][a-z0-9_-]{0,80}$/i;

function sanitizeHeadingTag(
  tagName: string,
  attribs: sanitizeHtml.Attributes
): sanitizeHtml.Tag {
  const safeAttribs: Record<string, string> = {};
  if (attribs.id && SAFE_HEADING_ID_REGEX.test(attribs.id)) {
    safeAttribs.id = attribs.id;
  }
  return { tagName, attribs: safeAttribs };
}
const SAFE_CODE_CLASSES = [
  /^language-[a-z0-9_-]{1,32}$/i,
  /^hljs(?:-[a-z0-9_-]{1,32})?$/i,
];
const SAFE_MARK_CLASSES = [/^bg-amber-[a-z0-9\/_-]{1,32}$/i];

/**
 * Sanitize user-submitted HTML to prevent XSS attacks while preserving
 * rich text formatting and empty lines created in the WYSIWYG editor.
 */
export function sanitizeRichContent(rawHtml: string): string {
  if (!rawHtml) return "";

  // Normalize empty line breaks from various browsers
  const prepared = rawHtml
    .replace(/<div><br\s*\/?><\/div>/gi, "<p><br /></p>")
    .replace(/<p><\/p>/gi, "<p><br /></p>");

  return sanitizeHtml(prepared, {
    allowedTags: ALLOWED_TAGS,
    allowedAttributes: ALLOWED_ATTRIBUTES,
    allowedSchemes: ["http", "https", "mailto"],
    allowedSchemesByTag: {
      a: ["http", "https", "mailto"],
      img: ["http", "https"],
    },
    allowedClasses: {
      pre: SAFE_CODE_CLASSES,
      code: SAFE_CODE_CLASSES,
      mark: SAFE_MARK_CLASSES,
    },
    transformTags: {
      div: "p",
      h2: sanitizeHeadingTag,
      h3: sanitizeHeadingTag,
      h4: sanitizeHeadingTag,
      img: (_tagName, attribs) => {
        const src = (attribs.src || "").trim();
        if (!src || src.startsWith("//")) {
          const rest = { ...attribs };
          delete rest.src;
          return { tagName: "img", attribs: rest };
        }
        return { tagName: "img", attribs };
      },
      a: (_tagName, attribs) => {
        const href = (attribs.href || "").trim();
        let isInternal = href.startsWith("#") || (href.startsWith("/") && !href.startsWith("//"));

        if (!isInternal && href) {
          try {
            const parsed = new URL(href);
            const host = parsed.hostname.toLowerCase();
            isInternal = host === "geters.uz" || host === "www.geters.uz";
          } catch {
            isInternal = false;
          }
        }

        if (isInternal) {
          const safeAttribs: Record<string, string> = { ...attribs };
          delete safeAttribs.target;
          return {
            tagName: "a",
            attribs: safeAttribs,
          };
        }

        return {
          tagName: "a",
          attribs: {
            ...attribs,
            rel: "noopener noreferrer nofollow",
            target: "_blank",
          },
        };
      },
    },
  }).trim();
}

/**
 * Strip all HTML tags to get pure plain text (e.g. for search indexing or word counts)
 */
export function stripHtmlToPlainText(html: string): string {
  if (!html) return "";
  return sanitizeHtml(html, {
    allowedTags: [],
    allowedAttributes: {},
  })
    .replace(/\s+/g, " ")
    .trim();
}
