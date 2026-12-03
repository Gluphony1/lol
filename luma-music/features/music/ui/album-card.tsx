import type { FocusEventHandler } from "react";

import { CoverArt } from "@/components/luma/track-artwork";
import type { SearchEntity } from "@/features/music/domain/models";

export type AlbumCardItem = Pick<SearchEntity, "id" | "title" | "artist" | "cover">;

type AlbumCardProps = {
  album: AlbumCardItem;
  active?: boolean;
  focused?: boolean;
  caption?: string;
  onSelect: () => void;
  onFocus?: FocusEventHandler<HTMLButtonElement>;
  onBlur?: FocusEventHandler<HTMLButtonElement>;
};

export function AlbumCard({
  album,
  active = false,
  focused = false,
  caption = "Album",
  onSelect,
  onFocus,
  onBlur,
}: AlbumCardProps) {
  return (
    <article
      className="album-release-card"
      data-active={active || undefined}
      data-focused={focused || undefined}
    >
      <button
        type="button"
        className="album-release-trigger"
        aria-label={`Open album ${album.title} by ${album.artist}`}
        aria-current={active ? "true" : undefined}
        onClick={onSelect}
        onFocus={onFocus}
        onBlur={onBlur}
      >
        <span className="album-release-art relative mb-3 block aspect-square w-full overflow-hidden rounded-lg bg-[var(--luma-canvas)]">
          <CoverArt cover={album.cover} alt={`${album.title} cover`} width={260} height={260} className="h-full w-full object-cover" fallbackType="disc" fallbackLabel={album.title} />
        </span>
        <strong>{album.title}</strong>
        <span className="album-release-artist">{album.artist}</span>
        <span className="album-release-caption">{caption}</span>
      </button>
    </article>
  );
}
