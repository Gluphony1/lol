"use client";

import Image from "next/image";
import { useMemo, useState } from "react";

import { artworkUrl } from "@/features/music/lib/track-utils";

type TrackArtworkProps = {
  cover?: string | null;
  videoId?: string | null;
  alt?: string;
  width: number;
  height: number;
  className?: string;
  priority?: boolean;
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

export function TrackArtwork({
  cover,
  videoId,
  alt = "",
  width,
  height,
  className,
  priority = false,
}: TrackArtworkProps) {
  const candidates = useMemo(() => {
    const values: string[] = [];
    const artwork = cover?.trim() ?? "";
    if (isRemoteOrInlineArtwork(artwork)) {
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
  const candidateKey = candidates[0];
  const [fallback, setFallback] = useState({ key: "", index: 0 });
  const candidateIndex = fallback.key === candidateKey ? fallback.index : 0;

  return (
    <Image
      src={candidates[Math.min(candidateIndex, candidates.length - 1)]}
      alt={alt}
      width={width}
      height={height}
      className={className}
      unoptimized
      priority={priority}
      onError={() => {
        if (candidateIndex < candidates.length - 1) {
          setFallback({ key: candidateKey, index: candidateIndex + 1 });
        }
      }}
    />
  );
}
