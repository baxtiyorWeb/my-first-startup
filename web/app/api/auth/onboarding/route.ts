import { type NextRequest } from "next/server";
import { z } from "zod";
import { requireAuth, signSessionToken, getSessionCookieOptions } from "@/server/common/auth-guard";
import { enforceRateLimit } from "@/server/common/rate-limiter";
import { completeOnboarding } from "@/server/modules/auth/auth.service";
import { successResponse, errorResponse } from "@/server/common/response";
import { AppError } from "@/server/common/errors";
import { isReservedRoleName } from "@/server/common/security";
import { invalidateAuthCache } from "@/server/common/server-cache";

const OnboardingSchema = z.object({
  name: z.string().trim().min(2, "Ism kamida 2 ta belgidan iborat bo‘lishi kerak").max(100),
  handle: z
    .string()
    .trim()
    .min(3, "Handle kamida 3 ta belgidan iborat bo‘lishi kerak")
    .max(50),
  role: z
    .string()
    .trim()
    .min(2, "Rol yoki kasb ko‘rsatilishi lozim")
    .max(100)
    .refine((val) => !isReservedRoleName(val), {
      message: "Ushbu rol nomidan foydalanish mumkin emas",
    }),
  bio: z.string().max(1000).optional(),
});

export async function POST(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);
    enforceRateLimit(`onboarding:${authUser.userId}`, 5, 600);

    const body = await req.json().catch(() => ({}));
    const parseResult = OnboardingSchema.safeParse(body);

    if (!parseResult.success) {
      throw AppError.validation(
        "Kiritilgan ma’lumotlar yaroqsiz",
        parseResult.error.issues.map((e) => ({
          field: String(e.path[0] ?? ""),
          issue: e.message,
        }))
      );
    }

    const updatedUser = await completeOnboarding(authUser.userId, parseResult.data);
    invalidateAuthCache(authUser.userId);

    // Preserve sessionId and server-controlled systemRole so the re-signed JWT remains revocable
    const tokenPayload = {
      ...updatedUser,
      systemRole: authUser.systemRole || "user",
      sessionId: authUser.sessionId,
    };

    const newToken = await signSessionToken(tokenPayload);
    const response = successResponse({ user: tokenPayload });

    const cookieOptions = getSessionCookieOptions();
    response.cookies.set(cookieOptions.name, newToken, cookieOptions);

    return response;
  } catch (error) {
    return errorResponse(error);
  }
}
