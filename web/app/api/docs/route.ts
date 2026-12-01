import { type NextRequest, NextResponse } from "next/server";
import { openApiSpec } from "@/server/openapi/spec";
import { enforceAdminGuard } from "@/server/common/admin-guard";
import { serializeJsonLd } from "@/server/common/security";

export async function GET(req: NextRequest) {
  const isProduction = process.env.NODE_ENV === "production";
  if (isProduction) {
    if (process.env.ENABLE_API_DOCS !== "true") {
      return NextResponse.json({ success: false, error: "Not found" }, { status: 404 });
    }
    const guardResponse = await enforceAdminGuard(req);
    if (guardResponse) return guardResponse;
  }

  const url = new URL(req.url);
  if (url.searchParams.get("format") === "json") {
    return NextResponse.json(openApiSpec, {
      headers: { "Cache-Control": "private, no-store" },
    });
  }

  const html = `<!DOCTYPE html>
<html lang="uz">
<head>
  <meta charset="UTF-8">
  <title>The Go-getters API — Swagger Hujjatlari</title>
  <link rel="stylesheet" href="https://unpkg.com/swagger-ui-dist@5/swagger-ui.css" />
  <link rel="icon" type="image/png" href="/favicon.ico" />
  <style>
    body {
      margin: 0;
      background: #000000;
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
    }
    .topbar {
      display: none !important;
    }
    .swagger-ui .info .title {
      color: #f7f9f9 !important;
    }
    .swagger-ui .info p, .swagger-ui .info li {
      color: #8b98a5 !important;
    }
    .swagger-ui .scheme-container {
      background: #0f1419 !important;
      box-shadow: none !important;
      border-bottom: 1px solid #2f3336 !important;
    }
    .swagger-ui {
      max-width: 1200px;
      margin: 0 auto;
      padding: 24px;
    }
  </style>
</head>
<body>
  <div id="swagger-ui"></div>
  <script src="https://unpkg.com/swagger-ui-dist@5/swagger-ui-bundle.js"></script>
  <script>
    window.onload = () => {
      window.ui = SwaggerUIBundle({
        spec: ${serializeJsonLd(openApiSpec)},
        dom_id: '#swagger-ui',
        deepLinking: true,
        presets: [
          SwaggerUIBundle.presets.apis,
          SwaggerUIBundle.SwaggerUIStandalonePreset
        ],
        layout: "BaseLayout"
      });
    };
  </script>
</body>
</html>`;

  return new NextResponse(html, {
    headers: {
      "Content-Type": "text/html; charset=utf-8",
      "Cache-Control": "private, no-store",
    },
  });
}
