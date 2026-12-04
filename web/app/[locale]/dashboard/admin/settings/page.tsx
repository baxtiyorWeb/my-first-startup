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
  HardDrive,
  Rocket,
  Save,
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

interface AdminUploadPolicySummary {
  standardMaxBytes: number;
  standardMaxLabel: string;
  unlimitedEmails: string[];
  directTusEnabled: boolean;
}

interface MobileReleaseFormState {
  enabled: boolean;
  latestVersion: string;
  latestBuildNumber: number;
  minVersion: string;
  minBuildNumber: number;
  forceUpdate: boolean;
  title: string;
  releaseNotes: string;
  androidStoreUrl: string;
  iosStoreUrl: string;
  updatedAt: string | null;
}

const INITIAL_RELEASE_STATE: MobileReleaseFormState = {
  enabled: false,
  latestVersion: "1.0.4",
  latestBuildNumber: 5,
  minVersion: "1.0.0",
  minBuildNumber: 1,
  forceUpdate: false,
  title: "Geters yangilandi!",
  releaseNotes:
    "• Yangi WYSIWYG matn muharriri\n• Havolalar va formatlash yaxshilandi\n• Barqarorlik va tezlik oshirildi",
  androidStoreUrl:
    "https://play.google.com/store/apps/details?id=uz.kelishamizgroup.geters",
  iosStoreUrl: "",
  updatedAt: null,
};




