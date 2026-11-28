import type { Metadata } from "next";
import "./globals.css";
import AppShell from "@/components/app-shell";

export const metadata: Metadata = {
  title: "ELITE GAMMA Manager",
  description: "Gestión comercial, compras, ventas e inventario de ELITE GAMMA.",
};

export default function RootLayout({ children }: LayoutProps<"/">) {
  return (
    <html
      lang="es"
      className="h-full antialiased"
    >
      <body className="min-h-full bg-background text-foreground">
      <AppShell>{children}</AppShell>
      </body>
    </html>
  );
}
