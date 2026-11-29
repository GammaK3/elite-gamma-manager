import { Suspense } from "react";
import ForgotPasswordForm from "@/components/forgot-password-form";

function ForgotPasswordFallback() {
  return (
    <main className="flex min-h-screen items-center justify-center bg-[#10151F] px-5 py-10">
      <p role="status" className="text-sm text-[#9BA7B8]">
        Cargando recuperación de contraseña…
      </p>
    </main>
  );
}

export default function ForgotPasswordPage() {
  return (
    <Suspense fallback={<ForgotPasswordFallback />}>
      <ForgotPasswordForm />
    </Suspense>
  );
}
