import type { Metadata } from "next";
import { AuthForm } from "@/components/auth/auth-form";
import { AuthProvidersService } from "@/server/modules/auth/auth-providers.service";

export const dynamic = "force-dynamic";

export const metadata: Metadata = {
  title: "Tizimga kirish — The Go-getters",
  description: "The Go-getters innovatsion va startaplar tarmog‘iga xavfsiz kiring",
};

export default async function LoginPage() {
  const providers = await AuthProvidersService.getPublicAuthProviders();
  return (
    <div className="min-h-screen flex flex-col justify-center py-12 px-4 sm:px-6 lg:px-8 bg-white dark:bg-[#000000]">
      <AuthForm mode="login" initialYulemdoProvider={providers.yulemdo} />
    </div>
  );
}
