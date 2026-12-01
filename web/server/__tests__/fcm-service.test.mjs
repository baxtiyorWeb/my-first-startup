import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import vm from "node:vm";
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";

const require = createRequire(import.meta.url);
const ts = require("typescript");
const __dirname = path.dirname(fileURLToPath(import.meta.url));
const WEB_ROOT = path.resolve(__dirname, "../..");

function loadTsCjs(relPath, customRequire = require) {
  const fullPath = path.join(WEB_ROOT, relPath);
  const source = fs.readFileSync(fullPath, "utf8");
  const { outputText } = ts.transpileModule(source, {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2022,
      esModuleInterop: true,
    },
  });
  const mod = { exports: {} };
  const fn = new vm.Script(
    `(function(exports, require, module, __filename, __dirname) { ${outputText}\n })`,
    { filename: fullPath }
  ).runInThisContext();
  fn(mod.exports, customRequire, mod, fullPath, path.dirname(fullPath));
  return mod.exports;
}

const fcmService = loadTsCjs("server/modules/notifications/fcm.service.ts", (spec) => {
  if (spec === "@/server/db") {
    return {
      db: {
        select: () => ({ from: () => ({ where: async () => [] }) }),
        delete: () => ({ where: async () => {} }),
      },
    };
  }
  if (spec === "@/server/db/schema") {
    return { deviceTokens: { userId: "userId", token: "token" } };
  }
  return require(spec);
});

test("resolveFirebaseConfig parses individual FIREBASE_* env vars and normalizes \\n", () => {
  const saved = {
    FIREBASE_SERVICE_ACCOUNT_JSON: process.env.FIREBASE_SERVICE_ACCOUNT_JSON,
    FIREBASE_PROJECT_ID: process.env.FIREBASE_PROJECT_ID,
    FIREBASE_CLIENT_EMAIL: process.env.FIREBASE_CLIENT_EMAIL,
    FIREBASE_PRIVATE_KEY: process.env.FIREBASE_PRIVATE_KEY,
  };

  try {
    delete process.env.FIREBASE_SERVICE_ACCOUNT_JSON;
    process.env.FIREBASE_PROJECT_ID = "geters-test-proj";
    process.env.FIREBASE_CLIENT_EMAIL = "fcm@geters-test-proj.iam.gserviceaccount.com";
    process.env.FIREBASE_PRIVATE_KEY = "-----BEGIN PRIVATE KEY-----\\nABC\\n-----END PRIVATE KEY-----";

    const cfg = fcmService.resolveFirebaseConfig();
    assert.ok(cfg);
    assert.equal(cfg.projectId, "geters-test-proj");
    assert.equal(cfg.clientEmail, "fcm@geters-test-proj.iam.gserviceaccount.com");
    assert.equal(cfg.privateKey.includes("\nABC\n"), true);
    assert.equal(fcmService.isFcmConfigured(), true);
  } finally {
    for (const [k, v] of Object.entries(saved)) {
      if (v === undefined) delete process.env[k];
      else process.env[k] = v;
    }
  }
});

test("resolveFirebaseConfig parses FIREBASE_SERVICE_ACCOUNT_JSON", () => {
  const saved = process.env.FIREBASE_SERVICE_ACCOUNT_JSON;
  try {
    process.env.FIREBASE_SERVICE_ACCOUNT_JSON = JSON.stringify({
      project_id: "json-proj",
      client_email: "svc@json-proj.iam.gserviceaccount.com",
      private_key: "-----BEGIN PRIVATE KEY-----\\nLINE1\\nLINE2\\n-----END PRIVATE KEY-----",
    });

    const cfg = fcmService.resolveFirebaseConfig();
    assert.deepEqual(cfg, {
      projectId: "json-proj",
      clientEmail: "svc@json-proj.iam.gserviceaccount.com",
      privateKey: "-----BEGIN PRIVATE KEY-----\nLINE1\nLINE2\n-----END PRIVATE KEY-----",
    });
  } finally {
    if (saved === undefined) delete process.env.FIREBASE_SERVICE_ACCOUNT_JSON;
    else process.env.FIREBASE_SERVICE_ACCOUNT_JSON = saved;
  }
});

test("buildFcmTarget distinguishes Firebase Installation IDs from legacy registration tokens", () => {
  assert.deepEqual(
    fcmService.buildFcmTarget("cX9aB2dE4fG6hI8jK0lM2n"),
    { fid: "cX9aB2dE4fG6hI8jK0lM2n" }
  );
  assert.deepEqual(
    fcmService.buildFcmTarget("cX9aB2:APA91bExampleLongRegistrationToken123456"),
    { token: "cX9aB2:APA91bExampleLongRegistrationToken123456" }
  );
});

test("sendFcmPush gracefully returns configured=false when Firebase env is unset", async () => {
  const saved = {
    FIREBASE_SERVICE_ACCOUNT_JSON: process.env.FIREBASE_SERVICE_ACCOUNT_JSON,
    FIREBASE_PROJECT_ID: process.env.FIREBASE_PROJECT_ID,
    FIREBASE_CLIENT_EMAIL: process.env.FIREBASE_CLIENT_EMAIL,
    FIREBASE_PRIVATE_KEY: process.env.FIREBASE_PRIVATE_KEY,
  };
  try {
    delete process.env.FIREBASE_SERVICE_ACCOUNT_JSON;
    delete process.env.FIREBASE_PROJECT_ID;
    delete process.env.FIREBASE_CLIENT_EMAIL;
    delete process.env.FIREBASE_PRIVATE_KEY;

    assert.equal(fcmService.isFcmConfigured(), false);
    const res = await fcmService.sendFcmPush(["user-1"], {
      title: "Test",
      body: "Salom",
      link: "/dashboard/posts/p1",
    });
    assert.equal(res.success, false);
    assert.equal(res.configured, false);
    assert.equal(res.sent, 0);
    assert.equal(res.pruned, 0);
    assert.equal(typeof res.error, "string");
  } finally {
    for (const [k, v] of Object.entries(saved)) {
      if (v === undefined) delete process.env[k];
      else process.env[k] = v;
    }
  }
});
