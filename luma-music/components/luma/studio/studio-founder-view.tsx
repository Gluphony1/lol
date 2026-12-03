"use client";

import {
  AudioLines,
  Check,
  Cloud,
  ExternalLink,
  Layers,
  ShieldCheck,
  SlidersHorizontal,
  Sparkles,
  UserRound,
} from "lucide-react";
import {
  VisualizerModeSelector,
  type VisualizerGain,
  type VisualizerMode,
} from "@/components/luma/frequency-visualizer";

export interface StudioFounderViewProps {
  googleEmail: string;
  googleConfigured: boolean;
  isFounder: boolean;
  visualizerMode: VisualizerMode;
  visualizerGain: VisualizerGain;
  syncBrandAccent: boolean;
  profileAccent: string;
  accentOptions: string[];
  onSetVisualizerMode: (mode: VisualizerMode) => void;
  onSetVisualizerGain: (gain: VisualizerGain) => void;
  onToggleSyncBrandAccent: () => void;
  onSelectAccent: (color: string) => void;
  onConnectGoogle: () => void;
}

const STUDIO_SKINS = [
  {
    id: "obsidian-console",
    name: "Obsidian Desk 01",
    tier: "Included",
    surface: "#09090b",
    panel: "#121215",
    description: "Zero-glare zinc studio reference console.",
  },
  {
    id: "graphite-rack",
    name: "Graphite Rack 02",
    tier: "Founder Pass",
    surface: "#101114",
    panel: "#181a1f",
    description: "Calibrated warm-slate mastering layout with precision meters.",
  },
  {
    id: "ceramic-daylight",
    name: "Ceramic Daylight",
    tier: "Founder Pass",
    surface: "#f5f5f4",
    panel: "#ffffff",
    description: "High-contrast architectural paper mode for bright rooms.",
  },
];

