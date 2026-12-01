import { ilike, or, and, eq, inArray, isNull, desc } from "drizzle-orm";
import { db } from "@/server/db";
import { users, posts, tags, postTags } from "@/server/db/schema";
import type { SearchItem, SearchCategory, SearchResponse } from "@/types/social";
import { stripHtmlToPlainText } from "@/server/common/sanitizer";
import { escapeLikePattern } from "@/server/common/security";
import { TtlLruCache } from "@/server/common/server-cache";

/**
 * Builds search patterns that match Uzbek apostrophe variations and Cyrillic equivalents
 * e.g. "o'zbek", "o‘zbek", "ozbek", "ўzbek" -> matched seamlessly (with LIKE wildcards escaped)
 */
function buildUzbekSearchPatterns(query: string): string[] {
  const trimmed = query.trim().toLowerCase().slice(0, 100);
  if (!trimmed) return [];

  const standardApostrophe = trimmed.replace(/[’‘'`]/g, "'");

  const latinFromCyrillic = standardApostrophe
    .replace(/ў/g, "o'")
    .replace(/ғ/g, "g'")
    .replace(/ш/g, "sh")
    .replace(/ч/g, "ch");

  const strippedApostrophe = latinFromCyrillic.replace(/'/g, "");

  const patternsSet = new Set([
    `%${escapeLikePattern(trimmed)}%`,
    `%${escapeLikePattern(standardApostrophe)}%`,
    `%${escapeLikePattern(latinFromCyrillic)}%`,
    `%${escapeLikePattern(strippedApostrophe)}%`,
    `%${escapeLikePattern(latinFromCyrillic).replace(/'/g, "%")}%`,
  ]);

  return Array.from(patternsSet);
}

const globalSearchCacheHost = globalThis as unknown as {
  __getersSearchCache?: TtlLruCache<SearchResponse>;
};

const serverSearchCache =
  globalSearchCacheHost.__getersSearchCache ??
  (globalSearchCacheHost.__getersSearchCache = new TtlLruCache<SearchResponse>({
    maxEntries: 500,
    defaultTtlMs: 15_000,
  }));

export async function searchContent(
  query: string,
  limit = 20,
  category: SearchCategory = "all"
): Promise<SearchResponse> {
  const q = query.trim();
  const safeLimit = Math.min(Math.max(Number.isFinite(limit) ? limit : 20, 1), 50);

  if (!q) {
    return {
      items: [],
      counts: { all: 0, user: 0, post: 0 },
    };
  }

  const cacheKey = `${q.toLowerCase().slice(0, 100)}_${safeLimit}_${category}`;
  const cached = serverSearchCache.get(cacheKey);
  if (cached) return cached;

  const searchPatterns = buildUzbekSearchPatterns(q);

  try {
    const shouldSearchUsers = category === "all" || category === "user";
    const shouldSearchPosts = category === "all" || category === "post";

    const [matchedUsers, matchedPosts] = await Promise.all([
      shouldSearchUsers
        ? (() => {
            const userConditions = searchPatterns.flatMap((pat) => [
              ilike(users.name, pat),
              ilike(users.handle, pat),
            ]);
            return db
              .select({
                id: users.id,
                name: users.name,
                handle: users.handle,
                role: users.role,
                avatarUrl: users.avatarUrl,
              })
              .from(users)
              .where(and(eq(users.isDeactivated, false), or(...userConditions)))
              .limit(safeLimit);
          })()
        : Promise.resolve([]),

      shouldSearchPosts
        ? (() => {
            const tagConditions = searchPatterns.flatMap((pat) => [
              ilike(tags.normalizedName, pat),
              ilike(tags.name, pat),
            ]);
            const matchingPostIdsByTag = db
              .select({ postId: postTags.postId })
              .from(postTags)
              .innerJoin(tags, eq(postTags.tagId, tags.id))
              .where(and(eq(tags.status, "active"), or(...tagConditions)));

            const postConditions = [
              ...searchPatterns.flatMap((pat) => [
                ilike(posts.title, pat),
                ilike(posts.content, pat),
              ]),
              inArray(posts.id, matchingPostIdsByTag),
            ];

            return db
              .select({
                id: posts.id,
                title: posts.title,
                content: posts.content,
                createdAt: posts.createdAt,
                viewsCount: posts.viewsCount,
                commentsCount: posts.commentsCount,
                postType: posts.postType,
              })
              .from(posts)
              .innerJoin(users, eq(posts.authorId, users.id))
              .where(
                and(
                  isNull(posts.deletedAt),
                  eq(posts.status, "published"),
                  eq(users.isPrivate, false),
                  eq(users.isDeactivated, false),
                  or(...postConditions)
                )
              )
              .orderBy(desc(posts.createdAt))
              .limit(safeLimit);
          })()
        : Promise.resolve([]),
    ]);

    const userItems: SearchItem[] = matchedUsers.map((u) => ({
      id: `user_${u.id}`,
      type: "user",
      title: u.name,
      subtitle: `@${u.handle} • ${u.role}`,
      href: `/dashboard/profile?user=${encodeURIComponent(u.handle)}`,
      badge: "Muallif",
      avatarUrl: u.avatarUrl || undefined,
    }));

    const postItems: SearchItem[] = matchedPosts.map((p) => {
      const cleanSnippet = stripHtmlToPlainText(p.content);
      const formattedDate = p.createdAt
        ? new Date(p.createdAt).toLocaleDateString("uz-UZ", {
            month: "short",
            day: "numeric",
          })
        : undefined;

      const statsText = [
        p.viewsCount ? `${p.viewsCount} ko'rildi` : null,
        p.commentsCount ? `${p.commentsCount} izoh` : null,
      ]
        .filter(Boolean)
        .join(" • ");

      return {
        id: `post_${p.id}`,
        type: "post",
        title: p.title || cleanSnippet.slice(0, 60),
        subtitle: cleanSnippet.slice(0, 110),
        href: `/dashboard/posts/${p.id}`,
        badge: p.postType === "project" ? "Loyiha" : "Post",
        createdAt: formattedDate,
        stats: statsText || undefined,
      };
    });

    let finalItems: SearchItem[] = [];
    if (category === "user") {
      finalItems = userItems;
    } else if (category === "post") {
      finalItems = postItems;
    } else {
      finalItems = [...userItems, ...postItems].slice(0, safeLimit);
    }

    const resultResponse: SearchResponse = {
      items: finalItems,
      counts: {
        all: userItems.length + postItems.length,
        user: userItems.length,
        post: postItems.length,
      },
    };

    serverSearchCache.set(cacheKey, resultResponse, 15_000);
    return resultResponse;
  } catch (err) {
    console.error("[SEARCH] Error executing searchContent:", err);
    return {
      items: [],
      counts: { all: 0, user: 0, post: 0 },
    };
  }
}
