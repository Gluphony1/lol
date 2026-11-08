const mascotEmojis: Record<string, string> = {
  fox: "🦊",
  bear: "🐻",
  panda: "🐼",
  frog: "🐸",
  cat: "🐱",
  rabbit: "🐰",
  penguin: "🐧",
};

export function isProfileAvatarToken(source?: string | null): boolean {
  return Boolean(source?.startsWith("luma-avatar:"));
}

export function profileAvatarEmoji(source?: string | null): string | null {
  if (!isProfileAvatarToken(source)) return null;
  return mascotEmojis[source.slice("luma-avatar:".length)] || null;
}
