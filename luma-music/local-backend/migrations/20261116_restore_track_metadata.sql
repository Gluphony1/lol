-- Restore catalog metadata lost when a bare liked ID overwrote luma_tracks.
-- The profile JSONB retains the title and shareable cover supplied by clients.
WITH candidates AS (
    SELECT DISTINCT ON (track_id)
        track_id,
        LEFT(BTRIM(item->>'title'), 300) AS title,
        LEFT(BTRIM(COALESCE(item->>'cover', '')), 2000) AS cover
    FROM luma_profiles AS profile
    CROSS JOIN LATERAL jsonb_array_elements(
        CASE WHEN jsonb_typeof(profile.payload->'likedTracks') = 'array'
            THEN profile.payload->'likedTracks' ELSE '[]'::jsonb END
    ) AS item
    CROSS JOIN LATERAL (
        SELECT COALESCE(NULLIF(item->>'videoId', ''), item->>'id') AS track_id
    ) AS identity
    WHERE track_id IS NOT NULL
      AND BTRIM(COALESCE(item->>'title', '')) NOT IN ('', 'Unknown track')
    ORDER BY track_id, profile.updated_at DESC
), repaired AS (
    UPDATE luma_tracks AS stored
    SET title = CASE WHEN stored.title IN ('', 'Unknown track')
            THEN candidates.title ELSE stored.title END,
        cover_url = CASE
            WHEN (stored.cover_url = '' OR stored.cover_url LIKE '/data/%'
                  OR stored.cover_url LIKE '/storage/%')
                 AND candidates.cover ~* '^https?://'
            THEN candidates.cover ELSE stored.cover_url END,
        updated_at = now()
    FROM candidates
    WHERE stored.video_id = candidates.track_id
      AND (stored.title IN ('', 'Unknown track')
           OR ((stored.cover_url = '' OR stored.cover_url LIKE '/data/%'
                OR stored.cover_url LIKE '/storage/%')
               AND candidates.cover ~* '^https?://'))
    RETURNING stored.video_id
)
SELECT COUNT(*) AS repaired_tracks FROM repaired;
