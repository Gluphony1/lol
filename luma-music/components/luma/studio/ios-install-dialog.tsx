"use client";

import { useEffect, useState } from "react";
import {
  Check,
  Compass,
  Copy,
  ExternalLink,
  PlusSquare,
  Share,
  Smartphone,
} from "lucide-react";
import {
  Dialog,
  DialogClose,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";

export interface IosInstallDialogProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  isIosDevice: boolean;
  darkMode: boolean;
}

function detectInAppBrowser(): string | null {
  if (typeof navigator === "undefined") return null;
  const ua = navigator.userAgent || "";
  if (/WhatsApp/i.test(ua)) return "WhatsApp";
  if (/Instagram/i.test(ua)) return "Instagram";
  if (/FBAN|FBAV|FB_IAB/i.test(ua)) return "Facebook";
  if (/BytedanceWebview|musical_ly|TikTok/i.test(ua)) return "TikTok";
  if (/CriOS/i.test(ua)) return "Chrome en iPhone";
  return null;
}

export function IosInstallDialog({
  open,
  onOpenChange,
  isIosDevice,
  darkMode,
}: IosInstallDialogProps) {
  const [inAppName, setInAppName] = useState<string | null>(null);
  const [copied, setCopied] = useState(false);

  useEffect(() => {
    if (!open) return;
    let active = true;
    queueMicrotask(() => {
      if (!active) return;
      setInAppName(detectInAppBrowser());
      setCopied(false);
    });
    return () => { active = false; };
  }, [open]);

  const copyCurrentUrl = async () => {
    if (typeof window === "undefined") return;
    try {
      await navigator.clipboard.writeText(window.location.origin);
      setCopied(true);
      window.setTimeout(() => setCopied(false), 2400);
    } catch {
      /* Clipboard may be blocked in restricted webviews */
    }
  };

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent
        className={`w-[calc(100%-1.5rem)] max-w-md rounded-[8px] border p-5 shadow-none ${
          darkMode
            ? "border-zinc-800 bg-zinc-950 text-zinc-100"
            : "border-zinc-300 bg-white text-zinc-900"
        }`}
      >
        <DialogHeader className="text-left">
          <div className="mb-2 flex items-center gap-2.5">
            <span
              className={`flex h-9 w-9 shrink-0 items-center justify-center rounded-[6px] border ${
                darkMode
                  ? "border-zinc-800 bg-zinc-900 text-zinc-100"
                  : "border-zinc-200 bg-zinc-100 text-zinc-900"
              }`}
            >
              <Smartphone size={17} />
            </span>
            <div>
              <DialogTitle className="font-display text-lg font-bold tracking-tight">
                {isIosDevice ? "Instalar Luma en iPhone" : "Instalar Luma"}
              </DialogTitle>
              <DialogDescription
                className={`text-xs ${
                  darkMode ? "text-zinc-400" : "text-zinc-600"
                }`}
              >
                {isIosDevice
                  ? "Apple requiere agregar la app desde el menú de Safari."
                  : "Agrégala a tu pantalla de inicio para abrirla como app."}
              </DialogDescription>
            </div>
          </div>
        </DialogHeader>

        {isIosDevice ? (
          <div className="space-y-3 pt-1">
            {inAppName && (
              <div
                role="alert"
                className={`rounded-[6px] border p-3 text-xs space-y-2 ${
                  darkMode
                    ? "border-amber-500/35 bg-amber-500/10 text-amber-200"
                    : "border-amber-600/30 bg-amber-50 text-amber-900"
                }`}
              >
                <p className="font-semibold flex items-center gap-1.5">
                  <ExternalLink size={13} />
                  <span>Estás abriendo Luma desde {inAppName}</span>
                </p>
                <p className="leading-relaxed opacity-90">
                  {inAppName} no permite instalar apps. Primero toca el ícono de{" "}
                  <strong>Safari</strong> abajo a la derecha (o los 3 puntos →{" "}
                  <strong>Abrir en Safari</strong>).
                </p>
                <button
                  type="button"
                  onClick={() => void copyCurrentUrl()}
                  className={`inline-flex h-8 items-center gap-1.5 rounded-[5px] border px-2.5 text-[11px] font-semibold ${
                    darkMode
                      ? "border-amber-400/30 bg-zinc-950 text-zinc-100"
                      : "border-amber-600/30 bg-white text-zinc-900"
                  }`}
                >
                  {copied ? <Check size={12} /> : <Copy size={12} />}
                  <span>{copied ? "Enlace copiado" : "Copiar enlace para Safari"}</span>
                </button>
              </div>
            )}

            <ol className="space-y-2.5">
              <li
                className={`flex items-start gap-3 rounded-[6px] border p-3 ${
                  darkMode
                    ? "border-zinc-800 bg-zinc-900/70"
                    : "border-zinc-200 bg-zinc-50"
                }`}
              >
                <span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-[5px] border border-[var(--luma-border)] bg-[var(--luma-canvas)]">
                  <Share size={14} />
                </span>
                <div className="text-xs leading-relaxed">
                  <strong className="block font-semibold">
                    1. Toca el botón Compartir
                  </strong>
                  <span className={darkMode ? "text-zinc-400" : "text-zinc-600"}>
                    Es el ícono de cuadrito con flecha hacia arriba{" "}
                    <span className="font-mono font-bold">(↑)</span> en la barra
                    inferior de Safari.
                  </span>
                </div>
              </li>

              <li
                className={`flex items-start gap-3 rounded-[6px] border p-3 ${
                  darkMode
                    ? "border-zinc-800 bg-zinc-900/70"
                    : "border-zinc-200 bg-zinc-50"
                }`}
              >
                <span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-[5px] border border-[var(--luma-border)] bg-[var(--luma-canvas)]">
                  <PlusSquare size={14} />
                </span>
                <div className="text-xs leading-relaxed">
                  <strong className="block font-semibold">
                    2. Elige «Agregar a pantalla de inicio»
                  </strong>
                  <span className={darkMode ? "text-zinc-400" : "text-zinc-600"}>
                    Desliza un poco hacia abajo en el menú hasta ver el ícono{" "}
                    <span className="font-mono font-bold">+</span>.
                  </span>
                </div>
              </li>

              <li
                className={`flex items-start gap-3 rounded-[6px] border p-3 ${
                  darkMode
                    ? "border-zinc-800 bg-zinc-900/70"
                    : "border-zinc-200 bg-zinc-50"
                }`}
              >
                <span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-[5px] border border-[var(--luma-border)] bg-[var(--luma-canvas)]">
                  <Compass size={14} />
                </span>
                <div className="text-xs leading-relaxed">
                  <strong className="block font-semibold">
                    3. Toca «Agregar» arriba a la derecha
                  </strong>
                  <span className={darkMode ? "text-zinc-400" : "text-zinc-600"}>
                    Luma aparecerá junto a tus apps con audio en pantalla
                    bloqueada.
                  </span>
                </div>
              </li>
            </ol>
          </div>
        ) : (
          <div
            className={`rounded-[6px] border p-3.5 text-xs leading-relaxed ${
              darkMode
                ? "border-zinc-800 bg-zinc-900/70 text-zinc-300"
                : "border-zinc-200 bg-zinc-50 text-zinc-700"
            }`}
          >
            Abre el menú de tu navegador y elige{" "}
            <strong>«Instalar aplicación»</strong> o{" "}
            <strong>«Agregar a pantalla de inicio»</strong>.
          </div>
        )}

        <DialogClose asChild>
          <button
            type="button"
            className={`mt-2 inline-flex h-9 w-full items-center justify-center rounded-[6px] text-xs font-semibold transition-opacity hover:opacity-90 ${
              darkMode
                ? "bg-zinc-100 text-zinc-950"
                : "bg-zinc-900 text-white"
            }`}
          >
            Entendido
          </button>
        </DialogClose>
      </DialogContent>
    </Dialog>
  );
}
