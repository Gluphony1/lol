"use client";

import Image from "next/image";
import { useState } from "react";

type ListenerAvatarProps = {
  src?: string | null;
  name: string;
  size: number;
};

export function ListenerAvatar({ src, name, size }: ListenerAvatarProps) {
  const [failedSource, setFailedSource] = useState<string | null>(null);
  const initials = name.trim().split(/\s+/).slice(0, 2).map((part) => part[0]).join("").toLocaleUpperCase() || "L";

  return (
    <span className="listener-avatar" style={{ width: size, height: size }} aria-hidden="true">
      <span className="listener-avatar-fallback">{initials}</span>
      {src && failedSource !== src && (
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
