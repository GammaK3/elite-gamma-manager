
import { NextRequest, NextResponse } from "next/server";
import { createClient } from "@/lib/supabase/server";
import { safeRedirectPath } from "@/lib/supabase/redirect";

export async function GET(request: NextRequest) {
  const requestUrl = new URL(request.url);
  const code = requestUrl.searchParams.get("code");
  const requestedNext =
    requestUrl.searchParams.get("next") ?? "/restablecer-contrasena";
  const safeNext = safeRedirectPath(
    requestedNext,
    requestUrl.origin,
    "/restablecer-contrasena"
  );
  const tokenHash = requestUrl.searchParams.get("token_hash");
  const type = requestUrl.searchParams.get("type");
  const authError =
    requestUrl.searchParams.get("error_code") ??
    requestUrl.searchParams.get("error");

  if (authError) {
    return NextResponse.redirect(
      new URL("/forgot-password?error=expired_link", requestUrl.origin)
    );
  }

  // Keep token_hash verification separate from the PKCE code exchange.
  if (tokenHash && type === "recovery") {
    const confirmUrl = new URL("/auth/confirm", requestUrl.origin);
    confirmUrl.searchParams.set("token_hash", tokenHash);
    confirmUrl.searchParams.set("type", "recovery");
    confirmUrl.searchParams.set("next", safeNext);
    return NextResponse.redirect(confirmUrl);
  }

  if (!code) {
    return NextResponse.redirect(
      new URL("/forgot-password?error=invalid_link", requestUrl.origin)
    );
  }

  const supabase = await createClient();
  const { error } = await supabase.auth.exchangeCodeForSession(code);

  if (error) {
    return NextResponse.redirect(
      new URL("/forgot-password?error=expired_link", requestUrl.origin)
    );
  }

  return NextResponse.redirect(new URL(safeNext, requestUrl.origin));
}
