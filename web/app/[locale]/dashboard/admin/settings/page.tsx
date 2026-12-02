"use client";

import React, { useCallback, useEffect, useState } from "react";
import {
  Check,
  Copy,
  KeyRound,
  ShieldCheck,
  AlertTriangle,
  Globe,
  Smartphone,
} from "lucide-react";
import { useAdmin } from "@/components/admin/admin-shell";
import { AdminHeader } from "@/components/admin/admin-header";
import { useI18n } from "@/lib/i18n/context";
import { toast } from "@/components/ui/toast";

interface YulemdoProviderStatus {
  enabled: boolean;
  configured: boolean;
  hasClientId: boolean;
  hasClientSecret: boolean;
  redirectUri: string;
}

export default function AdminPlatformSettingsPage() {
  const { openSidebar } = useAdmin();
  const { locale } = useI18n();

  const [yulemdo, setYulemdo] = useState<YulemdoProviderStatus | null>(null);
  const [isLoading, setIsLoading] = useState(true);
  const [isToggling, setIsToggling] = useState(false);
  const [copiedUri, setCopiedUri] = useState(false);

  const fetchSettings = useCallback(async () => {
    try {
      setIsLoading(true);
      const res = await fetch("/api/admin/auth-providers", { cache: "no-store" });
      const json = await res.json().catch(() => null);
      if (json?.success && json.data?.yulemdo) {
        setYulemdo(json.data.yulemdo as YulemdoProviderStatus);
      } else {
        toast.error(
          locale === "ru"
            ? "Не удалось загрузить настройки платформы"
            : "Platforma sozlamalarini yuklab bo‘lmadi"
        );
      }
    } catch {
      toast.error(
        locale === "ru"
          ? "Ошибка соединения с сервером"
          : "Server bilan aloqa uzildi"
      );
    } finally {
      setIsLoading(false);
    }
  }, [locale]);

  useEffect(() => {
    void fetchSettings();
  }, [fetchSettings]);

  const handleToggleYulemdo = async () => {
    if (!yulemdo || isToggling) return;
    const nextEnabled = !yulemdo.enabled;
    setIsToggling(true);
    try {
      const res = await fetch("/api/admin/auth-providers", {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ yulemdoEnabled: nextEnabled }),
      });
      const json = await res.json().catch(() => ({}));
      if (res.ok && json?.success && json.data?.yulemdo) {
        setYulemdo(json.data.yulemdo as YulemdoProviderStatus);
        toast.success(
          json.data.message ||
            (nextEnabled
              ? "Yulemdo orqali kirish yoqildi"
              : "Yulemdo orqali kirish o‘chirildi")
        );
      } else {
        toast.error(
          json?.error?.message ||
            json?.error ||
            "Sozlamani saqlab bo‘lmadi"
        );
      }
    } catch {
      toast.error("Server bilan aloqa uzildi");
    } finally {
      setIsToggling(false);
    }
  };

  const handleCopyRedirectUri = async () => {
    if (!yulemdo?.redirectUri) return;
    try {
      await navigator.clipboard.writeText(yulemdo.redirectUri);
      setCopiedUri(true);
      toast.success("Callback URL nusxalandi");
      setTimeout(() => setCopiedUri(false), 1800);
    } catch {}
  };

  const pageTitle =
    locale === "uz"
      ? "Platforma sozlamalari"
      : locale === "ru"
        ? "Настройки платформы"
        : "Platform Settings";

  const pageSubtitle =
    locale === "uz"
      ? "Autentifikatsiya usullari va platforma darajasidagi funksiyalarni real vaqtda boshqarish"
      : locale === "ru"
        ? "Управление способами входа и системными настройками платформы"
        : "Manage authentication providers and platform-wide controls in real time";

  return (
    <>
      <AdminHeader
        title={pageTitle}
        subtitle={pageSubtitle}
        onOpenSidebar={openSidebar}
        onRefresh={fetchSettings}
        isRefreshing={isLoading}
      />

      <main className="flex-1 p-4 sm:p-6 lg:p-8 max-w-5xl mx-auto w-full space-y-6">
        {/* 1. Authentication (Auth) Providers */}
        <section className="rounded-2xl bg-white dark:bg-zinc-900 border border-slate-200/80 dark:border-white/10 shadow-xs overflow-hidden">
          <div className="px-5 py-4 border-b border-slate-100 dark:border-white/10 flex items-center justify-between gap-3">
            <div className="flex items-center gap-3">
              <div className="p-2 rounded-xl bg-emerald-50 dark:bg-emerald-950/60 text-emerald-600 dark:text-emerald-400">
                <KeyRound className="h-5 w-5" />
              </div>
              <div>
                <h2 className="text-sm sm:text-base font-bold text-slate-900 dark:text-white">
                  {locale === "ru"
                    ? "1. Аутентификация (Auth)"
                    : locale === "en"
                      ? "1. Authentication (Auth)"
                      : "1. Autentifikatsiya (Auth)"}
                </h2>
                <p className="text-xs text-slate-500 dark:text-zinc-400">
                  {locale === "uz"
                    ? "Foydalanuvchilar uchun Web va Mobile kirish usullarini yoqish yoki o‘chirish"
                    : "Включение и отключение способов входа на Web и Mobile"}
                </p>
              </div>
            </div>

            <span className="inline-flex items-center gap-1.5 text-[11px] font-semibold px-2.5 py-1 rounded-full bg-slate-100 dark:bg-zinc-800 text-slate-600 dark:text-zinc-300">
              <Globe className="h-3.5 w-3.5" />
              <span>+</span>
              <Smartphone className="h-3.5 w-3.5" />
              <span>Web &amp; Mobile</span>
            </span>
          </div>

          <div className="divide-y divide-slate-100 dark:divide-white/10">
            {/* Google OAuth (Primary) */}
            <div className="p-5 flex items-center justify-between gap-4">
              <div className="space-y-1">
                <div className="flex items-center gap-2">
                  <span className="text-sm font-semibold text-slate-900 dark:text-white">
                    Google OAuth 2.0
                  </span>
                  <span className="px-2 py-0.5 rounded-full text-[11px] font-bold bg-emerald-100 text-emerald-700 dark:bg-emerald-950/60 dark:text-emerald-300">
                    Faol · Asosiy
                  </span>
                </div>
                <p className="text-xs text-slate-500 dark:text-zinc-400">
                  Geters platformasining asosiy Google hisob orqali kirish tizimi doim faol.
                </p>
              </div>
              <ShieldCheck className="h-5 w-5 text-emerald-500 shrink-0" />
            </div>

            {/* Yulemdo OAuth Toggle */}
            <div className="p-5 space-y-4">
              <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
                <div className="space-y-1">
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="inline-flex h-5 w-5 items-center justify-center rounded-md bg-emerald-600 text-[11px] font-extrabold text-white">
                      Y
                    </span>
                    <span className="text-sm font-bold text-slate-900 dark:text-white">
                      Yulemdo orqali kirish (OAuth 2.0)
                    </span>
                    <span
                      className={`px-2 py-0.5 rounded-full text-[11px] font-bold ${
                        yulemdo?.enabled
                          ? "bg-emerald-100 text-emerald-700 dark:bg-emerald-950/60 dark:text-emerald-300"
                          : "bg-slate-100 text-slate-600 dark:bg-zinc-800 dark:text-zinc-400"
                      }`}
                    >
                      {isLoading
                        ? "Yuklanmoqda..."
                        : yulemdo?.enabled
                          ? "Yoqilgan"
                          : "O‘chirilgan"}
                    </span>
                  </div>
                  <p className="text-xs text-slate-500 dark:text-zinc-400">
                    Yoqilganda Web kirish/ro‘yxatdan o‘tish hamda Mobile ilova kirish ekranida «Yulemdo orqali kirish» tugmasi paydo bo‘ladi; o‘chirilganda API (`/api/auth/yulemdo`) ham so‘rovlarni bloklaydi.
                  </p>
                </div>

                <button
                  type="button"
                  role="switch"
                  aria-label="Yulemdo orqali kirishni yoqish yoki o‘chirish"
                  aria-checked={Boolean(yulemdo?.enabled)}
                  onClick={handleToggleYulemdo}
                  disabled={!yulemdo || isLoading || isToggling}
                  className={`relative inline-flex h-7 w-12 shrink-0 cursor-pointer items-center rounded-full border-2 border-transparent transition-colors duration-200 focus:outline-none disabled:opacity-50 ${
                    yulemdo?.enabled
                      ? "bg-emerald-600"
                      : "bg-slate-300 dark:bg-zinc-700"
                  }`}
                >
                  <span
                    className={`pointer-events-none inline-block h-6 w-6 transform rounded-full bg-white shadow-sm transition duration-200 ${
                      yulemdo?.enabled ? "translate-x-5" : "translate-x-0"
                    }`}
                  />
                </button>
              </div>

              {/* Technical .env & Callback status */}
              {yulemdo && (
                <div className="rounded-xl border border-slate-200/80 dark:border-white/10 bg-slate-50/70 dark:bg-zinc-950/60 p-3.5 space-y-2.5 text-xs">
                  <div className="flex flex-wrap items-center gap-2">
                    <span
                      className={`inline-flex items-center gap-1 px-2 py-0.5 rounded-md font-medium ${
                        yulemdo.hasClientId
                          ? "bg-emerald-100/80 text-emerald-800 dark:bg-emerald-950/50 dark:text-emerald-300"
                          : "bg-amber-100/80 text-amber-800 dark:bg-amber-950/50 dark:text-amber-300"
                      }`}
                    >
                      {yulemdo.hasClientId ? (
                        <Check className="h-3.5 w-3.5" />
                      ) : (
                        <AlertTriangle className="h-3.5 w-3.5" />
                      )}
                      <span>YULEMDO_CLIENT_ID</span>
                    </span>

                    <span
                      className={`inline-flex items-center gap-1 px-2 py-0.5 rounded-md font-medium ${
                        yulemdo.hasClientSecret
                          ? "bg-emerald-100/80 text-emerald-800 dark:bg-emerald-950/50 dark:text-emerald-300"
                          : "bg-amber-100/80 text-amber-800 dark:bg-amber-950/50 dark:text-amber-300"
                      }`}
                    >
                      {yulemdo.hasClientSecret ? (
                        <Check className="h-3.5 w-3.5" />
                      ) : (
                        <AlertTriangle className="h-3.5 w-3.5" />
                      )}
                      <span>YULEMDO_CLIENT_SECRET</span>
                    </span>

                    {!yulemdo.configured && (
                      <span className="text-[11px] text-amber-700 dark:text-amber-300">
                        Kalitlar `.env` / Vercel Env ga kiritilgach haqiqiy OAuth almashinuvi ishlaydi.
                      </span>
                    )}
                  </div>

                  <div className="flex items-center justify-between gap-2 pt-1 border-t border-slate-200/70 dark:border-white/10">
                    <div className="min-w-0">
                      <span className="text-[11px] text-slate-500 dark:text-zinc-400 block">
                        Ro‘yxatdan o‘tgan Redirect URI:
                      </span>
                      <code className="text-[11px] font-mono text-slate-800 dark:text-zinc-200 break-all">
                        {yulemdo.redirectUri}
                      </code>
                    </div>
                    <button
                      type="button"
                      onClick={handleCopyRedirectUri}
                      className="inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-white/10 bg-white dark:bg-zinc-900 text-[11px] font-semibold text-slate-700 dark:text-zinc-200 hover:bg-slate-100 dark:hover:bg-zinc-800 shrink-0 cursor-pointer"
                    >
                      {copiedUri ? (
                        <Check className="h-3.5 w-3.5 text-emerald-600" />
                      ) : (
                        <Copy className="h-3.5 w-3.5" />
                      )}
                      <span>{copiedUri ? "Nusxalandi" : "Nusxa"}</span>
                    </button>
                  </div>
                </div>
              )}
            </div>
          </div>
        </section>
      </main>
    </>
  );
}
