import type { Track } from "@/features/music/domain/models";

/** A small, reliable first render while the local catalog is loading. */
export const seedTracks: Track[] = [
  { id: "J7p4bzqLvCw", title: "Blinding Lights", artist: "The Weeknd", album: "After Hours", cover: "https://i.ytimg.com/vi/J7p4bzqLvCw/hqdefault.jpg", color: "#ff2e89", duration: "3:22", videoId: "J7p4bzqLvCw" },
  { id: "pqrUQrAcfo4", title: "Do I Wanna Know?", artist: "Arctic Monkeys", album: "AM", cover: "https://i.ytimg.com/vi/pqrUQrAcfo4/hqdefault.jpg", color: "#5ae2ff", duration: "4:33", videoId: "pqrUQrAcfo4" },
  { id: "J-7knuczw2E", title: "MONACO", artist: "Bad Bunny", album: "Nadie sabe lo que va a pasar mañana", cover: "https://i.ytimg.com/vi/J-7knuczw2E/hqdefault.jpg", color: "#a78bfa", duration: "4:28", videoId: "J-7knuczw2E" },
  { id: "OsfAnsMY21M", title: "Levitating", artist: "Dua Lipa", album: "Future Nostalgia", cover: "https://i.ytimg.com/vi/OsfAnsMY21M/hqdefault.jpg", color: "#ff8a3d", duration: "3:24", videoId: "OsfAnsMY21M" },
  { id: "ZD6rXLXZOEI", title: "bad guy", artist: "Billie Eilish", album: "WHEN WE ALL FALL ASLEEP, WHERE DO WE GO?", cover: "https://i.ytimg.com/vi/ZD6rXLXZOEI/hqdefault.jpg", color: "#9c7cff", duration: "3:15", videoId: "ZD6rXLXZOEI" },
  { id: "kIft-LUHHVA", title: "Espresso", artist: "Sabrina Carpenter", album: "Short n' Sweet", cover: "https://i.ytimg.com/vi/kIft-LUHHVA/hqdefault.jpg", color: "#22d3ee", duration: "2:56", videoId: "kIft-LUHHVA" },
];

/** Old demo IDs pointed to official videos; migrate saved demo tracks to audio catalog IDs. */
export const legacySeedTrackIds: Record<string, string> = {
  "4NRXx6U8ABQ": "J7p4bzqLvCw",
  "bpOSxM0rNPM": "pqrUQrAcfo4",
  "_PJvpq8uOZM": "J-7knuczw2E",
  "TUVcZfQe-Kw": "OsfAnsMY21M",
  "DyDfgMOUjCI": "ZD6rXLXZOEI",
  "eVli-tstM5E": "kIft-LUHHVA",
};

export const resultColors = ["#ff5ca8", "#60a5fa", "#a78bfa", "#fb7185", "#818cf8", "#22d3ee"];
export const profileColors = [
  "#8b5cf6", "#bc5d3f", "#397a70", "#9a6b24", "#805475",
  "#4d6b8a", "#c45568", "#6d7d48", "#b8783e", "#3f777f",
  "#8b6f4e", "#606b78",
];
