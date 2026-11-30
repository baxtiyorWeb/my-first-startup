"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import Image from "next/image";
import { usePathname } from "next/navigation";
import { useI18n } from "@/lib/i18n/context";
import { useAuth } from "@/components/auth/auth-context";
import { LanguageSwitcher } from "@/components/layout/language-switcher";
import { SearchModal } from "@/components/search/search-modal";
import { NotificationBell } from "@/components/notifications/notification-bell";
import {
  Home,
  BookOpen,
  Newspaper,
  Layers,
  PenTool,
  Search,
} from "lucide-react";

export function PublicNavbar() {
  const { locale, localePath } = useI18n();
  const { session } = useAuth();
  const pathname = usePathname();
  const [isSearchOpen, setIsSearchOpen] = useState(false);

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "k") {
        e.preventDefault();
        setIsSearchOpen((prev) => !prev);
      }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, []);

  const homeHref = localePath("/");
  const navLinks = [
    {
      href: homeHref,
      label: locale === "uz" ? "Bosh sahifa" : locale === "ru" ? "Главная" : "Home",
      icon: Home,
      isHome: true,
    },
    {
      href: localePath("/articles"),
      label: locale === "uz" ? "Maqolalar" : locale === "ru" ? "Статьи" : "Articles",
      icon: BookOpen,
      isHome: false,
    },
    {
      href: localePath("/news"),
      label: locale === "uz" ? "Yangiliklar" : locale === "ru" ? "Новости" : "News",
      icon: Newspaper,
      isHome: false,
    },
    {
      href: localePath("/hub"),
      label: locale === "uz" ? "Bilimlar Hubi" : locale === "ru" ? "База знаний" : "Knowledge Hub",
      icon: Layers,
      isHome: false,
    },
  ];

  const isNavItemActive = (item: (typeof navLinks)[number]) => {
    const normalizedPath = pathname.replace(/\/+$/, "") || "/";
    const normalizedHref = item.href.replace(/\/+$/, "") || "/";
    if (item.isHome) {
      return normalizedPath === normalizedHref;
    }
    return (
      normalizedPath === normalizedHref ||
      normalizedPath.startsWith(`${normalizedHref}/`) ||
      (normalizedHref.endsWith("/hub") &&
        (normalizedPath.includes("/glossary") ||
          normalizedPath.includes("/cheatsheets") ||
          normalizedPath.includes("/interview-prep")))
    );
  };

  return (
    <>
      <header className="sticky top-0 z-50 w-full border-b border-slate-200/80 dark:border-emerald-400/10 bg-white/85 dark:bg-[#020a0b]/80 backdrop-blur-xl transition-colors">
        <div className="mx-auto flex h-16 sm:h-[70px] max-w-7xl items-center justify-between px-4 sm:px-6 lg:px-8 gap-3">
          {/* Logo */}
          <Link href={homeHref} className="flex items-center gap-2.5 group shrink-0">
            <div className="relative flex h-9 w-9 items-center justify-center rounded-xl overflow-hidden border border-slate-200/80 dark:border-emerald-400/25 bg-[#041415] shadow-xs dark:shadow-[0_0_16px_rgba(45,212,191,0.18)] transition-transform group-hover:scale-105 shrink-0">
              <Image
                src="/logo.png"
                alt="Geters Logo"
                width={36}
                height={36}
                className="w-full h-full object-contain"
                priority
              />
            </div>
            <div className="flex flex-col">
              <span className="text-base font-bold tracking-tight text-slate-900 dark:text-white group-hover:text-[#2dd4bf] transition-colors leading-tight">
                Geters
              </span>
              <span className="text-[10px] text-slate-500 dark:text-emerald-200/60 uppercase tracking-[0.14em] font-semibold">
                Media
              </span>
            </div>
          </Link>

          {/* Primary Media Navigation */}
          <nav className="hidden lg:flex items-center gap-1.5">
            {navLinks.map((item) => {
              const Icon = item.icon;
              const isActive = isNavItemActive(item);
              return (
                <Link
                  key={item.href}
                  href={item.href}
                  className={`flex items-center gap-2 px-3.5 py-2 text-xs font-semibold rounded-full transition-all ${
                    isActive
                      ? "bg-teal-50 dark:bg-[#072625]/90 text-teal-700 dark:text-[#2dd4bf] border border-teal-200/90 dark:border-[#2dd4bf]/35 shadow-2xs dark:shadow-[0_0_18px_rgba(45,212,191,0.14)]"
                      : "text-slate-600 dark:text-slate-300/90 border border-transparent hover:text-slate-900 dark:hover:text-white hover:bg-slate-100/80 dark:hover:bg-white/[0.06]"
                  }`}
                >
                  <Icon className="h-3.5 w-3.5" />
                  <span>{item.label}</span>
                </Link>
              );
            })}
          </nav>

          {/* Actions */}
          <div className="flex items-center gap-2 sm:gap-2.5">
            {/* Spotlight Search Trigger */}
            <button
              type="button"
              onClick={() => setIsSearchOpen(true)}
              aria-label={locale === "uz" ? "Qidirish" : locale === "ru" ? "Поиск" : "Search"}
              className="inline-flex items-center justify-between gap-3 h-9 px-2.5 xl:w-48 xl:px-3.5 rounded-full border border-slate-200/90 dark:border-white/10 bg-slate-100/80 dark:bg-white/[0.04] hover:border-teal-500/40 dark:hover:border-[#2dd4bf]/35 text-slate-500 dark:text-slate-400 hover:text-slate-900 dark:hover:text-slate-200 text-xs transition-all cursor-pointer"
            >
              <span className="inline-flex items-center gap-2 truncate">
                <Search className="h-3.5 w-3.5 shrink-0" />
                <span className="hidden xl:inline truncate">
                  {locale === "uz" ? "Qidirish..." : locale === "ru" ? "Поиск..." : "Search..."}
                </span>
              </span>
              <kbd className="hidden xl:inline-flex items-center px-1.5 py-0.5 text-[10px] font-mono rounded bg-white dark:bg-white/[0.07] border border-slate-200 dark:border-white/10 text-slate-500 dark:text-slate-400">
                ⌘K
              </kbd>
            </button>

            <LanguageSwitcher />

            {session.isAuthenticated && (
              <NotificationBell triggerClassName="relative size-9 rounded-full bg-slate-100/80 dark:bg-white/[0.05] border border-slate-200/80 dark:border-white/10 hover:border-[#2dd4bf]/40 text-slate-700 dark:text-slate-200 hover:text-[#2dd4bf] transition-colors flex items-center justify-center cursor-pointer" />
            )}

            <Link
              href={localePath("/dashboard/create")}
              className="inline-flex items-center justify-center gap-1.5 h-9 px-4 text-xs font-bold rounded-full bg-gradient-to-r from-[#14b8a6] to-[#2dd4bf] hover:brightness-110 text-[#031312] shadow-xs dark:shadow-[0_0_22px_rgba(45,212,191,0.3)] transition-all shrink-0"
            >
              <PenTool className="h-3.5 w-3.5" />
              <span>
                {locale === "uz" ? "Kontent yozish" : locale === "ru" ? "Написать" : "Write"}
              </span>
            </Link>
          </div>
        </div>

        {/* Mobile horizontal scroll sub-nav for crawlability and UX */}
        <div className="lg:hidden border-t border-slate-100 dark:border-white/[0.06] px-4 py-2 flex items-center gap-2 overflow-x-auto scrollbar-none">
          {navLinks.map((item) => {
            const Icon = item.icon;
            const isActive = isNavItemActive(item);
            return (
              <Link
                key={item.href}
                href={item.href}
                className={`inline-flex items-center gap-1.5 px-3 py-1.5 rounded-full text-xs font-semibold whitespace-nowrap transition-colors ${
                  isActive
                    ? "bg-teal-50 dark:bg-[#072625] text-teal-700 dark:text-[#2dd4bf] border border-teal-200 dark:border-[#2dd4bf]/35"
                    : "bg-slate-100 dark:bg-white/[0.04] text-slate-600 dark:text-slate-300 border border-transparent"
                }`}
              >
                <Icon className="h-3 w-3" />
                {item.label}
              </Link>
            );
          })}
        </div>
      </header>

      <SearchModal isOpen={isSearchOpen} onClose={() => setIsSearchOpen(false)} />
    </>
  );
}
