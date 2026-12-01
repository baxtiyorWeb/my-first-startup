import { type NextRequest } from "next/server";
import { requireAuth } from "@/server/common/auth-guard";
import { successResponse, errorResponse } from "@/server/common/response";
import { AppError } from "@/server/common/errors";
import { db } from "@/server/db";
import { follows, userBlocks, users } from "@/server/db/schema";
import { eq, and, or } from "drizzle-orm";
import { z } from "zod";
import { isValidUuid } from "@/server/common/security";

const BlockUserSchema = z.object({
  userId: z.string().uuid("Foydalanuvchi ID si noto‘g‘ri"),
});

export async function GET(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);

    const rows = await db
      .select({
        id: users.id,
        name: users.name,
        handle: users.handle,
        role: users.role,
        avatarUrl: users.avatarUrl,
        blockedAt: userBlocks.createdAt,
      })
      .from(userBlocks)
      .innerJoin(users, eq(userBlocks.blockedId, users.id))
      .where(eq(userBlocks.blockerId, authUser.userId));

    return successResponse({ blockedUsers: rows });
  } catch (error) {
    return errorResponse(error);
  }
}

export async function DELETE(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);
    const { searchParams } = new URL(req.url);
    const targetUserId = searchParams.get("userId");

    if (!targetUserId || !isValidUuid(targetUserId)) {
      throw AppError.badRequest("Foydalanuvchi ID si noto‘g‘ri");
    }

    await db
      .delete(userBlocks)
      .where(
        and(
          eq(userBlocks.blockerId, authUser.userId),
          eq(userBlocks.blockedId, targetUserId)
        )
      );

    return successResponse({ message: "Foydalanuvchi blokdan chiqarildi" });
  } catch (error) {
    return errorResponse(error);
  }
}

export async function POST(req: NextRequest) {
  try {
    const authUser = await requireAuth(req);
    const body = await req.json().catch(() => ({}));
    const parsed = BlockUserSchema.safeParse(body);

    if (!parsed.success) {
      throw AppError.validation("Bloklanadigan foydalanuvchi ID si noto‘g‘ri");
    }

    const { userId: targetUserId } = parsed.data;
    if (targetUserId === authUser.userId) {
      throw AppError.badRequest("O‘zingizni bloklay olmaysiz");
    }

    const [targetExists] = await db
      .select({ id: users.id })
      .from(users)
      .where(eq(users.id, targetUserId))
      .limit(1);

    if (!targetExists) {
      throw AppError.notFound("Foydalanuvchi topilmadi");
    }

    await db.transaction(async (tx) => {
      await tx
        .insert(userBlocks)
        .values({
          blockerId: authUser.userId,
          blockedId: targetUserId,
        })
        .onConflictDoNothing();

      // Remove mutual follow relationships so blocked accounts leave feeds immediately.
      await tx
        .delete(follows)
        .where(
          or(
            and(
              eq(follows.followerId, authUser.userId),
              eq(follows.followingId, targetUserId)
            ),
            and(
              eq(follows.followerId, targetUserId),
              eq(follows.followingId, authUser.userId)
            )
          )
        );
    });

    return successResponse({ message: "Foydalanuvchi bloklandi", userId: targetUserId });
  } catch (error) {
    return errorResponse(error);
  }
}
