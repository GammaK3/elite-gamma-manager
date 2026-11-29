"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useState, type FormEvent } from "react";
import { createClient } from "@/lib/supabase/client";

export default function ResetPasswordPage() {
  const router = useRouter();
  const [checkingSession, setCheckingSession] = useState(true);
  const [hasRecoverySession, setHasRecoverySession] = useState(false);
  const [password, setPassword] = useState("");
  const [confirmPassword, setConfirmPassword] = useState("");
  const [showPassword, setShowPassword] = useState(false);
  const [showConfirmation, setShowConfirmation] = useState(false);
  const [saving, setSaving] = useState(false);
  const [signingOut, setSigningOut] = useState(false);
  const [success, setSuccess] = useState(false);
  const [error, setError] = useState("");

  useEffect(() => {
    let active = true;

    async function validateRecoverySession() {
      try {
        const supabase = createClient();
        const {
          data: { user },
          error: sessionError,
        } = await supabase.auth.getUser();

        if (!active) return;

        const valid = Boolean(user) && !sessionError;
        setHasRecoverySession(valid);
        if (!valid) {
          setError(
            "El enlace de recuperación venció, ya fue utilizado o no es válido. Solicita un nuevo correo."
          );
        }
      } catch {
        if (active) {
          setError(
            "No se pudo validar tu sesión de recuperación. Solicita un nuevo correo."
          );
        }
      } finally {
        if (active) setCheckingSession(false);
      }
    }

    void validateRecoverySession();
    return () => {
      active = false;
    };
  }, []);

  async function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setError("");

    if (password.length < 8) {
      setError("La contraseña debe tener al menos 8 caracteres.");
      return;
    }

    if (password !== confirmPassword) {
      setError("Las contraseñas no coinciden.");
      return;
    }

    setSaving(true);

    try {
      const supabase = createClient();
      const {
        data: { user },
        error: sessionError,
      } = await supabase.auth.getUser();

      if (sessionError || !user) {
        setHasRecoverySession(false);
        setError(
          "La sesión de recuperación venció. Solicita un nuevo correo para continuar."
        );
        return;
      }

      const { error: updateError } = await supabase.auth.updateUser({
        password,
      });

      if (updateError) {
        if (/session|token|expired|invalid/i.test(updateError.message)) {
          setHasRecoverySession(false);
          setError(
            "La sesión de recuperación venció. Solicita un nuevo correo para continuar."
          );
        } else {
          setError(updateError.message);
        }
        return;
      }

      setPassword("");
      setConfirmPassword("");
      setSuccess(true);
    } catch {
      setError("No se pudo actualizar la contraseña. Intenta nuevamente.");
    } finally {
      setSaving(false);
    }
  }

  async function handleReturnToLogin() {
    setError("");
    setSigningOut(true);

    try {
      const supabase = createClient();
      const { error: signOutError } = await supabase.auth.signOut();

      if (signOutError) {
        setError(
          "La contraseña ya se actualizó, pero no se pudo cerrar la sesión. Cierra sesión desde la aplicación antes de volver a entrar."
        );
        return;
      }

      router.replace("/login");
      router.refresh();
    } catch {
      setError(
        "La contraseña ya se actualizó, pero no se pudo cerrar la sesión."
      );
    } finally {
      setSigningOut(false);
    }
  }

  return (
    <main className="flex min-h-screen items-center justify-center bg-[#10151F] px-5 py-10">
      <section className="w-full max-w-md rounded-2xl border border-[#293241] bg-[#171D28] p-8 shadow-2xl">
        <div className="text-center">
          <div className="mx-auto flex h-14 w-14 items-center justify-center rounded-xl bg-[#202938] text-xl font-bold text-white">
            EG<span className="text-[#F39A38]">.</span>
          </div>
          <h1 className="mt-5 text-xl font-bold text-white">
            {success ? "Contraseña actualizada" : "Crear nueva contraseña"}
          </h1>
          <p className="mt-2 text-sm text-[#9BA7B8]">
            {success
              ? "Tu contraseña nueva ya está activa. Cierra esta sesión e inicia sesión para continuar."
              : "Configura una contraseña nueva para ELITE GAMMA Manager."}
          </p>
        </div>

        {checkingSession ? (
          <p role="status" className="mt-8 text-center text-sm text-[#9BA7B8]">
            Validando el enlace de recuperación…
          </p>
        ) : success ? (
          <div className="mt-8 space-y-4">
            {error && (
              <p role="alert" className="rounded-lg bg-red-950/40 p-3 text-xs leading-5 text-red-300">
                {error}
              </p>
            )}
            <button
              type="button"
              onClick={() => void handleReturnToLogin()}
              disabled={signingOut}
              className="w-full rounded-lg bg-[#E99A44] py-3.5 text-sm font-bold text-[#171D28] transition hover:bg-[#F3AB5C] disabled:opacity-60"
            >
              {signingOut ? "Cerrando sesión…" : "Cerrar sesión e iniciar sesión"}
            </button>
          </div>
        ) : !hasRecoverySession ? (
          <div className="mt-8 space-y-4">
            <p role="alert" className="rounded-lg bg-red-950/40 p-3 text-xs leading-5 text-red-300">
              {error || "No hay una sesión de recuperación válida."}
            </p>
            <Link
              href="/forgot-password"
              className="block w-full rounded-lg bg-[#E99A44] px-4 py-3.5 text-center text-sm font-bold text-[#171D28] transition hover:bg-[#F3AB5C]"
            >
              Solicitar otro correo
            </Link>
          </div>
        ) : (
          <form onSubmit={handleSubmit} className="mt-8 space-y-5">
            <div>
              <label
                htmlFor="new-password"
                className="mb-2 block text-xs font-semibold text-white"
              >
                Nueva contraseña
              </label>
              <div className="flex gap-2">
                <input
                  id="new-password"
                  type={showPassword ? "text" : "password"}
                  autoComplete="new-password"
                  required
                  minLength={8}
                  value={password}
                  onChange={(event) => setPassword(event.target.value)}
                  placeholder="Mínimo 8 caracteres"
                  className="min-w-0 flex-1 rounded-lg border border-[#354153] bg-[#101722] px-4 py-3 text-sm text-white outline-none focus:border-[#E99A44]"
                />
                <button
                  type="button"
                  aria-label={showPassword ? "Ocultar contraseña" : "Mostrar contraseña"}
                  aria-pressed={showPassword}
                  onClick={() => setShowPassword((visible) => !visible)}
                  className="rounded-lg border border-[#354153] px-3 text-xs font-semibold text-[#D5DCE7] hover:border-[#E99A44]"
                >
                  {showPassword ? "Ocultar" : "Mostrar"}
                </button>
              </div>
            </div>

            <div>
              <label
                htmlFor="confirm-password"
                className="mb-2 block text-xs font-semibold text-white"
              >
                Confirmar nueva contraseña
              </label>
              <div className="flex gap-2">
                <input
                  id="confirm-password"
                  type={showConfirmation ? "text" : "password"}
                  autoComplete="new-password"
                  required
                  minLength={8}
                  value={confirmPassword}
                  onChange={(event) => setConfirmPassword(event.target.value)}
                  placeholder="Repite la contraseña"
                  className="min-w-0 flex-1 rounded-lg border border-[#354153] bg-[#101722] px-4 py-3 text-sm text-white outline-none focus:border-[#E99A44]"
                />
                <button
                  type="button"
                  aria-label={showConfirmation ? "Ocultar confirmación" : "Mostrar confirmación"}
                  aria-pressed={showConfirmation}
                  onClick={() => setShowConfirmation((visible) => !visible)}
                  className="rounded-lg border border-[#354153] px-3 text-xs font-semibold text-[#D5DCE7] hover:border-[#E99A44]"
                >
                  {showConfirmation ? "Ocultar" : "Mostrar"}
                </button>
              </div>
            </div>

            {error && (
              <p role="alert" className="rounded-lg bg-red-950/40 p-3 text-xs leading-5 text-red-300">
                {error}
              </p>
            )}

            <button
              type="submit"
              disabled={saving}
              className="w-full rounded-lg bg-[#E99A44] py-3.5 text-sm font-bold text-[#171D28] transition hover:bg-[#F3AB5C] disabled:opacity-60"
            >
              {saving ? "Guardando…" : "Guardar contraseña"}
            </button>
          </form>
        )}

        {!success && !checkingSession && (
          <div className="mt-6 text-center">
            <Link
              href="/forgot-password"
              className="text-xs font-medium text-[#E99A44] hover:underline"
            >
              Solicitar otro correo de recuperación
            </Link>
          </div>
        )}
      </section>
    </main>
  );
}
