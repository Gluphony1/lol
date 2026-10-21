type MediaLoadingSkeletonProps = {
  layout: "grid" | "rows";
  count?: number;
  label: string;
};

export function MediaLoadingSkeleton({ layout, count = 6, label }: MediaLoadingSkeletonProps) {
  return (
    <div className={`media-loading-state media-loading-${layout}`} role="status" aria-live="polite" aria-label={label}>
      <div className="media-loading-heading" aria-hidden="true">
        <span className="media-loading-mark"><i /><i /><i /></span>
        <span className="media-loading-copy"><strong>Curating your mix</strong><small>{label}</small></span>
        <span className="media-loading-activity">Loading</span>
      </div>
      <span className="media-loading-rail" aria-hidden="true"><i /></span>
      <div className={`media-skeleton media-skeleton-${layout}`} aria-hidden="true">
        {Array.from({ length: count }, (_, index) => (
          <div className="media-skeleton-item" key={index}>
            <span className="media-skeleton-art" />
            <span className="media-skeleton-copy">
              <i />
              <i />
              {layout === "grid" && <i />}
            </span>
          </div>
        ))}
      </div>
    </div>
  );
}
