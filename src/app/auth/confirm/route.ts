
import { type EmailOtpType } from "@supabase/supabase-js";
import { redirect } from "next/navigation";
import { type NextRequest } from "next/server";
import { createClient } from "@/lib/supabase/server";
import { safeRedirectPath } from "@/lib/supabase/redirect";

export async function GET(request: NextRequest) {
  const { searchParams } = new URL(request.url);

  const tokenHash = searchParams.get("token_hash");
  const type = searchParams.get("type");
  const recovery = type === "recovery";
  const defaultNext = recovery ? "/restablecer-contrasena" : "/";
  const next = searchParams.get("next") ?? defaultNext;
  const safeNext = safeRedirectPath(next, request.nextUrl.origin, defaultNext);

  // Detectar errores devueltos por Supabase.
  const authError = searchParams.get("error_code");

  if (authError) {
    redirect(recovery ? "/forgot-password?error=expired_link" : "/login?error=invalid_link");
  }

  // Validar el token.
  if (
    !tokenHash ||
    (type !== "invite" && type !== "recovery")
  ) {
    redirect(recovery ? "/forgot-password?error=invalid_link" : "/login?error=invalid_link");
  }

  const supabase = await createClient();

  const { error } = await supabase.auth.verifyOtp({
    token_hash: tokenHash,
    type: type as EmailOtpType,
  });

  if (error) {
    redirect(recovery ? "/forgot-password?error=expired_link" : "/login?error=verification_failed");
  }

  // La sesión queda guardada en las cookies.
  redirect(safeNext);
}
