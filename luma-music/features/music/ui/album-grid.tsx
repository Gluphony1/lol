import { CoverArt } from "@/components/luma/track-artwork";

export type AlbumGridItem = {
  id: string;
  title: string;
  artist: string;
  coverUrl: string;
  videoId?: string;
  year?: string;
};

type AlbumGridProps = {
  albums: AlbumGridItem[];
  onAlbumClick: (id: string) => void;
  activeAlbumId?: string;
  focusedAlbumId?: string;
  onAlbumFocus?: (id: string) => void;
  onAlbumBlur?: (id: string) => void;
  onViewAll?: () => void;
};

export function AlbumGrid({
  albums,
  onAlbumClick,
  activeAlbumId,
  focusedAlbumId,
  onAlbumFocus,
  onAlbumBlur,
  onViewAll,
}: AlbumGridProps) {
  return (
    <section className="dashboard-albums w-full space-y-6" aria-labelledby="recommended-albums-heading">
      <header className="dashboard-albums-heading flex items-baseline justify-between border-b border-[var(--luma-border)] pb-3">
        <h2 id="recommended-albums-heading" className="font-display text-xl font-bold tracking-tight text-[var(--luma-ink)] select-none">
          Recommended albums
        </h2>
        {onViewAll && (
          <button
            type="button"
            className="dashboard-albums-view-all text-xs font-medium text-[var(--luma-muted)] transition-colors hover:text-[var(--luma-ink)] focus-visible:outline focus-visible:outline-1 focus-visible:outline-[var(--luma-muted)]"
            onClick={onViewAll}
          >
            View all
          </button>
        )}
      </header>

      {albums.length > 0 ? (
        <div className="dashboard-album-grid grid grid-cols-2 gap-4 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-5 xl:grid-cols-6">
          {albums.map((album) => {
            const isActive = album.id === activeAlbumId;
            const isFocused = album.id === focusedAlbumId;

            return (
              <article
                key={album.id}
                className="dashboard-album-item min-w-0"
                data-active={isActive || undefined}
                data-focused={isFocused || undefined}
              >
                <button
                  type="button"
                  className={`dashboard-album-trigger group flex w-full min-w-0 flex-col rounded-md border p-3 text-left transition-colors duration-150 focus-visible:outline focus-visible:outline-1 focus-visible:outline-zinc-400 ${
                    isActive
                      ? "border-[var(--luma-lime)] bg-[var(--luma-surface-hover)]"
                      : "border-[var(--luma-border)] bg-[var(--luma-surface)] hover:border-[var(--luma-muted)] hover:bg-[var(--luma-surface-hover)]"
                  }`}
                  aria-label={`${isActive ? "Now playing" : "Open album"}: ${album.title} by ${album.artist}`}
                  aria-current={isActive ? "true" : undefined}
                  onClick={() => onAlbumClick(album.id)}
                  onFocus={() => onAlbumFocus?.(album.id)}
                  onBlur={() => onAlbumBlur?.(album.id)}
                >
                  <span className="dashboard-album-art relative mb-3 block aspect-square w-full overflow-hidden rounded-lg bg-[var(--luma-canvas)]">
                    <CoverArt
                      cover={album.coverUrl}
                      videoId={album.videoId}
                      alt={`${album.title} cover`}
                      width={320}
                      height={320}
                      className="h-full w-full object-cover"
                      fallbackType="disc"
                      fallbackLabel={album.title}
                    />
                    {isActive && (
                      <span className="dashboard-album-playing absolute inset-0 flex items-center justify-center bg-black/60 text-white">
                        <span className="sr-only">Now playing</span>
                        <span aria-hidden="true" className="flex items-center gap-1">
                          <span className="h-4 w-1 bg-zinc-200" />
                          <span className="h-3 w-1 bg-zinc-400" />
                          <span className="h-4 w-1 bg-zinc-200" />
                        </span>
                      </span>
                    )}
                  </span>

                  <span className="dashboard-album-copy flex min-w-0 flex-col gap-1">
                    <span className="dashboard-album-title text-sm font-semibold tracking-tight text-[var(--luma-ink)]">
                      {album.title}
                    </span>
                    <span className="dashboard-album-artist text-xs font-medium text-[var(--luma-muted)]">
                      {album.artist}
                    </span>
                    {album.year && <span className="dashboard-album-year pt-1 font-mono text-[10px] text-[var(--luma-muted)]">{album.year}</span>}
                  </span>
                </button>
              </article>
            );
          })}
        </div>
      ) : (
        <p className="dashboard-albums-empty border-t border-[var(--luma-border)] pt-5 text-sm text-[var(--luma-muted)]">
          No albums to show yet. Keep listening and your recommendations will build over time.
        </p>
      )}
    </section>
  );
}
