import type { Metadata } from "next";
import Link from "next/link";
import Image from "next/image";
import { notFound } from "next/navigation";
import { isValidLocale, type Locale } from "@/lib/i18n/config";
import { SITE_CONFIG, getCanonicalUrl, getLanguageAlternates } from "@/lib/seo/config";
import {
  generateWebSiteSchema,
  generateOrganizationSchema,
  generateFAQSchema,
} from "@/lib/seo/schema";
import { PublicNavbar } from "@/components/seo/public-navbar";
import { serializeJsonLd } from "@/lib/security/safe-output";
import { PublicFooter } from "@/components/seo/public-footer";
import { ContentCard } from "@/components/seo/content-card";
import { getPublishedContentList } from "@/server/modules/content/seo-content.service";
import { TOPICS_DATA } from "@/lib/seo/data/topics";
import { GLOSSARY_DATA } from "@/lib/seo/data/glossary";
import { CHEATSHEETS_DATA } from "@/lib/seo/data/cheatsheets";
import { INTERVIEW_PREP_DATA } from "@/lib/seo/data/interviews";
import {
  ArrowRight,
  BookOpen,
  Code2,
  FileText,
  Layers,
  Terminal,
  Users,
  Zap,
} from "lucide-react";

export const revalidate = 60;

export async function generateMetadata({
  params,
}: {
  params: Promise<{ locale: string }>;
}): Promise<Metadata> {
  const { locale } = await params;
  if (!isValidLocale(locale)) return {};

  const title =
    locale === "uz"
      ? "Geters — Bilim, yangilik va g‘oyalar olami"
      : locale === "ru"
        ? "Geters — Мир знаний, новостей и идей"
        : "Geters — World of Knowledge, News & Ideas";

  const description =
    locale === "uz"
      ? "Texnologiya, biznes, ilm-fan, ta’lim, sport, madaniyat va boshqa ko‘plab yo‘nalishlarda qiziqarli maqolalar, dolzarb yangiliklar va foydali bilimlar bir platformada."
      : SITE_CONFIG.description[locale];
  const canonicalUrl = getCanonicalUrl("", locale);
  const alternates = getLanguageAlternates("");

  return {
    title,
    description,
    keywords: SITE_CONFIG.keywords[locale],
    alternates: {
      canonical: canonicalUrl,
      languages: alternates,
    },
    openGraph: {
      title,
      description,
      url: canonicalUrl,
      siteName: SITE_CONFIG.name,
      type: "website",
      images: [
        {
          url: "/logo.png",
          width: 512,
          height: 512,
          alt: "Geters Platformasi",
        },
      ],
    },
    twitter: {
      card: "summary",
      title,
      description,
      images: ["/logo.png"],
    },
    robots: {
      index: true,
      follow: true,
      googleBot: {
        index: true,
        follow: true,
        "max-snippet": -1,
        "max-image-preview": "large",
      },
    },
  };
}

