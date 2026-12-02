import { type NextRequest } from "next/server";
import { z } from "zod";
import { requireAuth } from "@/server/common/auth-guard";
import { successResponse, errorResponse } from "@/server/common/response";
import { AppError } from "@/server/common/errors";
import { ChatSettingsService } from "@/server/modules/messages/chat-settings.service";

export const dynamic = "force-dynamic";

const PermissionSchema = z.enum(["everyone", "followed", "nobody"]);

const ChatSettingsPatchSchema = z.object({
  dmPermission: PermissionSchema.optional(),
  callsPermission: PermissionSchema.optional(),
  readReceipts: z.boolean().optional(),
  typingIndicators: z.boolean().optional(),
  showOnlineStatus: z.boolean().optional(),
  soundEnabled: z.boolean().optional(),
  enterToSend: z.boolean().optional(),
});

export async function GET(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);
    const settings = await ChatSettingsService.getSettings(authUser.userId);
    return successResponse({ settings });
  } catch (err) {
    return errorResponse(err);
  }
}

export async function PATCH(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);
    const body = await req.json().catch(() => ({}));
    const parsed = ChatSettingsPatchSchema.safeParse(body);
    if (!parsed.success) {
      throw AppError.validation("Chat sozlamalari ma'lumotlari noto'g'ri");
    }

    const settings = await ChatSettingsService.updateSettings(
      authUser.userId,
      parsed.data
    );
    return successResponse({ settings });
  } catch (err) {
    return errorResponse(err);
  }
}
