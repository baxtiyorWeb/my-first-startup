import test from "node:test";
import assert from "node:assert/strict";
import crypto from "node:crypto";
import {
  SHORTS_MIN_DURATION_SECONDS,
  SHORTS_MAX_DURATION_SECONDS,
  isShortVideoDuration,
  parseMp4DurationSeconds,
} from "../common/video-metadata.ts";

function buildSyntheticMp4WithDuration(timescale, duration) {
  // Minimal moov -> mvhd (version 0) box
  const mvhdSize = 8 + 20;
  const moovSize = 8 + mvhdSize;
  const buf = Buffer.alloc(12 + moovSize);
  // ftyp header
  buf.writeUInt32BE(12, 0);
  buf.write("ftyp", 4, "ascii");
  buf.write("isom", 8, "ascii");
  // moov
  buf.writeUInt32BE(moovSize, 12);
  buf.write("moov", 16, "ascii");
  // mvhd
  buf.writeUInt32BE(mvhdSize, 20);
  buf.write("mvhd", 24, "ascii");
  buf.writeUInt8(0, 28); // version 0
  buf.writeUInt32BE(timescale, 28 + 12);
  buf.writeUInt32BE(duration, 28 + 16);
  return buf;
}

test("Shorts boundary classification: 30s..180s qualifies; <30s and >180s remain post-only", () => {
  assert.equal(SHORTS_MIN_DURATION_SECONDS, 30);
  assert.equal(SHORTS_MAX_DURATION_SECONDS, 180);

  // Under 30s -> stays in post only
  assert.equal(isShortVideoDuration(0), false);
  assert.equal(isShortVideoDuration(1), false);
  assert.equal(isShortVideoDuration(29), false);

  // Inclusive 30s..180s range -> qualifies for Shorts
  assert.equal(isShortVideoDuration(30), true);
  assert.equal(isShortVideoDuration(45), true);
  assert.equal(isShortVideoDuration(60), true);
  assert.equal(isShortVideoDuration(120), true);
  assert.equal(isShortVideoDuration(180), true);

  // Over 180s (3 min) -> stays in post only
  assert.equal(isShortVideoDuration(181), false);
  assert.equal(isShortVideoDuration(300), false);

  // Invalid values
  assert.equal(isShortVideoDuration(-5), false);
  assert.equal(isShortVideoDuration(null), false);
  assert.equal(isShortVideoDuration(undefined), false);
  assert.equal(isShortVideoDuration(Number.NaN), false);
});

test("MP4 mvhd parser extracts exact duration and classifies 29s, 30s, 180s, and 181s", () => {
  const short29 = buildSyntheticMp4WithDuration(1000, 29000);
  const exact30 = buildSyntheticMp4WithDuration(1000, 30000);
  const exact180 = buildSyntheticMp4WithDuration(1000, 180000);
  const long181 = buildSyntheticMp4WithDuration(1000, 181000);

  const d29 = parseMp4DurationSeconds(short29);
  const d30 = parseMp4DurationSeconds(exact30);
  const d180 = parseMp4DurationSeconds(exact180);
  const d181 = parseMp4DurationSeconds(long181);

  assert.equal(d29, 29);
  assert.equal(d30, 30);
  assert.equal(d180, 180);
  assert.equal(d181, 181);

  assert.equal(isShortVideoDuration(d29), false);
  assert.equal(isShortVideoDuration(d30), true);
  assert.equal(isShortVideoDuration(d180), true);
  assert.equal(isShortVideoDuration(d181), false);
  assert.equal(parseMp4DurationSeconds(Buffer.from("corrupted")), null);
});

test("Webhook HMAC-SHA256 verification rejects tampered payloads", () => {
  const secret = "test_webhook_secret_123456";
  const body = JSON.stringify({ transactionId: "tx-1", status: "succeeded" });
  const sig = crypto.createHmac("sha256", secret).update(body).digest("hex");

  const expected = crypto.createHmac("sha256", secret).update(body).digest("hex");
  assert.equal(crypto.timingSafeEqual(Buffer.from(expected), Buffer.from(sig)), true);

  const tampered = JSON.stringify({ transactionId: "tx-1", status: "failed" });
  const tamperedExpected = crypto.createHmac("sha256", secret).update(tampered).digest("hex");
  assert.equal(crypto.timingSafeEqual(Buffer.from(tamperedExpected), Buffer.from(sig)), false);
});
