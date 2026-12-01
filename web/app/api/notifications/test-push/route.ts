import { type NextRequest, NextResponse } from "next/server";
import { requireAuth } from "@/server/common/auth-guard";
import { enforceRateLimit } from "@/server/common/rate-limiter";
import { errorResponse } from "@/server/common/response";
import { AppError } from "@/server/common/errors";
import {
  type FcmDispatchResult,
  isFcmConfigured,
  sendFcmPush,
} from "@/server/modules/notifications/fcm.service";
import { sendOneSignalPush } from "@/server/modules/notifications/notifications.service";

export async function POST(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);
    enforceRateLimit(`test-push:${authUser.userId}`, 3, 600);

    const hasOneSignal = Boolean(
      process.env.NEXT_PUBLIC_ONESIGNAL_APP_ID &&
        process.env.ONESIGNAL_REST_API_KEY
    );
    const hasFcm = isFcmConfigured();

    if (!hasOneSignal && !hasFcm) {
      throw AppError.badRequest("Push bildirishnoma xizmati hozircha sozlanmagan.");
    }

    const title = "Geters 🚀";
    const body = `Salom, ${authUser.name}! Bildirishnoma tizimi muvaffaqiyatli sozlandi.`;
    const link = "/dashboard/notifications";

    const [fcmResult, oneSignalResult] = await Promise.all([
      hasFcm
        ? sendFcmPush([authUser.userId], {
            title,
            body,
            link,
            type: "system",
          })
        : Promise.resolve<FcmDispatchResult>({
            success: false,
            configured: false,
            sent: 0,
            pruned: 0,
          }),
      hasOneSignal
        ? sendOneSignalPush([authUser.userId], title, body, link)
        : Promise.resolve<{ success: boolean; error?: string }>({
            success: false,
          }),
    ]);

    if (!fcmResult.success && !oneSignalResult.success) {
      return NextResponse.json(
        {
          success: false,
          error: "Push xizmati xabarni yetkaza olmadi.",
          configured: true,
        },
        { status: 502, headers: { "Cache-Control": "private, no-store" } }
      );
    }

    return NextResponse.json(
      {
        success: true,
        message: "Sinov bildirishnomasi muvaffaqiyatli yuborildi!",
        userId: authUser.userId,
        configured: true,
        sent: fcmResult.sent,
      },
      { headers: { "Cache-Control": "private, no-store" } }
    );
  } catch (err: unknown) {
    return errorResponse(err);
  }
}
