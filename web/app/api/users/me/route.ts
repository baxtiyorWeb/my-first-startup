import { type NextRequest } from "next/server";
import { z } from "zod";
import { requireAuth } from "@/server/common/auth-guard";
import { updateProfile, getProfileByUserId } from "@/server/modules/users/users.service";
import { successResponse, errorResponse } from "@/server/common/response";
import { AppError } from "@/server/common/errors";
import { isReservedRoleName, isSafeHttpUrl } from "@/server/common/security";
import { invalidateAuthCache } from "@/server/common/server-cache";

const safeOptionalExternalUrl = z
  .string()
  .trim()
  .max(250, "Havola 250 belgidan oshmasligi kerak")
  .refine((val) => val === "" || isSafeHttpUrl(val, { allowRelative: false }), {
    message: "Faqat http:// yoki https:// havolalarga ruxsat beriladi",
  })
  .nullable()
  .optional();

const safeOptionalMediaUrl = z
  .string()
  .trim()
  .max(350_000, "Rasm havolasi juda katta")
  .refine(
    (val) =>
      val === "" ||
      isSafeHttpUrl(val, { allowRelative: true, allowSafeDataImage: true }),
    { message: "Noto‘g‘ri yoki xavfsiz bo‘lmagan rasm havolasi" }
  )
  .nullable()
  .optional();

const UpdateProfileSchema = z.object({
  name: z
    .string()
    .trim()
    .min(2, "Ism kamida 2 ta belgidan iborat bo‘lishi kerak")
    .max(100, "Ism 100 belgidan oshmasligi kerak")
    .optional(),
  role: z
    .string()
    .trim()
    .max(100, "Rol 100 belgidan oshmasligi kerak")
    .refine((val) => val === "" || !isReservedRoleName(val), {
      message: "Ushbu rol nomidan foydalanish mumkin emas",
    })
    .nullable()
    .optional(),
  bio: z.string().max(1000, "Bio 1000 belgidan oshmasligi kerak").nullable().optional(),
  location: z.string().max(100, "Manzil 100 belgidan oshmasligi kerak").nullable().optional(),
  website: z
    .string()
    .trim()
    .max(200, "Veb-sayt havolasi 200 belgidan oshmasligi kerak")
    .refine((val) => val === "" || isSafeHttpUrl(val, { allowRelative: false }), {
      message: "Veb-sayt havolasi http:// yoki https:// bilan boshlanishi kerak",
    })
    .nullable()
    .optional(),
  avatarUrl: safeOptionalMediaUrl,
  coverPhotoUrl: safeOptionalMediaUrl,
  socialLinks: z
    .object({
      github: safeOptionalExternalUrl,
      linkedin: safeOptionalExternalUrl,
      twitter: safeOptionalExternalUrl,
      website: safeOptionalExternalUrl,
    })
    .nullable()
    .optional(),
  isPrivate: z.boolean().optional(),
  dmPermission: z.enum(["everyone", "followed", "nobody"]).optional(),
  showOnlineStatus: z.boolean().optional(),
  twoFactorEnabled: z.boolean().optional(),
  twoFactorType: z.enum(["authenticator", "sms"]).optional(),
  theme: z.enum(["dark", "light", "system"]).optional(),
  intent: z
    .enum([
      "none",
      "looking_for_cofounder",
      "open_to_work",
      "raising_funds",
      "open_to_advisory",
    ])
    .optional(),
});

export async function PATCH(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);
    const body = await req.json().catch(() => ({}));
    const parseResult = UpdateProfileSchema.safeParse(body);

    if (!parseResult.success) {
      const issues = parseResult.error.issues.map((e) => ({
        field: String(e.path[0] ?? ""),
        issue: e.message,
      }));
      throw AppError.validation(
        issues[0]?.issue || "Profil ma’lumotlari noto‘g‘ri",
        issues
      );
    }

    const { role, ...rest } = parseResult.data;
    await updateProfile(authUser.userId, {
      ...rest,
      ...(role !== undefined ? { role: role ?? "" } : {}),
    });
    invalidateAuthCache(authUser.userId);
    const updated = await getProfileByUserId(authUser.userId);

    return successResponse(updated);
  } catch (error) {
    return errorResponse(error);
  }
}
