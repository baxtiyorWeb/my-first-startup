import { type NextRequest, NextResponse } from "next/server";
import { requireAuth } from "@/server/common/auth-guard";
import {
  type FcmDispatchResult,
  isFcmConfigured,
  sendFcmPush,
} from "@/server/modules/notifications/fcm.service";
import { sendOneSignalPush } from "@/server/modules/notifications/notifications.service";

export async function POST(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);

    const hasOneSignal = Boolean(
      process.env.NEXT_PUBLIC_ONESIGNAL_APP_ID &&
        process.env.ONESIGNAL_REST_API_KEY
    );
    const hasFcm = isFcmConfigured();

    if (!hasOneSignal && !hasFcm) {
      return NextResponse.json(
        {
          success: false,
          error:
            "Push kalitlari topilmadi. .env faylida FIREBASE_* (FCM) yoki ONESIGNAL_* parametrlarini sozlang.",
          configured: false,
        },
        { status: 400 }
      );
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
          error:
            fcmResult.error ||
            oneSignalResult.error ||
            "Push xizmati xabarni yetkaza olmadi.",
          configured: true,
          fcm: fcmResult,
          oneSignal: oneSignalResult,
        },
        { status: 502 }
      );
    }

    return NextResponse.json({
      success: true,
      message: "Sinov bildirishnomasi muvaffaqiyatli yuborildi!",
      userId: authUser.userId,
      configured: true,
      fcm: fcmResult,
      oneSignal: oneSignalResult,
    });
  } catch (err: unknown) {
    const status =
      typeof err === "object" && err !== null && "statusCode" in err
        ? Number((err as { statusCode?: number }).statusCode || 500)
        : 500;
    const message =
      err instanceof Error ? err.message : "Server xatoligi yuz berdi";
    return NextResponse.json(
      { success: false, error: message },
      { status }
    );
  }
}
