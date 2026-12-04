import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

import {
  RichTextDocumentSchema,
  renderDocumentToHtml,
  htmlToDocument,
  documentToPlainText,
  normalizeSafeHref,
} from "../../lib/rich-text/document.ts";
import { sanitizeRichContent } from "../common/sanitizer.ts";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const fixturePath = path.resolve(__dirname, "../../../shared/rich-text-fixtures.json");
const fixtures = JSON.parse(fs.readFileSync(fixturePath, "utf8"));

test("RichTextDocumentSchema validates richArticle and rejects unsafe/malformed payloads", () => {
  const valid = RichTextDocumentSchema.safeParse(fixtures.richArticle);
  assert.equal(valid.success, true);

  const badVersion = RichTextDocumentSchema.safeParse({
    version: 99,
    blocks: [],
  });
  assert.equal(badVersion.success, false);

  const badHref = RichTextDocumentSchema.safeParse({
    version: 1,
    blocks: [
      {
        type: "paragraph",
        spans: [{ text: "XSS", href: "javascript:alert(1)" }],
      },
    ],
  });
  assert.equal(badHref.success, false);
});

test("Web document round-trip preserves structure, Uzbek Unicode, emoji, and semantics", () => {
  const html = renderDocumentToHtml(fixtures.richArticle);
  const sanitized = sanitizeRichContent(html);
  const roundTripped = htmlToDocument(sanitized);

  assert.equal(roundTripped.version, 1);
  assert.equal(roundTripped.blocks.length, fixtures.richArticle.blocks.length);

  assert.equal(roundTripped.blocks[0].type, "heading");
  assert.equal(roundTripped.blocks[0].level, 2);
  assert.match(documentToPlainText(roundTripped), /O‘zbekistonda Go-Getters 🚀/);

  assert.equal(roundTripped.blocks[3].type, "blockquote");
  assert.equal(roundTripped.blocks[4].type, "bullet_list");
  assert.equal(roundTripped.blocks[5].type, "ordered_list");
  assert.equal(roundTripped.blocks[6].type, "code_block");

  // Re-render produces deterministic semantic HTML
  assert.equal(renderDocumentToHtml(roundTripped).includes("https://geters.uz"), true);
  assert.equal(renderDocumentToHtml(roundTripped).includes("inline_code()"), true);
});

test("sanitizeRichContent neutralizes script, javascript:, onerror, //evil.com img, and overlay classes", () => {
  const clean = sanitizeRichContent(fixtures.xssPayloads);

  assert.equal(clean.includes("<script"), false);
  assert.equal(clean.includes("javascript:"), false);
  assert.equal(clean.includes("onerror"), false);
  assert.equal(clean.includes("//evil.com"), false);
  assert.equal(clean.includes("fixed inset-0 z-50"), false);
  assert.equal(clean.includes("<mark>Hi</mark>"), true);
});

test("legacyHtml and legacyMarkdown migrate cleanly into canonical RichTextDocumentV1", () => {
  const fromLegacyHtml = htmlToDocument(fixtures.legacyHtml);
  assert.equal(fromLegacyHtml.blocks[0].type, "heading");
  assert.equal(fromLegacyHtml.blocks[2].type, "blockquote");
  assert.equal(fromLegacyHtml.blocks[3].type, "bullet_list");
  assert.equal(fromLegacyHtml.blocks[4].type, "ordered_list");
  assert.equal(fromLegacyHtml.blocks[5].type, "code_block");

  const fromLegacyMd = htmlToDocument(fixtures.legacyMarkdown);
  assert.equal(fromLegacyMd.blocks[0].type, "heading");
  const mdHtml = renderDocumentToHtml(fromLegacyMd);
  assert.match(mdHtml, /<h2>Sarlavha<\/h2>/);
  assert.match(mdHtml, /<b>Qalin<\/b>/);
  assert.match(mdHtml, /<i>qiya<\/i>/);
  assert.match(mdHtml, /href="https:\/\/geters\.uz\/?"/);
});

test("normalizeSafeHref enforces http(s), internal paths, and blocks unsafe placeholders", () => {
  assert.equal(normalizeSafeHref("geters.uz"), "https://geters.uz/");
  assert.equal(normalizeSafeHref("/uz/articles/test"), "/uz/articles/test");
  assert.equal(normalizeSafeHref("#section-1"), "#section-1");
  assert.equal(normalizeSafeHref("https://"), null);
  assert.equal(normalizeSafeHref("javascript:alert(1)"), null);
  assert.equal(normalizeSafeHref("//evil.com"), null);
});