export function StudioFounderView({
  googleEmail,
  googleConfigured,
  isFounder,
  visualizerMode,
  visualizerGain,
  syncBrandAccent,
  profileAccent,
  accentOptions,
  onSetVisualizerMode,
  onSetVisualizerGain,
  onToggleSyncBrandAccent,
  onSelectAccent,
  onConnectGoogle,
}: StudioFounderViewProps) {
  const checkoutBaseUrl =
    process.env.NEXT_PUBLIC_FOUNDER_CHECKOUT_URL?.trim() || "";

  const checkoutHref = checkoutBaseUrl
    ? `${checkoutBaseUrl}${checkoutBaseUrl.includes("?") ? "&" : "?"}${
        googleEmail
          ? `checkout[email]=${encodeURIComponent(
              googleEmail
            )}&checkout[custom][google_email]=${encodeURIComponent(googleEmail)}`
          : ""
      }`
    : "";

  return (
    <div className="space-y-8 pb-8">
      {/* Header */}
      <header className="space-y-1.5">
        <p className="font-mono text-[10px] uppercase tracking-[0.14em] text-[var(--luma-muted)]">
          LUMA STUDIO · SOFTWARE &amp; CUSTOMIZATION
        </p>
        <h1 className="font-display text-2xl sm:text-3xl font-bold tracking-tight text-[var(--luma-ink)]">
          Studio Console &amp; Founder Pass
        </h1>
        <p className="max-w-2xl text-xs sm:text-sm leading-relaxed text-[var(--luma-muted)]">
          Configure your live audio interface today, or unlock lifetime Studio
          console themes, priority multi-device cloud sync, and supporter perks
          with a single one-time pass.
        </p>
      </header>

      {/* Tier Comparison: Free Listener vs Founder Pass */}
      <section
        aria-label="Membership tiers"
        className="grid grid-cols-1 lg:grid-cols-2 gap-4"
      >
        {/* Free Tier */}
        <article className="flex flex-col justify-between rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] p-5 sm:p-6">
          <div className="space-y-4">
            <div className="flex items-center justify-between gap-2">
              <span className="rounded-[4px] border border-[var(--luma-border)] bg-[var(--luma-canvas)] px-2 py-0.5 font-mono text-[10px] uppercase tracking-wider text-[var(--luma-muted)]">
                Active Plan
              </span>
              <span className="font-mono text-sm font-bold text-[var(--luma-ink)]">
                $0
              </span>
            </div>

            <div>
              <h2 className="font-display text-xl font-bold text-[var(--luma-ink)]">
                LUMA Standard
              </h2>
              <p className="mt-1 text-xs text-[var(--luma-muted)]">
                Essential listening console on web, iPhone PWA, and Android.
              </p>
            </div>

            <ul className="space-y-2.5 border-t border-[var(--luma-border)] pt-4 text-xs text-[var(--luma-ink)]/90">
              <li className="flex items-start gap-2.5">
                <Check size={14} className="mt-0.5 shrink-0 text-[var(--luma-muted)]" />
                <span>Full streaming playback, custom playlists, and synced lyrics</span>
              </li>
              <li className="flex items-start gap-2.5">
                <Check size={14} className="mt-0.5 shrink-0 text-[var(--luma-muted)]" />
                <span>Private local audio file player and offline device cache</span>
              </li>
              <li className="flex items-start gap-2.5">
                <Check size={14} className="mt-0.5 shrink-0 text-[var(--luma-muted)]" />
                <span>Obsidian Desk dark &amp; light monochrome themes</span>
              </li>
              <li className="flex items-start gap-2.5">
                <Check size={14} className="mt-0.5 shrink-0 text-[var(--luma-muted)]" />
                <span>Standard 4-mode audio spectrum visualizer</span>
              </li>
            </ul>
          </div>

          <div className="mt-6 border-t border-[var(--luma-border)] pt-4 text-[11px] text-[var(--luma-muted)]">
            Included free for every listener.
          </div>
        </article>

        {/* One-Time Founder Pass */}
        <article className="flex flex-col justify-between rounded-[8px] border border-[var(--luma-ink)]/30 bg-[var(--luma-surface)] p-5 sm:p-6">
          <div className="space-y-4">
            <div className="flex items-center justify-between gap-2">
              <span className="inline-flex items-center gap-1.5 rounded-[4px] border border-[var(--luma-border)] bg-[var(--luma-surface-hover)] px-2 py-0.5 font-mono text-[10px] font-semibold uppercase tracking-wider text-[var(--luma-ink)]">
                <Sparkles size={11} />
                <span>
                  {isFounder
                    ? "Founder Pass Active"
                    : "Locked · One-time unlock"}
                </span>
              </span>
              <span className="font-mono text-sm font-bold text-[var(--luma-ink)]">
                {isFounder ? "Unlocked" : "Founder Pass"}
              </span>
            </div>

            <div>
              <h2 className="font-display text-xl font-bold text-[var(--luma-ink)]">
                LUMA Founder Pass
              </h2>
              <p className="mt-1 text-xs leading-relaxed text-[var(--luma-muted)]">
                Pay once, keep forever. Linked directly to your Google account so
                your perks follow you across iPhone, Android, and desktop.
              </p>
            </div>

            <ul className="space-y-2.5 border-t border-[var(--luma-border)] pt-4 text-xs text-[var(--luma-ink)]">
              <li className="flex items-start gap-2.5">
                <Layers size={14} className="mt-0.5 shrink-0 text-[var(--luma-muted)]" />
                <span>
                  <strong>Studio Skins Pack 01 included:</strong> Graphite Rack,
                  Ceramic Daylight, and custom accent calibration
                </span>
              </li>
              <li className="flex items-start gap-2.5">
                <Cloud size={14} className="mt-0.5 shrink-0 text-[var(--luma-muted)]" />
                <span>
                  <strong>Priority Cloud Household Sync:</strong> sync up to 7
                  separate listener libraries under your Google account
                </span>
              </li>
              <li className="flex items-start gap-2.5">
                <AudioLines size={14} className="mt-0.5 shrink-0 text-[var(--luma-muted)]" />
                <span>
                  <strong>Pro Audio Deck Tools:</strong> precision BPM Tempo Lab,
                  5-second DJ crossfade presets, and high-density spectrum gain
                </span>
              </li>
              <li className="flex items-start gap-2.5">
                <ShieldCheck size={14} className="mt-0.5 shrink-0 text-[var(--luma-muted)]" />
                <span>
                  <strong>Verified Founder Badge</strong> on your public profile
                  and published community playlists
                </span>
              </li>
            </ul>
          </div>

          <div className="mt-6 space-y-3 border-t border-[var(--luma-border)] pt-4">
            {/* Google Account Binding Status */}
            <div className="flex items-center justify-between gap-2 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-canvas)] px-3 py-2 text-xs">
              <span className="flex min-w-0 items-center gap-2">
                <UserRound size={14} className="shrink-0 text-[var(--luma-muted)]" />
                <span className="truncate text-[var(--luma-muted)]">
                  {googleEmail
                    ? `Linked to ${googleEmail}`
                    : "Connect Google first so your pass activates automatically"}
                </span>
              </span>
              {!googleEmail && googleConfigured && (
                <button
                  type="button"
                  onClick={onConnectGoogle}
                  className="shrink-0 rounded-[4px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-2 py-1 text-[11px] font-semibold text-[var(--luma-ink)] hover:bg-[var(--luma-surface-hover)]"
                >
                  Connect
                </button>
              )}
            </div>

            <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2.5">
              {isFounder ? (
                <span className="inline-flex h-9 items-center justify-center gap-2 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface-hover)] px-4 text-xs font-semibold text-[var(--luma-ink)]">
                  <Check size={14} />
                  <span>Founder Pass active on this account</span>
                </span>
              ) : checkoutHref ? (
                <a
                  href={checkoutHref}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="inline-flex h-9 items-center justify-center gap-2 rounded-[6px] bg-[var(--luma-ink)] px-4 text-xs font-semibold text-[var(--luma-canvas)] transition-opacity hover:opacity-90"
                >
                  <span>Unlock Founder Pass</span>
                  <ExternalLink size={13} />
                </a>
              ) : (
                <button
                  type="button"
                  onClick={
                    !googleEmail && googleConfigured ? onConnectGoogle : undefined
                  }
                  disabled={Boolean(googleEmail || !googleConfigured)}
                  className="inline-flex h-9 items-center justify-center gap-2 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface-hover)] px-4 text-xs font-semibold text-[var(--luma-ink)] disabled:opacity-75"
                >
                  <span>
                    {googleEmail
                      ? "Founder Pass checkout opening soon"
                      : "Connect Google to reserve Founder Pass"}
                  </span>
                </button>
              )}

              <span className="text-[11px] text-[var(--luma-muted)]">
                14-day refund guarantee ·{" "}
                <a href="/terms" className="underline hover:text-[var(--luma-ink)]">
                  Terms &amp; Refunds
                </a>
              </span>
            </div>
          </div>
        </article>
      </section>

      {/* Live Console Calibration Controls (Active Right Now) */}
      <section
        aria-label="Live studio calibration"
        className="rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] p-5 sm:p-6 space-y-5"
      >
        <div className="flex items-center justify-between gap-3 border-b border-[var(--luma-border)] pb-3.5">
          <div>
            <p className="inline-flex items-center gap-1.5 font-mono text-[10px] uppercase tracking-[0.12em] text-[var(--luma-muted)]">
              <SlidersHorizontal size={12} />
              <span>Active Console Calibration</span>
            </p>
            <h2 className="mt-0.5 font-display text-lg font-bold text-[var(--luma-ink)]">
              Audio visualizer &amp; frequency controls
            </h2>
          </div>
        </div>

        <div className="grid grid-cols-1 md:grid-cols-3 gap-5">
          {/* Mode */}
          <div className="space-y-2">
            <p className="text-xs font-semibold text-[var(--luma-ink)]">
              Visualizer geometry
            </p>
            <p className="text-[11px] text-[var(--luma-muted)]">
              Choose how real-time frequency bands render in Now Playing.
            </p>
            <div className="pt-1">
              <VisualizerModeSelector
                mode={visualizerMode}
                onChange={onSetVisualizerMode}
              />
            </div>
          </div>

          {/* Gain */}
          <div className="space-y-2">
            <p className="text-xs font-semibold text-[var(--luma-ink)]">
              Spectrum sensitivity
            </p>
            <p className="text-[11px] text-[var(--luma-muted)]">
              Adjust meter response across quiet acoustic or loud club mixes.
            </p>
            <div className="flex items-center gap-1.5 pt-1">
              {(["calm", "balanced", "overdrive"] as const).map((gain) => {
                const active = visualizerGain === gain;
                return (
                  <button
                    key={gain}
                    type="button"
                    aria-pressed={active}
                    onClick={() => onSetVisualizerGain(gain)}
                    className={`h-8.5 rounded-[6px] border px-3 text-xs font-medium capitalize transition-colors ${
                      active
                        ? "border-[var(--luma-ink)]/35 bg-[var(--luma-surface-hover)] font-semibold text-[var(--luma-ink)]"
                        : "border-[var(--luma-border)] bg-[var(--luma-canvas)] text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
                    }`}
                  >
                    {gain}
                  </button>
                );
              })}
            </div>
          </div>

          {/* Accent calibration */}
          <div className="space-y-2">
            <div className="flex items-center justify-between">
              <p className="text-xs font-semibold text-[var(--luma-ink)]">
                Transport accent frequency
              </p>
              <button
                type="button"
                role="switch"
                aria-checked={syncBrandAccent}
                onClick={onToggleSyncBrandAccent}
                className="rounded-[4px] border border-[var(--luma-border)] bg-[var(--luma-canvas)] px-2 py-0.5 font-mono text-[10px] text-[var(--luma-ink)]"
              >
                {syncBrandAccent ? "Synced" : "Classic lime"}
              </button>
            </div>
            <p className="text-[11px] text-[var(--luma-muted)]">
              Syncs only the Play button and active progress bar to your listener
              color.
            </p>
            <div className="flex flex-wrap items-center gap-2 pt-1">
              {accentOptions.map((color) => {
                const selected =
                  color.toLowerCase() === profileAccent.toLowerCase();
                return (
                  <button
                    key={color}
                    type="button"
                    onClick={() => onSelectAccent(color)}
                    aria-label={`Select accent ${color}`}
                    aria-pressed={selected}
                    style={{ backgroundColor: color }}
                    className={`flex h-6 w-6 items-center justify-center rounded-full border ${
                      selected
                        ? "border-[var(--luma-ink)] ring-2 ring-[var(--luma-ink)]/30"
                        : "border-black/20"
                    }`}
                  />
                );
              })}
            </div>
          </div>
        </div>
      </section>

      {/* Studio Skins Preview Catalog */}
      <section aria-label="Studio console designs" className="space-y-3.5">
        <div>
          <h2 className="font-display text-lg font-bold text-[var(--luma-ink)]">
            Studio Console Designs
          </h2>
          <p className="text-xs text-[var(--luma-muted)]">
            Architectural console surfaces crafted for distraction-free listening.
          </p>
        </div>

        <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
          {STUDIO_SKINS.map((skin) => (
            <div
              key={skin.id}
              className="rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] p-4 space-y-3"
            >
              <div
                className="flex h-24 items-end justify-between rounded-[6px] border border-[var(--luma-border)] p-3"
                style={{ backgroundColor: skin.surface }}
              >
                <div
                  className="h-10 w-24 rounded-[4px] border border-white/10"
                  style={{ backgroundColor: skin.panel }}
                />
                <span className="rounded-[4px] border border-white/15 bg-black/60 px-2 py-0.5 font-mono text-[10px] text-zinc-200">
                  {skin.tier}
                </span>
              </div>
              <div>
                <h3 className="font-display text-sm font-bold text-[var(--luma-ink)]">
                  {skin.name}
                </h3>
                <p className="mt-0.5 text-xs text-[var(--luma-muted)]">
                  {skin.description}
                </p>
              </div>
            </div>
          ))}
        </div>
      </section>
    </div>
  );
}
