"use client";

import Image from "next/image";
import { useState } from "react";
import { isProfileAvatarToken, profileAvatarEmoji } from "@/components/luma/profile-avatar";

type ListenerAvatarProps = {
  src?: string | null;
  name: string;
  size: number;
  accent?: string;
};

export function ListenerAvatar({ src, name, size, accent }: ListenerAvatarProps) {
  const [failedSource, setFailedSource] = useState<string | null>(null);
  const initials = name.trim().split(/\s+/).slice(0, 2).map((part) => part[0]).join("").toLocaleUpperCase() || "L";
  const mascot = profileAvatarEmoji(src);

  return (
    <span className="listener-avatar" style={{ width: size, height: size, ...(accent ? { backgroundColor: `${accent}2e`, borderColor: `${accent}99` } : {}) }} aria-hidden="true">
      <span className="listener-avatar-fallback">{mascot || initials}</span>
      {src && !isProfileAvatarToken(src) && failedSource !== src && (
        <Image
          src={src}
          alt=""
          width={size}
          height={size}
          unoptimized
          className="listener-avatar-image"
          onError={() => setFailedSource(src)}
        />
      )}
    </span>
  );
}