export default function AdminPlatformSettingsPage() {
  const { openSidebar } = useAdmin();
  const { locale } = useI18n();

  const [yulemdo, setYulemdo] = useState<YulemdoProviderStatus | null>(null);
  const [uploadPolicy, setUploadPolicy] =
    useState<AdminUploadPolicySummary | null>(null);
  const [releaseConfig, setReleaseConfig] =
    useState<MobileReleaseFormState>(INITIAL_RELEASE_STATE);
  const [isSavingRelease, setIsSavingRelease] = useState(false);
  const [isLoading, setIsLoading] = useState(true);
  const [copiedUri, setCopiedUri] = useState(false);

  const fetchSettings = useCallback(async () => {
    try {
      setIsLoading(true);
      const [authRes, uploadRes, releaseRes] = await Promise.all([
        fetch("/api/admin/auth-providers", { cache: "no-store" }),
        fetch("/api/admin/upload-policy", { cache: "no-store" }),
        fetch("/api/admin/app-release", { cache: "no-store" }),
      ]);
      const json = await authRes.json().catch(() => null);
      if (json?.success && json.data?.yulemdo) {
        setYulemdo(json.data.yulemdo as YulemdoProviderStatus);
      } else {
        toast.error(
          locale === "ru"
            ? "Не удалось загрузить настройки платформы"
            : "Platforma sozlamalarini yuklab bo‘lmadi"
        );
      }
      const uploadJson = await uploadRes.json().catch(() => null);
      if (uploadJson?.success && uploadJson.data) {
        setUploadPolicy(uploadJson.data as AdminUploadPolicySummary);
      }
      const releaseJson = await releaseRes.json().catch(() => null);
      if (releaseJson?.success && releaseJson.data) {
        setReleaseConfig(releaseJson.data as MobileReleaseFormState);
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

  const handleSaveRelease = async (e: React.FormEvent) => {
    e.preventDefault();
    if (isSavingRelease) return;
    try {
      setIsSavingRelease(true);
      const res = await fetch("/api/admin/app-release", {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          enabled: releaseConfig.enabled,
          latestVersion: releaseConfig.latestVersion,
          latestBuildNumber: Number(releaseConfig.latestBuildNumber),
          minVersion: releaseConfig.minVersion,
          minBuildNumber: Number(releaseConfig.minBuildNumber),
          forceUpdate: releaseConfig.forceUpdate,
          title: releaseConfig.title,
          releaseNotes: releaseConfig.releaseNotes,
          androidStoreUrl: releaseConfig.androidStoreUrl,
          iosStoreUrl: releaseConfig.iosStoreUrl,
        }),
      });
      const json = await res.json().catch(() => null);
      if (!res.ok || !json?.success) {
        toast.error(
          json?.error?.message || "Yangilanish sozlamalarini saqlab bo‘lmadi"
        );
        return;
      }
      const { message, ...saved } = json.data;
      setReleaseConfig(saved as MobileReleaseFormState);
      toast.success(message || "Yangilanish e'loni saqlandi");
    } catch {
      toast.error("Server bilan aloqa uzildi");
    } finally {
      setIsSavingRelease(false);
    }
  };

  useEffect(() => {
    void fetchSettings();
  }, [fetchSettings]);

  const handleCopyRedirectUri = async () => {
    if (!yulemdo?.redirectUri) return;
    try {
      await navigator.clipboard.writeText(yulemdo.redirectUri);
      setCopiedUri(true);
      toast.success("Callback URL nusxalandi");
      setTimeout(() => setCopiedUri(false), 1800);
    } catch { }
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
                    ? "Web va Mobile platformasidagi faol autentifikatsiya provayderlari"
                    : "Активные провайдеры аутентификации для Web и Mobile"}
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

            {/* Yulemdo OAuth Partner Provider */}
            <div className="p-5 space-y-4">
              <div className="flex items-center justify-between gap-4">
                <div className="space-y-1">
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="inline-flex h-5 w-5 items-center justify-center rounded-md bg-emerald-600 text-[11px] font-extrabold text-white">
                      Y
                    </span>
                    <span className="text-sm font-semibold text-slate-900 dark:text-white">
                      Yulemdo orqali kirish (OAuth 2.0)
                    </span>
                    <span className="px-2 py-0.5 rounded-full text-[11px] font-bold bg-emerald-100 text-emerald-700 dark:bg-emerald-950/60 dark:text-emerald-300">
                      {isLoading
                        ? "Yuklanmoqda..."
                        : yulemdo?.enabled === false
                          ? "O‘chirilgan"
                          : "Faol · Hamkor"}
                    </span>
                  </div>
                  <p className="text-xs text-slate-500 dark:text-zinc-400">
                    Web kirish/ro‘yxatdan o‘tish hamda Mobile ilovada hamkor OAuth 2.0 tizimi orqali tezkor va xavfsiz kirish.
                  </p>
                </div>

                <ShieldCheck className="h-5 w-5 text-emerald-500 shrink-0" />
              </div>

              {/* Technical .env & Callback status */}
              {yulemdo && (
                <div className="rounded-xl border border-slate-200/80 dark:border-white/10 bg-slate-50/70 dark:bg-zinc-950/60 p-3.5 space-y-2.5 text-xs">
                  <div className="flex flex-wrap items-center gap-2">
                    <span
                      className={`inline-flex items-center gap-1 px-2 py-0.5 rounded-md font-medium ${yulemdo.hasClientId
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
                      className={`inline-flex items-center gap-1 px-2 py-0.5 rounded-md font-medium ${yulemdo.hasClientSecret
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

        {/* 2. Upload Quotas & Streaming Engine */}
        <section className="rounded-2xl bg-white dark:bg-zinc-900 border border-slate-200/80 dark:border-white/10 shadow-xs overflow-hidden">
          <div className="px-5 py-4 border-b border-slate-100 dark:border-white/10 flex items-center justify-between gap-3">
            <div className="flex items-center gap-3">
              <div className="p-2 rounded-xl bg-sky-50 dark:bg-sky-950/60 text-sky-600 dark:text-sky-400">
                <HardDrive className="h-5 w-5" />
              </div>
              <div>
                <h2 className="text-sm sm:text-base font-bold text-slate-900 dark:text-white">
                  2. Fayl yuklash kvotalari (Upload Policy)
                </h2>
                <p className="text-xs text-slate-500 dark:text-zinc-400">
                  Oddiy hisoblar uchun {uploadPolicy?.standardMaxLabel ?? "60 MB"} cheklov, VIP hisoblar uchun cheksiz va Direct TUS oqimli yuklash
                </p>
              </div>
            </div>

            <span
              className={`px-2.5 py-1 rounded-full text-[11px] font-bold ${uploadPolicy?.directTusEnabled
                  ? "bg-emerald-100 text-emerald-700 dark:bg-emerald-950/60 dark:text-emerald-300"
                  : "bg-slate-100 text-slate-600 dark:bg-zinc-800 dark:text-zinc-400"
                }`}
            >
              {uploadPolicy?.directTusEnabled
                ? "Direct TUS · Faol"
                : "Proxy Streaming"}
            </span>
          </div>

          <div className="p-5 space-y-4 text-xs">
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
              <div className="rounded-xl border border-slate-200/80 dark:border-white/10 bg-slate-50/70 dark:bg-zinc-950/50 p-3.5">
                <span className="text-[11px] font-semibold text-slate-500 dark:text-zinc-400 block">
                  Oddiy foydalanuvchilar limiti
                </span>
                <span className="text-lg font-extrabold text-slate-900 dark:text-white mt-0.5 block">
                  {uploadPolicy?.standardMaxLabel ?? "60 MB"}
                </span>
              </div>
              <div className="rounded-xl border border-emerald-200/80 dark:border-emerald-900/50 bg-emerald-50/40 dark:bg-emerald-950/20 p-3.5">
                <span className="text-[11px] font-semibold text-emerald-700 dark:text-emerald-300 block">
                  VIP hisoblar limiti
                </span>
                <span className="text-lg font-extrabold text-emerald-800 dark:text-emerald-200 mt-0.5 block">
                  Cheksiz ({uploadPolicy?.unlimitedEmails.length ?? 3} ta email)
                </span>
              </div>
            </div>

            {uploadPolicy && uploadPolicy.unlimitedEmails.length > 0 && (
              <div className="space-y-1.5">
                <span className="text-[11px] font-semibold text-slate-500 dark:text-zinc-400 block">
                  Cheksiz yuklash huquqiga ega emaillar:
                </span>
                <div className="flex flex-wrap gap-2">
                  {uploadPolicy.unlimitedEmails.map((email) => (
                    <span
                      key={email}
                      className="px-2.5 py-1 rounded-lg border border-slate-200 dark:border-white/10 bg-slate-50 dark:bg-zinc-950 font-mono text-[11px] text-slate-800 dark:text-zinc-200"
                    >
                      {email}
                    </span>
                  ))}
                </div>
              </div>
            )}
          </div>
        </section>

        {/* 3. Mobil ilova yangilanishlari (In-App Release Manager) */}
        <section className="rounded-2xl bg-white dark:bg-zinc-900 border border-slate-200/80 dark:border-white/10 shadow-xs overflow-hidden">
          <div className="px-5 py-4 border-b border-slate-100 dark:border-white/10 flex items-center justify-between gap-3">
            <div className="flex items-center gap-3">
              <div className="p-2 rounded-xl bg-violet-50 dark:bg-violet-950/60 text-violet-600 dark:text-violet-400">
                <Rocket className="h-5 w-5" />
              </div>
              <div>
                <h2 className="text-sm sm:text-base font-bold text-slate-900 dark:text-white">
                  3. Mobil ilova yangilanishlari (In-App Release Manager)
                </h2>
                <p className="text-xs text-slate-500 dark:text-zinc-400">
                  Play Market / App Store ga yangi versiya chiqarganingizda barcha eski ilovalarda avtomatik e&apos;lon oynasini yoqing
                </p>
              </div>
            </div>

            <span
              className={`px-2.5 py-1 rounded-full text-[11px] font-bold shrink-0 ${
                releaseConfig.enabled
                  ? "bg-emerald-100 text-emerald-700 dark:bg-emerald-950/60 dark:text-emerald-300"
                  : "bg-slate-100 text-slate-600 dark:bg-zinc-800 dark:text-zinc-400"
              }`}
            >
              {releaseConfig.enabled ? "E'lon faol" : "O‘chiq"}
            </span>
          </div>

          <form onSubmit={handleSaveRelease} className="p-5 space-y-4 text-xs">
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
              <label className="flex items-center justify-between gap-3 rounded-xl border border-slate-200/80 dark:border-white/10 bg-slate-50/70 dark:bg-zinc-950/50 p-3.5 cursor-pointer">
                <div>
                  <span className="text-xs font-semibold text-slate-900 dark:text-white block">
                    Yangilanish oynasi faol
                  </span>
                  <span className="text-[11px] text-slate-500 dark:text-zinc-400">
                    Yoqilsa, eski versiya foydalanuvchilari ilovaga kirganda yangilash oynasini ko‘radi
                  </span>
                </div>
                <input
                  type="checkbox"
                  checked={releaseConfig.enabled}
                  onChange={(e) =>
                    setReleaseConfig((prev) => ({
                      ...prev,
                      enabled: e.target.checked,
                    }))
                  }
                  className="h-4 w-4 accent-emerald-600 rounded cursor-pointer shrink-0"
                />
              </label>

              <label className="flex items-center justify-between gap-3 rounded-xl border border-slate-200/80 dark:border-white/10 bg-slate-50/70 dark:bg-zinc-950/50 p-3.5 cursor-pointer">
                <div>
                  <span className="text-xs font-semibold text-slate-900 dark:text-white block">
                    Majburiy yangilash (Force Update)
                  </span>
                  <span className="text-[11px] text-slate-500 dark:text-zinc-400">
                    &ldquo;Keyinroq&rdquo; tugmasi yashiriladi — faqat muhim xavfsizlik/breaking versiyalar uchun
                  </span>
                </div>
                <input
                  type="checkbox"
                  checked={releaseConfig.forceUpdate}
                  onChange={(e) =>
                    setReleaseConfig((prev) => ({
                      ...prev,
                      forceUpdate: e.target.checked,
                    }))
                  }
                  className="h-4 w-4 accent-rose-600 rounded cursor-pointer shrink-0"
                />
              </label>
            </div>

            <div className="grid grid-cols-2 sm:grid-cols-4 gap-3">
              <label className="space-y-1.5 block">
                <span className="text-[11px] font-semibold text-slate-600 dark:text-zinc-300 block">
                  Oxirgi versiya
                </span>
                <input
                  type="text"
                  value={releaseConfig.latestVersion}
                  onChange={(e) =>
                    setReleaseConfig((prev) => ({
                      ...prev,
                      latestVersion: e.target.value,
                    }))
                  }
                  placeholder="1.0.4"
                  required
                  className="w-full rounded-xl border border-slate-200 dark:border-white/10 bg-white dark:bg-zinc-950 px-3 py-2 text-xs font-mono text-slate-900 dark:text-white focus:outline-none focus:ring-2 focus:ring-emerald-500/40"
                />
              </label>

              <label className="space-y-1.5 block">
                <span className="text-[11px] font-semibold text-slate-600 dark:text-zinc-300 block">
                  Build raqami
                </span>
                <input
                  type="number"
                  min={1}
                  value={releaseConfig.latestBuildNumber}
                  onChange={(e) =>
                    setReleaseConfig((prev) => ({
                      ...prev,
                      latestBuildNumber: Number(e.target.value) || 1,
                    }))
                  }
                  required
                  className="w-full rounded-xl border border-slate-200 dark:border-white/10 bg-white dark:bg-zinc-950 px-3 py-2 text-xs font-mono text-slate-900 dark:text-white focus:outline-none focus:ring-2 focus:ring-emerald-500/40"
                />
              </label>

              <label className="space-y-1.5 block">
                <span className="text-[11px] font-semibold text-slate-600 dark:text-zinc-300 block">
                  Minimal versiya
                </span>
                <input
                  type="text"
                  value={releaseConfig.minVersion}
                  onChange={(e) =>
                    setReleaseConfig((prev) => ({
                      ...prev,
                      minVersion: e.target.value,
                    }))
                  }
                  placeholder="1.0.0"
                  required
                  className="w-full rounded-xl border border-slate-200 dark:border-white/10 bg-white dark:bg-zinc-950 px-3 py-2 text-xs font-mono text-slate-900 dark:text-white focus:outline-none focus:ring-2 focus:ring-emerald-500/40"
                />
              </label>

              <label className="space-y-1.5 block">
                <span className="text-[11px] font-semibold text-slate-600 dark:text-zinc-300 block">
                  Min build
                </span>
                <input
                  type="number"
                  min={1}
                  value={releaseConfig.minBuildNumber}
                  onChange={(e) =>
                    setReleaseConfig((prev) => ({
                      ...prev,
                      minBuildNumber: Number(e.target.value) || 1,
                    }))
                  }
                  required
                  className="w-full rounded-xl border border-slate-200 dark:border-white/10 bg-white dark:bg-zinc-950 px-3 py-2 text-xs font-mono text-slate-900 dark:text-white focus:outline-none focus:ring-2 focus:ring-emerald-500/40"
                />
              </label>
            </div>

            <label className="space-y-1.5 block">
              <span className="text-[11px] font-semibold text-slate-600 dark:text-zinc-300 block">
                Sarlavha
              </span>
              <input
                type="text"
                value={releaseConfig.title}
                onChange={(e) =>
                  setReleaseConfig((prev) => ({
                    ...prev,
                    title: e.target.value,
                  }))
                }
                placeholder="Geters yangilandi!"
                required
                maxLength={120}
                className="w-full rounded-xl border border-slate-200 dark:border-white/10 bg-white dark:bg-zinc-950 px-3 py-2 text-xs text-slate-900 dark:text-white focus:outline-none focus:ring-2 focus:ring-emerald-500/40"
              />
            </label>

            <label className="space-y-1.5 block">
              <span className="text-[11px] font-semibold text-slate-600 dark:text-zinc-300 block">
                Yangiliklar matni (har qatorda bitta o&apos;zgarish)
              </span>
              <textarea
                rows={4}
                value={releaseConfig.releaseNotes}
                onChange={(e) =>
                  setReleaseConfig((prev) => ({
                    ...prev,
                    releaseNotes: e.target.value,
                  }))
                }
                required
                maxLength={2000}
                className="w-full rounded-xl border border-slate-200 dark:border-white/10 bg-white dark:bg-zinc-950 px-3 py-2 text-xs leading-relaxed text-slate-900 dark:text-white focus:outline-none focus:ring-2 focus:ring-emerald-500/40"
              />
            </label>

            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
              <label className="space-y-1.5 block">
                <span className="text-[11px] font-semibold text-slate-600 dark:text-zinc-300 block">
                  Google Play havolasi
                </span>
                <input
                  type="url"
                  value={releaseConfig.androidStoreUrl}
                  onChange={(e) =>
                    setReleaseConfig((prev) => ({
                      ...prev,
                      androidStoreUrl: e.target.value,
                    }))
                  }
                  placeholder="https://play.google.com/store/apps/details?id=uz.kelishamizgroup.geters"
                  className="w-full rounded-xl border border-slate-200 dark:border-white/10 bg-white dark:bg-zinc-950 px-3 py-2 text-xs font-mono text-slate-900 dark:text-white focus:outline-none focus:ring-2 focus:ring-emerald-500/40"
                />
              </label>

              <label className="space-y-1.5 block">
                <span className="text-[11px] font-semibold text-slate-600 dark:text-zinc-300 block">
                  App Store havolasi (ixtiyoriy)
                </span>
                <input
                  type="url"
                  value={releaseConfig.iosStoreUrl}
                  onChange={(e) =>
                    setReleaseConfig((prev) => ({
                      ...prev,
                      iosStoreUrl: e.target.value,
                    }))
                  }
                  placeholder="https://apps.apple.com/..."
                  className="w-full rounded-xl border border-slate-200 dark:border-white/10 bg-white dark:bg-zinc-950 px-3 py-2 text-xs font-mono text-slate-900 dark:text-white focus:outline-none focus:ring-2 focus:ring-emerald-500/40"
                />
              </label>
            </div>

            <div className="flex flex-wrap items-center justify-between gap-3 pt-2 border-t border-slate-100 dark:border-white/10">
              <span className="text-[11px] text-slate-500 dark:text-zinc-400">
                {releaseConfig.updatedAt
                  ? `Oxirgi yangilanish: ${new Date(releaseConfig.updatedAt).toLocaleString()}`
                  : "Hali DB ga saqlanmagan — saqlash tugmasini bosing"}
              </span>

              <button
                type="submit"
                disabled={isSavingRelease}
                className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-emerald-600 hover:bg-emerald-700 disabled:opacity-60 text-white text-xs font-bold transition-colors cursor-pointer"
              >
                <Save className="h-3.5 w-3.5" />
                <span>
                  {isSavingRelease ? "Saqlanmoqda..." : "Saqlash va e'lon qilish"}
                </span>
              </button>
            </div>
          </form>
        </section>
      </main>
    </>
  );
}
