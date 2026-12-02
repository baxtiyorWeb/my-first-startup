import { NextResponse } from "next/server";

export const dynamic = "force-dynamic";

const CALLBACK_HTML = `<!doctype html>
<html lang="uz">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>Yulemdo — Geters Callback</title>
  <style>
    body {
      margin: 0;
      min-height: 100vh;
      display: flex;
      align-items: center;
      justify-content: center;
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      background: #0f172a;
      color: #f8fafc;
      padding: 24px;
      text-align: center;
    }
    .card {
      max-width: 360px;
      background: #1e293b;
      border: 1px solid rgba(148, 163, 184, 0.2);
      border-radius: 16px;
      padding: 24px;
    }
    .btn {
      display: inline-block;
      margin-top: 16px;
      padding: 10px 18px;
      border-radius: 10px;
      background: #0d9488;
      color: #ffffff;
      font-weight: 600;
      text-decoration: none;
    }
  </style>
</head>
<body>
  <div class="card">
    <p id="status">Geters bilan bog‘lanmoqda...</p>
    <a id="fallback-link" class="btn" style="display: none;">Geters ilovasiga qaytish</a>
  </div>
  <script>
    (function () {
      var params = new URLSearchParams(window.location.search);
      var code = params.get('code');
      var state = params.get('state') || '';
      var error = params.get('error');

      if (window.opener) {
        var payload = {
          source: 'Yulemdo-oauth-callback',
          type: 'Yulemdo-auth',
          code: code,
          state: state,
          error: error
        };
        var origins = [window.location.origin, 'https://www.geters.uz', 'https://geters.uz'];
        for (var i = 0; i < origins.length; i++) {
          if (i > 0 && origins[i] === window.location.origin) continue;
          try {
            window.opener.postMessage(payload, origins[i]);
          } catch (_) {}
        }
        window.close();
        return;
      }

      if (state.indexOf('mobile_') === 0) {
        var qs = new URLSearchParams();
        if (code) qs.set('code', code);
        if (state) qs.set('state', state);
        if (error) qs.set('error', error);
        var deepLink = 'geters://yulemdo-callback?' + qs.toString();

        var linkEl = document.getElementById('fallback-link');
        var statusEl = document.getElementById('status');
        if (statusEl) {
          statusEl.textContent = error
            ? 'Kirish bekor qilindi. Ilovaga qaytishingiz mumkin.'
            : 'Tasdiqlandi! Geters ilovasiga yo‘naltirilmoqda...';
        }
        if (linkEl) {
          linkEl.href = deepLink;
          linkEl.style.display = 'inline-block';
        }
        window.location.replace(deepLink);
        return;
      }

      var el = document.getElementById('status');
      if (el) {
        el.textContent = 'Jarayon yakunlandi. Ushbu oynani yopishingiz mumkin.';
      }
    })();
  </script>
</body>
</html>`;

/**
 * GET /api/auth/yulemdo/callback
 * Registered Yulemdo OAuth redirect_uri endpoint.
 * Bridges the authorization code back to the Web popup opener or Mobile deep link.
 */
export async function GET() {
  return new NextResponse(CALLBACK_HTML, {
    status: 200,
    headers: {
      "Content-Type": "text/html; charset=utf-8",
      "Cache-Control": "no-store, max-age=0",
    },
  });
}
