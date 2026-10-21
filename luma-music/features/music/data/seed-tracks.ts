import type { Track } from "@/features/music/domain/models";

/** A small, reliable first render while the local catalog is loading. */
export const seedTracks: Track[] = [
  { id: "4NRXx6U8ABQ", title: "Blinding Lights", artist: "The Weeknd", album: "After Hours", cover: "https://i.ytimg.com/vi/4NRXx6U8ABQ/hqdefault.jpg", color: "#ff2e89", duration: "4:22", videoId: "4NRXx6U8ABQ" },
  { id: "bpOSxM0rNPM", title: "Do I Wanna Know?", artist: "Arctic Monkeys", album: "AM", cover: "https://i.ytimg.com/vi/bpOSxM0rNPM/hqdefault.jpg", color: "#5ae2ff", duration: "4:32", videoId: "bpOSxM0rNPM" },
  { id: "_PJvpq8uOZM", title: "MONACO", artist: "Bad Bunny", album: "Nadie sabe lo que va a pasar mañana", cover: "https://i.ytimg.com/vi/_PJvpq8uOZM/hqdefault.jpg", color: "#a78bfa", duration: "4:28", videoId: "_PJvpq8uOZM" },
  { id: "TUVcZfQe-Kw", title: "Levitating", artist: "Dua Lipa", album: "Future Nostalgia", cover: "https://i.ytimg.com/vi/TUVcZfQe-Kw/hqdefault.jpg", color: "#ff8a3d", duration: "3:51", videoId: "TUVcZfQe-Kw" },
  { id: "DyDfgMOUjCI", title: "bad guy", artist: "Billie Eilish", album: "WHEN WE ALL FALL ASLEEP, WHERE DO WE GO?", cover: "https://i.ytimg.com/vi/DyDfgMOUjCI/hqdefault.jpg", color: "#9c7cff", duration: "3:26", videoId: "DyDfgMOUjCI" },
  { id: "eVli-tstM5E", title: "Espresso", artist: "Sabrina Carpenter", album: "Short n' Sweet", cover: "https://i.ytimg.com/vi/eVli-tstM5E/hqdefault.jpg", color: "#22d3ee", duration: "3:21", videoId: "eVli-tstM5E" },
];

export const resultColors = ["#ff5ca8", "#60a5fa", "#a78bfa", "#fb7185", "#818cf8", "#22d3ee"];
export const profileColors = [
  "#6f66df", "#bc5d3f", "#397a70", "#9a6b24", "#805475",
  "#4d6b8a", "#c45568", "#6d7d48", "#b8783e", "#3f777f",
  "#8b6f4e", "#606b78",
];
