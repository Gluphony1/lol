"use client";

import Image from "next/image";
import { useState, type CSSProperties } from "react";
import { isProfileAvatarToken, profileAvatarId } from "@/components/luma/profile-avatar";
import { ProfileMascotIllustration } from "@/components/luma/profile-mascot-illustration";

type ListenerAvatarProps = {
  src?: string | null;
  name: string;
  size: number;
  accent?: string;
  fallbackMascotId?: string;
};

export function ListenerAvatar({ src, name, size, accent, fallbackMascotId }: ListenerAvatarProps) {
  const [failedSource, setFailedSource] = useState<string | null>(null);
  const initials = name.trim().split(/\s+/).slice(0, 2).map((part) => part[0]).join("").toLocaleUpperCase() || "L";
  const mascotId = profileAvatarId(src) || ((!src || failedSource === src) ? fallbackMascotId : undefined);

  return (
    <span className="listener-avatar" style={{ width: size, height: size, ...(accent ? { "--profile-accent": accent } as CSSProperties : {}) }} aria-hidden="true">
      {mascotId ? <ProfileMascotIllustration mascotId={mascotId} className="listener-avatar-mascot" /> : <span className="listener-avatar-fallback">{initials}</span>}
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
