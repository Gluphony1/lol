"use client";

import Image from "next/image";
import { useMemo, useState } from "react";
import { Disc3 } from "lucide-react";

import { artworkUrl } from "@/features/music/lib/track-utils";

type TrackArtworkProps = {
  cover?: string | null;
  videoId?: string | null;
  alt?: string;
  width: number;
  height: number;
  className?: string;
  priority?: boolean;
  fallbackType?: "brand" | "disc";
  fallbackLabel?: string;
};

const isRemoteOrInlineArtwork = (value: string) => {
  if (value.startsWith("data:image/")) return true;
  try {
    const url = new URL(value);
    return url.protocol === "https:" || url.protocol === "http:";
  } catch {
    return false;
  }
};

const isBrandPlaceholder = (value: string) => {
  try {
    const decoded = decodeURIComponent(value);
    return /(?:^|\/)icon-192\.png(?:$|[?#])/i.test(decoded);
  } catch {
    return /icon-192\.png/i.test(value);
  }
};

const isYouTubeThumbnail = (value: string) => {
  try {
    return /(?:ytimg\.com|hqdefault)/i.test(decodeURIComponent(value));
  } catch {
    return /(?:ytimg\.com|hqdefault)/i.test(value);
  }
};

const sourceFingerprint = (source: string) => {
  let hash = 2166136261;
  for (let index = 0; index < source.length; index += 1) {
    hash = Math.imul(hash ^ source.charCodeAt(index), 16777619);
  }
  return `${source.length}-${(hash >>> 0).toString(36)}`;
};

function ArtworkImage({
  candidates,
  alt,
  width,
  height,
  className,
  priority,
  fallbackType,
  fallbackLabel,
}: TrackArtworkProps & { candidates: string[] }) {
  const [candidateIndex, setCandidateIndex] = useState(0);
  const currentSource = candidates[Math.min(candidateIndex, candidates.length - 1)];
  const isTerminalPlaceholder = isBrandPlaceholder(currentSource);
  const shouldCropThumbnail = isYouTubeThumbnail(currentSource);
  const fillsParent = /\b(?:w-full|h-full)\b/.test(className || "");

  if (fallbackType === "disc" && isTerminalPlaceholder) {
    return (
      <span
        className={`luma-album-art-fallback ${className || ""}`}
        role="img"
        aria-label={fallbackLabel || `${alt || "Album"} artwork unavailable`}
      >
        <Disc3 size={20} strokeWidth={1.7} aria-hidden="true" />
        {fallbackLabel && <span>{fallbackLabel}</span>}
      </span>
    );
  }

  const image = (
    <Image
      src={currentSource}
      alt={alt || ""}
      width={width}
      height={height}
      className={shouldCropThumbnail ? "luma-track-artwork luma-cover-crop-image h-full w-full object-cover" : ["luma-track-artwork", className].filter(Boolean).join(" ")}
      unoptimized
      priority={priority}
      loading={priority ? "eager" : "lazy"}
      decoding="async"
      referrerPolicy="no-referrer"
      onError={() => setCandidateIndex((index) => Math.min(index + 1, candidates.length - 1))}
    />
  );

  if (!shouldCropThumbnail) return image;

  return (
    <span
      className={`luma-youtube-cover-frame aspect-square ${className || ""}`}
      style={fillsParent ? undefined : { width, height }}
    >
      {image}
    </span>
  );
}

export function CoverArt({
  cover,
  videoId,
  alt = "",
  width,
  height,
  className,
  priority = false,
  fallbackType = "disc",
  fallbackLabel,
}: TrackArtworkProps) {
  const candidates = useMemo(() => {
    const values: string[] = [];
    const artwork = cover?.trim() ?? "";
    if (isRemoteOrInlineArtwork(artwork) && !isBrandPlaceholder(artwork)) {
      if (artwork.startsWith("http")) {
        values.push(artworkUrl(artwork, Math.max(width, height)), artwork);
      } else {
        values.push(artwork);
      }
    }
    if (videoId && /^[\w-]{11}$/.test(videoId)) {
      values.push(`https://i.ytimg.com/vi/${videoId}/hq720.jpg`);
      values.push(`https://i.ytimg.com/vi/${videoId}/hqdefault.jpg`);
    }
    values.push("/icon-192.png");
    return [...new Set(values)];
  }, [cover, height, videoId, width]);
  const candidateKey = useMemo(() => `${sourceFingerprint(candidates[0])}:${videoId || ""}:${width}x${height}`, [candidates, height, videoId, width]);
  return <ArtworkImage key={candidateKey} candidates={candidates} alt={alt} width={width} height={height} className={className} priority={priority} fallbackType={fallbackType} fallbackLabel={fallbackLabel} />;
}

export const TrackArtwork = CoverArt;
