import Link from "next/link";
import {
  Play,
  Calendar,
  Eye,
  MessageSquare,
  Bookmark,
  BookOpen,
  Newspaper,
  Video,
} from "lucide-react";
import type { PublicContentItem } from "@/server/modules/content/seo-content.service";
import type { Locale } from "@/lib/i18n/config";
import { formatSecondsToTime } from "@/lib/seo/slugify";

function getHref(item: PublicContentItem, locale: Locale): string {
  const seg =
    item.contentKind === "video"
      ? "videos"
      : item.contentKind === "news"
      ? "news"
      : "articles";
  return `/${locale}/${seg}/${item.slug}`;
}

function getKindMeta(kind: PublicContentItem["contentKind"], locale: Locale) {
  if (kind === "video") {
    return {
      label: locale === "uz" ? "Video" : locale === "ru" ? "Видео" : "Video",
      cls: "bg-white/90 dark:bg-[#05181a]/85 text-emerald-700 dark:text-[#2dd4bf] border-emerald-500/30 dark:border-[#2dd4bf]/35",
      Icon: Video,
    };
  }
  if (kind === "news") {
    return {
      label: locale === "uz" ? "Yangilik" : locale === "ru" ? "Новость" : "News",
      cls: "bg-white/90 dark:bg-[#1a1306]/85 text-amber-700 dark:text-amber-300 border-amber-500/30 dark:border-amber-400/35",
      Icon: Newspaper,
    };
  }
  return {
    label: locale === "uz" ? "Maqola" : locale === "ru" ? "Статья" : "Article",
    cls: "bg-white/90 dark:bg-[#05181a]/85 text-teal-700 dark:text-[#2dd4bf] border-teal-500/30 dark:border-[#2dd4bf]/35",
    Icon: BookOpen,
  };
}

function formatCompactCount(count: number): string {
  if (count >= 1_000_000) {
    return `${(count / 1_000_000).toFixed(1).replace(/\.0$/, "")}M`;
  }
  if (count >= 1_000) {
    return `${(count / 1_000).toFixed(1).replace(/\.0$/, "")}K`;
  }
  return String(count);
}

export function ContentCard({
  item,
  locale,
}: {
  item: PublicContentItem;
  locale: Locale;
}) {
  const href = getHref(item, locale);
  const kindMeta = getKindMeta(item.contentKind, locale);

  const formattedDate = new Intl.DateTimeFormat(
    locale === "ru" ? "ru-RU" : locale === "en" ? "en-US" : "uz-UZ",
    { day: "numeric", month: "short", year: "numeric" }
  ).format(new Date(item.publishedAt));

  return (
    <article className="group flex flex-col justify-between rounded-2xl bg-white dark:bg-[#071214]/90 border border-slate-200/90 dark:border-white/[0.08] hover:border-teal-500/45 dark:hover:border-[#2dd4bf]/45 shadow-xs hover:shadow-lg dark:hover:shadow-[0_18px_40px_-16px_rgba(45,212,191,0.22)] transition-all duration-300 overflow-hidden">
      {/* Media / Cover */}
      <Link
        href={href}
        className="relative block aspect-[16/10] w-full bg-slate-100 dark:bg-[#0b1a1d] overflow-hidden"
      >
        {item.coverImageUrl ? (
          // eslint-disable-next-line @next/next/no-img-element
          <img
            src={item.coverImageUrl}
            alt={item.coverImageAlt || item.title}
            className="w-full h-full object-cover group-hover:scale-[1.04] transition-transform duration-500"
            loading="lazy"
          />
        ) : (
          <div className="w-full h-full flex flex-col items-center justify-center p-6 bg-gradient-to-br from-slate-100 to-slate-200/70 dark:from-[#0a1d20] dark:to-[#040c0d] text-center">
            <kindMeta.Icon className="w-8 h-8 text-[#2dd4bf]/75 mb-2" />
            <span className="text-xs font-bold text-slate-600 dark:text-slate-300 line-clamp-2">
              {item.title}
            </span>
          </div>
        )}

        {/* Subtle bottom vignette for sleek card transition */}
        <div
          aria-hidden="true"
          className="pointer-events-none absolute inset-x-0 bottom-0 h-16 bg-gradient-to-t from-black/45 via-black/10 to-transparent"
        />

        {/* Top badge */}
        <div className="absolute top-3 left-3 flex items-center gap-1.5">
          <span
            className={`inline-flex items-center gap-1.5 px-2.5 py-1 rounded-full text-[11px] font-semibold border backdrop-blur-md ${kindMeta.cls}`}
          >
            <kindMeta.Icon className="w-3 h-3" />
            {kindMeta.label}
          </span>
        </div>

        {/* Video play overlay + duration */}
        {item.contentKind === "video" && (
          <>
            <div className="absolute inset-0 bg-black/20 group-hover:bg-black/35 transition-colors flex items-center justify-center">
              <div className="size-12 rounded-full bg-[#2dd4bf] text-[#031312] flex items-center justify-center shadow-lg group-hover:scale-110 transition-transform">
                <Play className="w-5 h-5 fill-current ml-0.5" />
              </div>
            </div>
            {item.videoDurationSeconds ? (
              <span className="absolute bottom-2.5 right-2.5 px-2 py-0.5 rounded-md bg-black/80 text-white text-[11px] font-mono font-semibold">
                {formatSecondsToTime(item.videoDurationSeconds)}
              </span>
            ) : null}
          </>
        )}
      </Link>

      {/* Body */}
      <div className="p-4 sm:p-5 flex-1 flex flex-col justify-between gap-4">
        <Link href={href} className="block">
          <h3 className="text-[15px] sm:text-base font-bold text-slate-950 dark:text-white group-hover:text-teal-600 dark:group-hover:text-[#2dd4bf] transition-colors line-clamp-2 leading-snug">
            {item.title}
          </h3>
        </Link>

        {/* Footer Metadata Row */}
        <div className="pt-3 border-t border-slate-100 dark:border-white/[0.06] flex items-center justify-between gap-2 text-[11px] text-slate-500 dark:text-slate-400">
          <div className="flex items-center gap-3.5 min-w-0">
            <time
              dateTime={item.publishedAt}
              className="inline-flex items-center gap-1.5 whitespace-nowrap"
            >
              <Calendar className="w-3.5 h-3.5 text-slate-400 dark:text-slate-500 shrink-0" />
              <span>{formattedDate}</span>
            </time>
            <span className="inline-flex items-center gap-1 whitespace-nowrap">
              <Eye className="w-3.5 h-3.5 text-slate-400 dark:text-slate-500 shrink-0" />
              <span>{formatCompactCount(item.viewsCount)}</span>
            </span>
            <span className="inline-flex items-center gap-1 whitespace-nowrap">
              <MessageSquare className="w-3.5 h-3.5 text-slate-400 dark:text-slate-500 shrink-0" />
              <span>{formatCompactCount(item.commentsCount)}</span>
            </span>
          </div>

          <Link
            href={href}
            aria-label={item.title}
            className="text-slate-400 dark:text-slate-500 hover:text-teal-600 dark:hover:text-[#2dd4bf] transition-colors shrink-0"
          >
            <Bookmark className="w-3.5 h-3.5" />
          </Link>
        </div>
      </div>
    </article>
  );
}