export default async function LocaleHomePage({
  params,
}: {
  params: Promise<{ locale: string }>;
}) {
  const { locale } = await params;
  if (!isValidLocale(locale)) {
    notFound();
  }

  const typedLocale = locale as Locale;

  const faqs = [
    {
      question:
        typedLocale === "uz"
          ? "Geters platformasi kimlar uchun mo'ljallangan?"
          : typedLocale === "ru"
            ? "Для кого создана платформа Geters?"
            : "Who is Geters platform designed for?",
      answer:
        typedLocale === "uz"
          ? "Platforma texnologiya, biznes, ilm-fan, ta'lim, sport, madaniyat va boshqa yo'nalishlarda bilim olish, dolzarb yangiliklarni kuzatish hamda o'z tajribasini ulashishni istagan barcha uchun mo'ljallangan."
          : typedLocale === "ru"
            ? "Платформа объединяет читателей, авторов, исследователей и специалистов из сфер технологий, бизнеса, науки, образования, спорта и культуры."
            : "The platform is built for curious minds, creators, and professionals seeking insightful articles, timely news, and practical knowledge across technology, business, science, education, sports, and culture.",
    },
    {
      question:
        typedLocale === "uz"
          ? "Bilimlar bazasi (Knowledge Hub) bepulmi?"
          : typedLocale === "ru"
            ? "База знаний (Knowledge Hub) бесплатна?"
            : "Is the Knowledge Hub free to access?",
      answer:
        typedLocale === "uz"
          ? "Ha, barcha maqolalar, qo'llanmalar, lug'atlar, cheatsheetlar va tayyorgarlik materiallari barcha uchun ochiq."
          : typedLocale === "ru"
            ? "Да, все руководства, шпаргалки, статьи и глоссарий терминов полностью открыты для всех читателей."
            : "Yes, all guides, cheat sheets, glossaries, and learning materials are open to the community.",
    },
    {
      question:
        typedLocale === "uz"
          ? "Platformada qanday yo'nalishlar yoritilgan?"
          : typedLocale === "ru"
            ? "Какие направления освещаются на платформе?"
            : "Which topics are covered on the platform?",
      answer:
        typedLocale === "uz"
          ? "Texnologiya, biznes, ilm-fan, ta'lim, sport, madaniyat, sun'iy intellekt, dasturlash va boshqa ko'plab dolzarb mavzular yoritib boriladi."
          : typedLocale === "ru"
            ? "Технологии, бизнес, наука, образование, спорт, культура, искусственный интеллект, разработка и многие другие актуальные направления."
            : "Technology, business, science, education, sports, culture, AI, software engineering, and many more areas of knowledge.",
    },
  ];

  const websiteSchema = generateWebSiteSchema(typedLocale);
  const organizationSchema = generateOrganizationSchema();
  const faqSchema = generateFAQSchema(faqs);

  const [articlesRes, newsRes] = await Promise.all([
    getPublishedContentList({ kind: "article", limit: 3, page: 1 }),
    getPublishedContentList({ kind: "news", limit: 3, page: 1 }),
  ]);

  const heroTexts = {
    uz: {
      badge: "Bilim va Media Platforma",
      titleStart: "Bilim,",
      titleHighlight: "yangilik va g‘oyalar",
      titleEnd: "olami",
      description:
        "Texnologiya, biznes, ilm-fan, ta’lim, sport, madaniyat va boshqa ko‘plab yo‘nalishlarda qiziqarli maqolalar, dolzarb yangiliklar va foydali bilimlar bir platformada.",
      exploreArticles: "Maqolalarni O‘qish",
      exploreNews: "Yangiliklar",
      statReadersLabel: "O‘quvchilar",
      statArticlesLabel: "Maqolalar",
      statTopicsLabel: "Yo‘nalishlar",
      articlesEyebrow: "Maqolalar",
      articlesHeading: "So‘nggi Maqolalar",
      allArticles: "Barcha maqolalar",
      newsEyebrow: "Yangiliklar",
      newsHeading: "Dolzarb Yangiliklar",
      allNews: "Barcha yangiliklar",
      techHeading: "Bilimlar va Yo‘nalishlar Katalogi",
      techSub: "Har bir mavzu bo‘yicha chuqur tahlil, qo‘llanmalar va amaliy misollar",
      viewAll: "Barchasini ko‘rish",
      readMore: "Batafsil o‘qish",
      glossaryHeading: "Atamalar va Tushunchalar Lug‘ati",
      glossarySub: "Murakkab tushunchalarning sodda va aniq izohlari",
      goGlossary: "Lug‘atga o‘tish",
      cheatsheetsHeading: "Foydali Cheat Sheetlar",
      cheatsheetsSub: "Ishingizni tezlashtiruvchi qisqa qo‘llanmalar va andozalar",
      interviewsHeading: "Intervyu Tayyorgarligi",
      interviewsSub: "Real savollar, amaliy tahlillar va tayyorgarlik yo‘riqnomalari",
      faqHeading: "Ko‘p So‘raladigan Savollar",
      ctaTitle: "O‘z tajribangiz va bilimlaringizni ulashing",
      ctaSub:
        "Geters Studio orqali maqola yoki yangilik joylang va minglab o‘quvchilarga yetib boring.",
      ctaBtn: "Studio‘da Yozish",
      knowledgeBase: "Bilimlar Bazasi",
    },
    ru: {
      badge: "Медиа и Платформа Знаний",
      titleStart: "Мир",
      titleHighlight: "знаний, новостей",
      titleEnd: "и идей",
      description:
        "Интересные статьи, актуальные новости и полезные знания о технологиях, бизнесе, науке, образовании, спорте, культуре и многом другом на одной платформе.",
      exploreArticles: "Читать Статьи",
      exploreNews: "Новости",
      statReadersLabel: "Читателей",
      statArticlesLabel: "Статей",
      statTopicsLabel: "Направлений",
      articlesEyebrow: "Статьи",
      articlesHeading: "Последние Статьи",
      allArticles: "Все статьи",
      newsEyebrow: "Новости",
      newsHeading: "Актуальные Новости",
      allNews: "Все новости",
      techHeading: "Каталог знаний и направлений",
      techSub: "Глубокий разбор тем, руководства и практические примеры",
      viewAll: "Смотреть все",
      readMore: "Подробнее",
      glossaryHeading: "Глоссарий терминов",
      glossarySub: "Понятные объяснения ключевых концепций",
      goGlossary: "Открыть глоссарий",
      cheatsheetsHeading: "Полезные шпаргалки",
      cheatsheetsSub: "Справочники команд и шаблонов для повседневной работы",
      interviewsHeading: "Подготовка к собеседованиям",
      interviewsSub: "Реальные вопросы и разбор практических кейсов",
      faqHeading: "Часто задаваемые вопросы",
      ctaTitle: "Делитесь опытом и знаниями с тысячами читателей",
      ctaSub: "Публикуйте статьи и новости в Geters Studio с автоматической SEO-оптимизацией.",
      ctaBtn: "Начать публикацию",
      knowledgeBase: "База Знаний",
    },
    en: {
      badge: "Knowledge & Media Platform",
      titleStart: "World of",
      titleHighlight: "Knowledge, News",
      titleEnd: "& Ideas",
      description:
        "Engaging articles, timely news, and practical knowledge across technology, business, science, education, sports, culture, and many more fields — all in one platform.",
      exploreArticles: "Read Articles",
      exploreNews: "Latest News",
      statReadersLabel: "Readers",
      statArticlesLabel: "Articles",
      statTopicsLabel: "Topics",
      articlesEyebrow: "Articles",
      articlesHeading: "Latest Articles",
      allArticles: "All articles",
      newsEyebrow: "News",
      newsHeading: "Trending News",
      allNews: "All news",
      techHeading: "Knowledge & Topics Directory",
      techSub: "In-depth guides, practical analyses, and curated examples",
      viewAll: "View all",
      readMore: "Read more",
      glossaryHeading: "Terms & Concepts Glossary",
      glossarySub: "Crystal-clear definitions and explanations for complex topics",
      goGlossary: "Open glossary",
      cheatsheetsHeading: "Practical Cheat Sheets",
      cheatsheetsSub: "Quick-reference guides and templates to accelerate your workflow",
      interviewsHeading: "Interview Preparation",
      interviewsSub: "Real questions, deep-dives, and structured study guides",
      faqHeading: "Frequently Asked Questions",
      ctaTitle: "Share your knowledge and ideas with the world",
      ctaSub: "Publish articles and news directly from Geters Studio with built-in SEO.",
      ctaBtn: "Open Studio",
      knowledgeBase: "Knowledge Base",
    },
  }[typedLocale];

  const heroStats = [
    { icon: Users, value: "12.5K+", label: heroTexts.statReadersLabel },
    { icon: FileText, value: "3.2K+", label: heroTexts.statArticlesLabel },
    { icon: Layers, value: "15+", label: heroTexts.statTopicsLabel },
  ];

  return (
    <>
      {/* Schema.org Structured Data */}
      <script
        type="application/ld+json"
        dangerouslySetInnerHTML={{ __html: serializeJsonLd(websiteSchema) }}
      />
      <script
        type="application/ld+json"
        dangerouslySetInnerHTML={{ __html: serializeJsonLd(organizationSchema) }}
      />
      <script
        type="application/ld+json"
        dangerouslySetInnerHTML={{ __html: serializeJsonLd(faqSchema) }}
      />

      <div className="min-h-screen flex flex-col bg-slate-50 dark:bg-[#020809] text-slate-900 dark:text-slate-100 transition-colors">
        <PublicNavbar />

        <main className="flex-1">
          {/* Hero Section with uploaded background image */}
          <section className="relative overflow-hidden bg-[#020a0b] text-white">
            {/* Uploaded Atmospheric Background Image */}
            <div aria-hidden="true" className="absolute inset-0 pointer-events-none select-none">
              <Image
                src="/images/hero-bg.jpg"
                alt=""
                fill
                priority
                sizes="100vw"
                className="object-cover object-center scale-[1.02]"
              />
              {/* Readability gradient on left + seamless top/bottom blend */}
              <div className="absolute inset-0 bg-gradient-to-r from-[#02090a]/85 via-[#02090a]/45 to-transparent" />
              <div className="absolute inset-x-0 top-0 h-24 bg-gradient-to-b from-[#02090a]/75 to-transparent" />
              <div className="absolute inset-x-0 bottom-0 h-28 bg-gradient-to-t from-slate-50 dark:from-[#020809] via-transparent to-transparent" />
            </div>

            <div className="relative mx-auto max-w-7xl px-4 sm:px-6 lg:px-8 pt-12 pb-16 sm:pt-16 sm:pb-20 lg:pt-20 lg:pb-24">
              <div className="min-h-[380px] sm:min-h-[420px] lg:min-h-[460px] flex items-center">
                <div className="max-w-2xl space-y-6">
                  {/* Pill Badge */}
                  <div className="inline-flex items-center gap-2 px-3.5 py-1.5 rounded-full border border-emerald-400/25 bg-[#051d1f]/75 backdrop-blur-md text-xs font-semibold text-[#5eead4] shadow-[0_0_24px_rgba(45,212,191,0.12)]">
                    <Zap className="h-3.5 w-3.5 text-[#2dd4bf]" />
                    <span>{heroTexts.badge}</span>
                  </div>

                  {/* Headline */}
                  <h1 className="text-4xl sm:text-5xl lg:text-[56px] font-extrabold tracking-tight text-white leading-[1.08]">
                    {heroTexts.titleStart}{" "}
                    <span className="bg-gradient-to-r from-[#2dd4bf] via-[#34d399] to-[#5eead4] bg-clip-text text-transparent">
                      {heroTexts.titleHighlight}
                    </span>{" "}
                    {heroTexts.titleEnd}
                  </h1>

                  {/* Description */}
                  <p className="text-sm sm:text-base lg:text-[16px] text-slate-300/90 leading-relaxed max-w-xl font-normal">
                    {heroTexts.description}
                  </p>

                  {/* CTA Buttons */}
                  <div className="flex flex-wrap items-center gap-3.5 pt-1">
                    <Link
                      href={`/${locale}/articles`}
                      className="inline-flex items-center gap-2.5 px-6 py-3 text-sm font-bold rounded-full bg-gradient-to-r from-[#14b8a6] to-[#2dd4bf] hover:brightness-110 text-[#031312] shadow-[0_0_28px_rgba(45,212,191,0.35)] hover:shadow-[0_0_38px_rgba(45,212,191,0.5)] transition-all hover:scale-[1.02]"
                    >
                      <BookOpen className="h-4 w-4" />
                      <span>{heroTexts.exploreArticles}</span>
                      <ArrowRight className="h-4 w-4" />
                    </Link>

                    <Link
                      href={`/${locale}/news`}
                      className="inline-flex items-center gap-2 px-6 py-3 text-sm font-semibold rounded-full border border-white/15 bg-white/[0.05] hover:bg-white/[0.1] hover:border-[#2dd4bf]/45 text-white backdrop-blur-md transition-all"
                    >
                      <Layers className="h-4 w-4 text-[#2dd4bf]" />
                      <span>{heroTexts.exploreNews}</span>
                    </Link>
                  </div>

                  {/* Stats Row */}
                  <div className="flex flex-wrap items-center gap-6 sm:gap-9 pt-4">
                    {heroStats.map(({ icon: StatIcon, value, label }) => (
                      <div key={label} className="flex items-center gap-3">
                        <div className="flex h-10 w-10 items-center justify-center rounded-xl border border-white/10 bg-white/[0.04] backdrop-blur-sm text-slate-300">
                          <StatIcon className="h-4 w-4 text-[#2dd4bf]" />
                        </div>
                        <div>
                          <div className="text-base sm:text-lg font-extrabold text-white leading-tight">
                            {value}
                          </div>
                          <div className="text-[11px] font-medium text-slate-400">
                            {label}
                          </div>
                        </div>
                      </div>
                    ))}
                  </div>
                </div>
              </div>
            </div>
          </section>

          {/* Live Editorial Showcase: Maqolalar & Yangiliklar */}
          {(articlesRes.items.length > 0 || newsRes.items.length > 0) && (
            <section className="relative py-14 md:py-20 border-b border-slate-200/80 dark:border-white/[0.06] space-y-16">
              {articlesRes.items.length > 0 && (
                <div className="mx-auto max-w-7xl px-4 sm:px-6 lg:px-8 space-y-7">
                  <div className="flex flex-col sm:flex-row sm:items-end justify-between gap-4">
                    <div>
                      <div className="inline-flex items-center gap-3">
                        <span className="text-[11px] font-bold uppercase tracking-[0.16em] text-teal-600 dark:text-[#2dd4bf]">
                          {heroTexts.articlesEyebrow}
                        </span>
                        <span className="h-[1.5px] w-10 bg-gradient-to-r from-[#2dd4bf] to-transparent" />
                      </div>
                      <h2 className="text-2xl sm:text-3xl font-extrabold tracking-tight text-slate-950 dark:text-white mt-1.5">
                        {heroTexts.articlesHeading}
                      </h2>
                    </div>

                    <Link
                      href={`/${locale}/articles`}
                      className="inline-flex items-center gap-2 self-start sm:self-auto px-4 py-2 rounded-full border border-slate-200 dark:border-emerald-400/20 bg-white dark:bg-white/[0.03] hover:border-teal-500/50 dark:hover:border-[#2dd4bf]/50 text-xs font-semibold text-slate-700 dark:text-slate-200 hover:text-teal-600 dark:hover:text-[#2dd4bf] transition-all shrink-0"
                    >
                      <span>{heroTexts.allArticles}</span>
                      <ArrowRight className="w-3.5 h-3.5" />
                    </Link>
                  </div>

                  <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-6">
                    {articlesRes.items.map((item) => (
                      <ContentCard key={item.id} item={item} locale={typedLocale} />
                    ))}
                  </div>
                </div>
              )}

              {newsRes.items.length > 0 && (
                <div className="mx-auto max-w-7xl px-4 sm:px-6 lg:px-8 space-y-7">
                  <div className="flex flex-col sm:flex-row sm:items-end justify-between gap-4">
                    <div>
                      <div className="inline-flex items-center gap-3">
                        <span className="text-[11px] font-bold uppercase tracking-[0.16em] text-amber-600 dark:text-amber-400">
                          {heroTexts.newsEyebrow}
                        </span>
                        <span className="h-[1.5px] w-10 bg-gradient-to-r from-amber-400 to-transparent" />
                      </div>
                      <h2 className="text-2xl sm:text-3xl font-extrabold tracking-tight text-slate-950 dark:text-white mt-1.5">
                        {heroTexts.newsHeading}
                      </h2>
                    </div>

                    <Link
                      href={`/${locale}/news`}
                      className="inline-flex items-center gap-2 self-start sm:self-auto px-4 py-2 rounded-full border border-slate-200 dark:border-amber-400/20 bg-white dark:bg-white/[0.03] hover:border-amber-500/50 text-xs font-semibold text-slate-700 dark:text-slate-200 hover:text-amber-600 dark:hover:text-amber-400 transition-all shrink-0"
                    >
                      <span>{heroTexts.allNews}</span>
                      <ArrowRight className="w-3.5 h-3.5" />
                    </Link>
                  </div>

                  <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-6">
                    {newsRes.items.map((item) => (
                      <ContentCard key={item.id} item={item} locale={typedLocale} />
                    ))}
                  </div>
                </div>
              )}
            </section>
          )}

          {/* Section 1: Knowledge & Topics Directory */}
          <section className="py-16 md:py-24 border-b border-slate-200/80 dark:border-white/[0.06]">
            <div className="mx-auto max-w-7xl px-4 sm:px-6 lg:px-8">
              <div className="flex flex-col md:flex-row md:items-end justify-between mb-10 gap-4">
                <div>
                  <h2 className="text-2xl sm:text-3xl font-extrabold tracking-tight text-slate-900 dark:text-white">
                    {heroTexts.techHeading}
                  </h2>
                  <p className="text-sm text-slate-600 dark:text-slate-400 mt-1.5 font-normal">
                    {heroTexts.techSub}
                  </p>
                </div>
                <Link
                  href={`/${locale}/hub`}
                  className="inline-flex items-center gap-2 self-start md:self-auto px-4 py-2 rounded-full border border-slate-200 dark:border-white/10 bg-white dark:bg-white/[0.03] hover:border-[#2dd4bf]/50 text-xs font-semibold text-teal-700 dark:text-[#2dd4bf] transition-all"
                >
                  <span>{heroTexts.viewAll}</span>
                  <ArrowRight className="h-3.5 w-3.5" />
                </Link>
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-6">
                {TOPICS_DATA.slice(0, 6).map((topic) => (
                  <Link
                    key={topic.slug}
                    href={`/${locale}/hub/${topic.slug}`}
                    className="group relative flex flex-col justify-between p-6 rounded-2xl border border-slate-200/90 dark:border-white/[0.08] bg-white dark:bg-[#071214]/85 hover:border-teal-500/50 dark:hover:border-[#2dd4bf]/45 hover:shadow-lg dark:hover:shadow-[0_18px_36px_-18px_rgba(45,212,191,0.2)] transition-all"
                  >
                    <div>
                      <div className="flex items-center justify-between mb-4">
                        <span className="text-3xl">{topic.icon}</span>
                        <span className="text-[10px] font-bold uppercase tracking-wider px-2.5 py-0.5 rounded-full bg-slate-100 dark:bg-white/[0.06] text-slate-600 dark:text-emerald-200/80 border border-transparent dark:border-white/[0.06]">
                          {topic.category}
                        </span>
                      </div>
                      <h3 className="text-base font-bold text-slate-900 dark:text-white group-hover:text-teal-600 dark:group-hover:text-[#2dd4bf] transition-colors">
                        {topic.title[typedLocale]}
                      </h3>
                      <p className="text-xs text-slate-600 dark:text-slate-400 mt-2.5 line-clamp-3 leading-relaxed">
                        {topic.shortDescription[typedLocale]}
                      </p>
                    </div>

                    <div className="mt-5 flex items-center gap-1 text-xs font-semibold text-teal-600 dark:text-[#2dd4bf]">
                      <span>{heroTexts.readMore}</span>
                      <ArrowRight className="h-3 w-3 group-hover:translate-x-1 transition-transform" />
                    </div>
                  </Link>
                ))}
              </div>
            </div>
          </section>

          {/* Section 2: Glossary */}
          <section className="py-16 md:py-24 bg-slate-100/50 dark:bg-[#040d0f]/70 border-b border-slate-200/80 dark:border-white/[0.06]">
            <div className="mx-auto max-w-7xl px-4 sm:px-6 lg:px-8">
              <div className="flex flex-col md:flex-row md:items-end justify-between mb-10 gap-4">
                <div>
                  <h2 className="text-2xl sm:text-3xl font-extrabold tracking-tight text-slate-900 dark:text-white">
                    {heroTexts.glossaryHeading}
                  </h2>
                  <p className="text-sm text-slate-600 dark:text-slate-400 mt-1.5 font-normal">
                    {heroTexts.glossarySub}
                  </p>
                </div>
                <Link
                  href={`/${locale}/glossary`}
                  className="inline-flex items-center gap-2 self-start md:self-auto px-4 py-2 rounded-full border border-slate-200 dark:border-white/10 bg-white dark:bg-white/[0.03] hover:border-[#2dd4bf]/50 text-xs font-semibold text-teal-700 dark:text-[#2dd4bf] transition-all"
                >
                  <span>{heroTexts.goGlossary}</span>
                  <ArrowRight className="h-3.5 w-3.5" />
                </Link>
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-6">
                {GLOSSARY_DATA.map((item) => (
                  <Link
                    key={item.slug}
                    href={`/${locale}/glossary/${item.slug}`}
                    className="group p-5 rounded-2xl border border-slate-200/90 dark:border-white/[0.08] bg-white dark:bg-[#071214]/85 hover:border-teal-500/50 dark:hover:border-[#2dd4bf]/45 hover:shadow-md transition-all flex flex-col justify-between"
                  >
                    <div>
                      <div className="flex items-center justify-between mb-2">
                        <span className="text-[10px] font-bold uppercase tracking-wider text-teal-600 dark:text-[#2dd4bf]">
                          {item.category}
                        </span>
                        <BookOpen className="h-4 w-4 text-slate-400 dark:text-slate-500" />
                      </div>
                      <h3 className="text-sm font-bold text-slate-900 dark:text-white group-hover:text-teal-600 dark:group-hover:text-[#2dd4bf] transition-colors">
                        {item.term[typedLocale]}
                      </h3>
                      <p className="text-xs text-slate-600 dark:text-slate-400 mt-2 line-clamp-3 leading-relaxed">
                        {item.shortDefinition[typedLocale]}
                      </p>
                    </div>
                    <div className="mt-4 flex items-center gap-1 text-xs font-semibold text-teal-600 dark:text-[#2dd4bf]">
                      <span>{heroTexts.readMore}</span>
                      <ArrowRight className="h-3 w-3 group-hover:translate-x-1 transition-transform" />
                    </div>
                  </Link>
                ))}
              </div>
            </div>
          </section>

          {/* Section 3: Cheatsheets & Interview */}
          <section className="py-16 md:py-24 border-b border-slate-200/80 dark:border-white/[0.06]">
            <div className="mx-auto max-w-7xl px-4 sm:px-6 lg:px-8">
              <div className="grid grid-cols-1 lg:grid-cols-2 gap-12">
                {/* Cheatsheets */}
                <div>
                  <div className="flex items-center justify-between mb-6">
                    <div>
                      <h2 className="text-xl sm:text-2xl font-extrabold tracking-tight text-slate-900 dark:text-white">
                        {heroTexts.cheatsheetsHeading}
                      </h2>
                      <p className="text-xs text-slate-600 dark:text-slate-400 mt-1 font-normal">
                        {heroTexts.cheatsheetsSub}
                      </p>
                    </div>
                    <Link
                      href={`/${locale}/cheatsheets`}
                      className="text-xs font-semibold text-teal-600 dark:text-[#2dd4bf] hover:underline shrink-0"
                    >
                      {heroTexts.viewAll}
                    </Link>
                  </div>

                  <div className="space-y-3.5">
                    {CHEATSHEETS_DATA.map((sheet) => (
                      <Link
                        key={sheet.slug}
                        href={`/${locale}/cheatsheets/${sheet.slug}`}
                        className="group flex items-center justify-between p-4 rounded-2xl border border-slate-200/90 dark:border-white/[0.08] bg-white dark:bg-[#071214]/85 hover:border-teal-500/50 dark:hover:border-[#2dd4bf]/45 shadow-2xs hover:shadow-sm transition-all"
                      >
                        <div className="flex items-center gap-3.5">
                          <div className="flex h-10 w-10 items-center justify-center rounded-xl bg-teal-50 dark:bg-[#2dd4bf]/10 border border-teal-200/60 dark:border-[#2dd4bf]/20 text-teal-600 dark:text-[#2dd4bf] shrink-0">
                            <Terminal className="h-5 w-5" />
                          </div>
                          <div>
                            <h3 className="text-xs sm:text-sm font-bold text-slate-900 dark:text-white group-hover:text-teal-600 dark:group-hover:text-[#2dd4bf] transition-colors">
                              {sheet.title[typedLocale]}
                            </h3>
                            <p className="text-[11px] text-slate-600 dark:text-slate-400 line-clamp-1 mt-0.5">
                              {sheet.shortDescription[typedLocale]}
                            </p>
                          </div>
                        </div>
                        <ArrowRight className="h-4 w-4 text-slate-400 dark:text-slate-500 group-hover:text-[#2dd4bf] group-hover:translate-x-0.5 transition-all shrink-0" />
                      </Link>
                    ))}
                  </div>
                </div>

                {/* Interviews */}
                <div>
                  <div className="flex items-center justify-between mb-6">
                    <div>
                      <h2 className="text-xl sm:text-2xl font-extrabold tracking-tight text-slate-900 dark:text-white">
                        {heroTexts.interviewsHeading}
                      </h2>
                      <p className="text-xs text-slate-600 dark:text-slate-400 mt-1 font-normal">
                        {heroTexts.interviewsSub}
                      </p>
                    </div>
                    <Link
                      href={`/${locale}/interview-prep`}
                      className="text-xs font-semibold text-teal-600 dark:text-[#2dd4bf] hover:underline shrink-0"
                    >
                      {heroTexts.viewAll}
                    </Link>
                  </div>

                  <div className="space-y-3.5">
                    {INTERVIEW_PREP_DATA.map((interview) => (
                      <Link
                        key={interview.slug}
                        href={`/${locale}/interview-prep/${interview.slug}`}
                        className="group flex items-center justify-between p-4 rounded-2xl border border-slate-200/90 dark:border-white/[0.08] bg-white dark:bg-[#071214]/85 hover:border-teal-500/50 dark:hover:border-[#2dd4bf]/45 shadow-2xs hover:shadow-sm transition-all"
                      >
                        <div className="flex items-center gap-3.5">
                          <div className="flex h-10 w-10 items-center justify-center rounded-xl bg-teal-50 dark:bg-[#2dd4bf]/10 border border-teal-200/60 dark:border-[#2dd4bf]/20 text-teal-600 dark:text-[#2dd4bf] shrink-0">
                            <Code2 className="h-5 w-5" />
                          </div>
                          <div>
                            <h3 className="text-xs sm:text-sm font-bold text-slate-900 dark:text-white group-hover:text-teal-600 dark:group-hover:text-[#2dd4bf] transition-colors">
                              {interview.title[typedLocale]}
                            </h3>
                            <p className="text-[11px] text-slate-600 dark:text-slate-400 line-clamp-1 mt-0.5">
                              Daraja: {interview.level} • {interview.questions.length} ta savol
                            </p>
                          </div>
                        </div>
                        <ArrowRight className="h-4 w-4 text-slate-400 dark:text-slate-500 group-hover:text-[#2dd4bf] group-hover:translate-x-0.5 transition-all shrink-0" />
                      </Link>
                    ))}
                  </div>
                </div>
              </div>
            </div>
          </section>

          {/* Section 4: FAQ */}
          <section className="py-16 md:py-24 border-b border-slate-200/80 dark:border-white/[0.06] bg-slate-100/40 dark:bg-[#040d0f]/70">
            <div className="mx-auto max-w-4xl px-4 sm:px-6 lg:px-8">
              <h2 className="text-2xl sm:text-3xl font-extrabold tracking-tight text-slate-900 dark:text-white text-center mb-10">
                {heroTexts.faqHeading}
              </h2>
              <div className="space-y-4">
                {faqs.map((faq, idx) => (
                  <div
                    key={idx}
                    className="p-5 sm:p-6 rounded-2xl border border-slate-200/90 dark:border-white/[0.08] bg-white dark:bg-[#071214]/90 shadow-2xs"
                  >
                    <h3 className="text-sm sm:text-base font-bold text-slate-900 dark:text-white">
                      {faq.question}
                    </h3>
                    <p className="text-xs sm:text-sm text-slate-600 dark:text-slate-400 mt-2.5 leading-relaxed font-normal">
                      {faq.answer}
                    </p>
                  </div>
                ))}
              </div>
            </div>
          </section>

          {/* Section 5: CTA */}
          <section className="py-16 md:py-20 relative overflow-hidden">
            <div className="mx-auto max-w-5xl px-4 sm:px-6 lg:px-8">
              <div className="relative overflow-hidden rounded-3xl border border-slate-200/90 dark:border-emerald-400/20 bg-gradient-to-br from-teal-50/70 via-white to-emerald-50/70 dark:from-[#06181a] dark:via-[#041012] dark:to-[#020809] p-8 sm:p-12 text-center shadow-lg">
                <div
                  aria-hidden="true"
                  className="pointer-events-none hidden dark:block absolute -top-24 left-1/2 -translate-x-1/2 h-48 w-96 rounded-full bg-[#2dd4bf]/15 blur-3xl"
                />
                <h2 className="relative text-2xl sm:text-4xl font-extrabold text-slate-900 dark:text-white">
                  {heroTexts.ctaTitle}
                </h2>
                <p className="relative text-xs sm:text-sm text-slate-600 dark:text-slate-300 max-w-xl mx-auto mt-3 font-normal leading-relaxed">
                  {heroTexts.ctaSub}
                </p>
                <div className="relative mt-6 flex flex-wrap items-center justify-center gap-3">
                  <Link
                    href={`/${locale}/dashboard/create`}
                    className="inline-flex items-center gap-2 px-6 py-3 text-xs sm:text-sm font-bold rounded-full bg-gradient-to-r from-[#14b8a6] to-[#2dd4bf] hover:brightness-110 text-[#031312] shadow-md dark:shadow-[0_0_24px_rgba(45,212,191,0.3)] transition-all"
                  >
                    <span>{heroTexts.ctaBtn}</span>
                    <ArrowRight className="h-4 w-4" />
                  </Link>
                  <Link
                    href={`/${locale}/hub`}
                    className="inline-flex items-center gap-2 px-6 py-3 text-xs sm:text-sm font-semibold rounded-full border border-slate-200 dark:border-white/15 bg-white dark:bg-white/[0.04] text-slate-900 dark:text-white hover:border-[#2dd4bf]/50 transition-all"
                  >
                    <span>{heroTexts.knowledgeBase}</span>
                  </Link>
                </div>
              </div>
            </div>
          </section>
        </main>

        <PublicFooter locale={typedLocale} />
      </div>
    </>
  );
}
