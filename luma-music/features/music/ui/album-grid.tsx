import Image from "next/image";

export type AlbumGridItem = {
  id: string;
  title: string;
  artist: string;
  coverUrl: string;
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
      <header className="dashboard-albums-heading flex items-baseline justify-between border-b border-zinc-800 pb-3">
        <h2 id="recommended-albums-heading" className="text-xl font-bold tracking-tight text-white select-none">
          Recommended albums
        </h2>
        {onViewAll && (
          <button
            type="button"
            className="dashboard-albums-view-all text-xs font-medium text-zinc-400 transition-colors hover:text-white focus-visible:outline focus-visible:outline-1 focus-visible:outline-zinc-400"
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
                  className={`dashboard-album-trigger group flex w-full min-w-0 flex-col gap-3 rounded-md border p-3 text-left transition-colors duration-150 focus-visible:outline focus-visible:outline-1 focus-visible:outline-zinc-400 ${
                    isActive
                      ? "border-zinc-500 bg-zinc-900/80"
                      : "border-zinc-800 bg-zinc-900/20 hover:border-zinc-700 hover:bg-zinc-900/60"
                  }`}
                  aria-label={`${isActive ? "Now playing" : "Open album"}: ${album.title} by ${album.artist}`}
                  aria-current={isActive ? "true" : undefined}
                  onClick={() => onAlbumClick(album.id)}
                  onFocus={() => onAlbumFocus?.(album.id)}
                  onBlur={() => onAlbumBlur?.(album.id)}
                >
                  <span className="dashboard-album-art relative block aspect-square w-full overflow-hidden rounded-sm bg-zinc-800">
                    <Image
                      src={album.coverUrl}
                      alt={`${album.title} cover`}
                      width={320}
                      height={320}
                      className="h-full w-full object-cover"
                      unoptimized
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
                    <span className="dashboard-album-title text-sm font-semibold tracking-tight text-white group-hover:text-zinc-200">
                      {album.title}
                    </span>
                    <span className="dashboard-album-artist text-xs font-medium text-zinc-400">
                      {album.artist}
                    </span>
                    {album.year && <span className="dashboard-album-year pt-1 font-mono text-[10px] text-zinc-500">{album.year}</span>}
                  </span>
                </button>
              </article>
            );
          })}
        </div>
      ) : (
        <p className="dashboard-albums-empty border-t border-zinc-800 pt-5 text-sm text-zinc-400">
          No albums to show yet. Keep listening and your recommendations will build over time.
        </p>
      )}
    </section>
  );
}
