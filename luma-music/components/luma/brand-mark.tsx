"use client";

import { useEffect, useState, type CSSProperties } from "react";

type BrandMarkProps = {
  isPlaying?: boolean;
  animated?: boolean;
  size?: number;
  colorOverride?: string;
  className?: string;
};

export function getAccentInkColor(hexColor: string) {
  const hex = hexColor.replace(/^#/, "");
  if (!/^[\da-f]{6}$/i.test(hex)) return "#08090a";
  const channels = [0, 2, 4].map((start) => parseInt(hex.slice(start, start + 2), 16) / 255);
  const linear = channels.map((channel) => channel <= 0.04045 ? channel / 12.92 : ((channel + 0.055) / 1.055) ** 2.4);
  const luminance = linear[0] * 0.2126 + linear[1] * 0.7152 + linear[2] * 0.0722;
  return luminance >= 0.36 ? "#08090a" : "#ffffff";
}

export function BrandMark({ isPlaying = false, animated, size = 30, colorOverride, className = "" }: BrandMarkProps) {
  const [pageVisible, setPageVisible] = useState(true);

  useEffect(() => {
    const updateVisibility = () => setPageVisible(document.visibilityState === "visible");
    updateVisibility();
    document.addEventListener("visibilitychange", updateVisibility);
    return () => document.removeEventListener("visibilitychange", updateVisibility);
  }, []);

  const shouldAnimate = animated ?? isPlaying;
  const padding = size * 0.2;
  const barWidth = Math.max(2, size * 0.1);
  const barHeights = [size * 0.27, size * 0.5, size * 0.37];
  const style = {
    width: size,
    height: size,
    padding,
    ...(colorOverride ? { backgroundColor: colorOverride, color: getAccentInkColor(colorOverride) } : {}),
  } as CSSProperties;

  return (
    <span className={`brand-mark${shouldAnimate && pageVisible ? " is-playing" : ""}${className ? ` ${className}` : ""}`} style={style} aria-hidden="true">
      {barHeights.map((height, index) => <i key={index} className="luma-eq-bar" style={{ width: barWidth, height }} />)}
    </span>
  );
}
