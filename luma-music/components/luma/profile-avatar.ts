const mascotIds = new Set(["fox", "bear", "panda", "frog", "cat", "rabbit", "penguin"]);

export function isProfileAvatarToken(source?: string | null): boolean {
  return Boolean(source?.startsWith("luma-avatar:"));
}

export function profileAvatarId(source?: string | null): string | null {
  if (!isProfileAvatarToken(source)) return null;
  const id = source?.slice("luma-avatar:".length) ?? "";
  return mascotIds.has(id) ? id : null;
}
