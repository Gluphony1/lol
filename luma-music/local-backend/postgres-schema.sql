CREATE TABLE IF NOT EXISTS luma_profiles (
    profile_id text PRIMARY KEY,
    payload jsonb NOT NULL DEFAULT '{}'::jsonb,
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS listening_profiles (
    id uuid PRIMARY KEY,
    display_name text NOT NULL CHECK (char_length(display_name) BETWEEN 1 AND 60),
    avatar_id text NOT NULL DEFAULT '',
    created_at timestamptz NOT NULL DEFAULT now(),
    registration_ip text NOT NULL DEFAULT '',
    registration_device_id text NOT NULL DEFAULT ''
);

ALTER TABLE listening_profiles ADD COLUMN IF NOT EXISTS registration_device_id text NOT NULL DEFAULT '';

CREATE INDEX IF NOT EXISTS listening_profiles_created_at_idx ON listening_profiles(created_at);
CREATE INDEX IF NOT EXISTS listening_profiles_registration_ip_idx ON listening_profiles(registration_ip);
CREATE INDEX IF NOT EXISTS listening_profiles_device_id_idx ON listening_profiles(registration_device_id);

CREATE TABLE IF NOT EXISTS luma_google_accounts (
    google_sub text PRIMARY KEY,
    email text NOT NULL,
    display_name text NOT NULL DEFAULT '',
    avatar_url text NOT NULL DEFAULT '',
    registration_ip text NOT NULL DEFAULT '',
    profile_id uuid REFERENCES listening_profiles(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE luma_google_accounts DROP CONSTRAINT IF EXISTS luma_google_accounts_registration_ip_check;
ALTER TABLE luma_google_accounts ALTER COLUMN registration_ip SET DEFAULT '';

CREATE INDEX IF NOT EXISTS luma_google_accounts_email_idx ON luma_google_accounts(email);
CREATE INDEX IF NOT EXISTS luma_google_accounts_profile_idx ON luma_google_accounts(profile_id);
CREATE UNIQUE INDEX IF NOT EXISTS luma_google_accounts_one_account_per_profile_idx ON luma_google_accounts(profile_id) WHERE profile_id IS NOT NULL;

-- A Google login owns a small household of independent Luma libraries.
-- Migrate each existing linked library into the roster without changing its ID.
CREATE TABLE IF NOT EXISTS luma_google_household_members (
    profile_id uuid PRIMARY KEY REFERENCES listening_profiles(id) ON DELETE CASCADE,
    google_sub text NOT NULL REFERENCES luma_google_accounts(google_sub) ON DELETE CASCADE,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS luma_google_household_members_account_idx ON luma_google_household_members(google_sub, created_at);

INSERT INTO luma_google_household_members (google_sub, profile_id)
SELECT google_sub, profile_id FROM luma_google_accounts WHERE profile_id IS NOT NULL
ON CONFLICT (profile_id) DO NOTHING;

CREATE TABLE IF NOT EXISTS luma_google_sessions (
    token_hash text PRIMARY KEY,
    google_sub text NOT NULL REFERENCES luma_google_accounts(google_sub) ON DELETE CASCADE,
    expires_at timestamptz NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS luma_google_sessions_expiry_idx ON luma_google_sessions(expires_at);

-- Short-lived playback snapshots for Listen Together. The host capability is
-- stored as a one-way hash and never appears in the invite URL or guest reads.
CREATE TABLE IF NOT EXISTS luma_listening_rooms (
    room_code text PRIMARY KEY CHECK (char_length(room_code) BETWEEN 16 AND 64),
    host_token_hash text NOT NULL,
    track_id text NOT NULL,
    track jsonb NOT NULL,
    position_ms bigint NOT NULL DEFAULT 0 CHECK (position_ms >= 0),
    is_playing boolean NOT NULL DEFAULT false,
    updated_at timestamptz NOT NULL DEFAULT now(),
    expires_at timestamptz NOT NULL
);

CREATE INDEX IF NOT EXISTS luma_listening_rooms_expiry_idx ON luma_listening_rooms(expires_at);

CREATE TABLE IF NOT EXISTS luma_listening_room_participants (
    room_code text NOT NULL REFERENCES luma_listening_rooms(room_code) ON DELETE CASCADE,
    participant_id text NOT NULL CHECK (char_length(participant_id) BETWEEN 16 AND 64),
    display_name text NOT NULL CHECK (char_length(display_name) BETWEEN 1 AND 40),
    is_host boolean NOT NULL DEFAULT false,
    joined_at timestamptz NOT NULL DEFAULT now(),
    last_seen timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (room_code, participant_id)
);

CREATE INDEX IF NOT EXISTS luma_listening_room_participants_seen_idx
    ON luma_listening_room_participants(room_code, last_seen DESC);

CREATE TABLE IF NOT EXISTS luma_listening_room_track_requests (
    request_id uuid PRIMARY KEY,
    room_code text NOT NULL REFERENCES luma_listening_rooms(room_code) ON DELETE CASCADE,
    requester_id text NOT NULL CHECK (char_length(requester_id) BETWEEN 16 AND 64),
    requester_name text NOT NULL CHECK (char_length(requester_name) BETWEEN 1 AND 40),
    track jsonb NOT NULL,
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'queued', 'played', 'rejected')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS luma_listening_room_track_requests_idx
    ON luma_listening_room_track_requests(room_code, status, created_at DESC);

-- Reports are private to the Luma operators. Screenshots are size-limited by
-- the API and stored separately from listener profile payloads.
CREATE TABLE IF NOT EXISTS luma_user_reports (
    id uuid PRIMARY KEY,
    category text NOT NULL CHECK (category IN ('bug', 'suggestion', 'preference')),
    title text NOT NULL CHECK (char_length(title) BETWEEN 8 AND 100),
    description text NOT NULL CHECK (char_length(description) BETWEEN 20 AND 2400),
    page_path text NOT NULL DEFAULT '/',
    submitter_profile_id uuid REFERENCES listening_profiles(id) ON DELETE SET NULL,
    submitter_name text NOT NULL DEFAULT 'Listener',
    screenshot_mime text,
    screenshot_data bytea,
    status text NOT NULL DEFAULT 'new' CHECK (status IN ('new', 'reviewing', 'accepted', 'duplicate', 'rejected', 'resolved')),
    admin_note text NOT NULL DEFAULT '' CHECK (char_length(admin_note) <= 500),
    claimed_by text,
    claimed_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK ((screenshot_data IS NULL) = (screenshot_mime IS NULL)),
    CHECK (screenshot_data IS NULL OR octet_length(screenshot_data) <= 286720)
);

ALTER TABLE luma_user_reports ADD COLUMN IF NOT EXISTS claimed_by text;
ALTER TABLE luma_user_reports ADD COLUMN IF NOT EXISTS claimed_at timestamptz;
ALTER TABLE luma_user_reports ADD COLUMN IF NOT EXISTS resolved_by text NOT NULL DEFAULT '';

CREATE INDEX IF NOT EXISTS luma_user_reports_status_created_idx ON luma_user_reports(status, created_at DESC);
CREATE INDEX IF NOT EXISTS luma_user_reports_claimed_by_idx ON luma_user_reports(claimed_by) WHERE claimed_by IS NOT NULL;

-- Public, private-to-the-reporter activity feed. Maintainer notes and emails
-- never enter this table; it only records safe state-change metadata.
CREATE TABLE IF NOT EXISTS luma_user_report_events (
    id uuid PRIMARY KEY,
    report_id uuid NOT NULL REFERENCES luma_user_reports(id) ON DELETE CASCADE,
    submitter_profile_id uuid NOT NULL REFERENCES listening_profiles(id) ON DELETE CASCADE,
    event_type text NOT NULL CHECK (event_type IN ('claimed', 'released', 'status_changed', 'updated')),
    status text NOT NULL CHECK (status IN ('new', 'reviewing', 'accepted', 'duplicate', 'rejected', 'resolved')),
    created_at timestamptz NOT NULL DEFAULT now(),
    read_at timestamptz
);

CREATE INDEX IF NOT EXISTS luma_user_report_events_profile_created_idx
    ON luma_user_report_events(submitter_profile_id, created_at DESC);
CREATE INDEX IF NOT EXISTS luma_user_report_events_unread_idx
    ON luma_user_report_events(submitter_profile_id, created_at DESC) WHERE read_at IS NULL;

CREATE TABLE IF NOT EXISTS luma_tracks (
    video_id text PRIMARY KEY,
    title text NOT NULL DEFAULT 'Unknown track',
    artist text NOT NULL DEFAULT '',
    album text NOT NULL DEFAULT '',
    album_id text NOT NULL DEFAULT '',
    cover_url text NOT NULL DEFAULT '',
    color text NOT NULL DEFAULT '',
    duration_label text NOT NULL DEFAULT '',
    reason text NOT NULL DEFAULT '',
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS luma_profile_settings (
    profile_id text PRIMARY KEY REFERENCES luma_profiles(profile_id) ON DELETE CASCADE,
    display_name text NOT NULL DEFAULT 'Luma listener',
    accent text NOT NULL DEFAULT '',
    volume integer NOT NULL DEFAULT 68 CHECK (volume BETWEEN 0 AND 100),
    dark_mode boolean NOT NULL DEFAULT true,
    notifications_read boolean NOT NULL DEFAULT false,
    public_profile_enabled boolean NOT NULL DEFAULT false,
    current_track_id text REFERENCES luma_tracks(video_id) ON DELETE SET NULL,
    history_cursor integer NOT NULL DEFAULT 0,
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS luma_system_settings (
    setting_key text PRIMARY KEY,
    setting_value jsonb NOT NULL DEFAULT '{}'::jsonb,
    updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE luma_profile_settings ADD COLUMN IF NOT EXISTS public_profile_enabled boolean NOT NULL DEFAULT false;

CREATE TABLE IF NOT EXISTS luma_likes (
    profile_id text NOT NULL REFERENCES luma_profiles(profile_id) ON DELETE CASCADE,
    video_id text NOT NULL REFERENCES luma_tracks(video_id) ON DELETE CASCADE,
    position integer NOT NULL DEFAULT 0,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (profile_id, video_id)
);

CREATE TABLE IF NOT EXISTS luma_playlists (
    playlist_id text PRIMARY KEY,
    profile_id text NOT NULL REFERENCES luma_profiles(profile_id) ON DELETE CASCADE,
    name text NOT NULL,
    created_at_ms bigint NOT NULL DEFAULT 0,
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS luma_public_playlists (
    playlist_id text PRIMARY KEY,
    profile_id text NOT NULL REFERENCES luma_profiles(profile_id) ON DELETE CASCADE,
    owner_name text NOT NULL DEFAULT 'Luma listener',
    name text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 60),
    description text NOT NULL DEFAULT '' CHECK (char_length(description) <= 180),
    cover_url text NOT NULL DEFAULT '',
    tracks jsonb NOT NULL DEFAULT '[]'::jsonb,
    published_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS luma_public_playlists_published_idx ON luma_public_playlists(published_at DESC);

CREATE TABLE IF NOT EXISTS luma_playlist_tracks (
    playlist_id text NOT NULL REFERENCES luma_playlists(playlist_id) ON DELETE CASCADE,
    video_id text NOT NULL REFERENCES luma_tracks(video_id) ON DELETE CASCADE,
    position integer NOT NULL,
    PRIMARY KEY (playlist_id, video_id)
);

-- Playlist IDs may be copied between listener profiles. Scope playlist track
-- ownership to the profile so identical IDs on different devices cannot block
-- a profile sync. Only backfill rows that have no owner: matching by playlist_id
-- alone would reassign already-owned rows when IDs are shared across profiles.
ALTER TABLE luma_playlist_tracks ADD COLUMN IF NOT EXISTS profile_id text;
UPDATE luma_playlist_tracks AS item
SET profile_id = playlist.profile_id
FROM luma_playlists AS playlist
WHERE item.playlist_id = playlist.playlist_id
  AND item.profile_id IS NULL;
ALTER TABLE luma_playlist_tracks ALTER COLUMN profile_id SET NOT NULL;
ALTER TABLE luma_playlist_tracks DROP CONSTRAINT IF EXISTS luma_playlist_tracks_playlist_id_fkey;
ALTER TABLE luma_playlist_tracks DROP CONSTRAINT IF EXISTS luma_playlist_tracks_playlist_profile_fkey;
ALTER TABLE luma_playlist_tracks DROP CONSTRAINT IF EXISTS luma_playlist_tracks_pkey;
ALTER TABLE luma_playlists DROP CONSTRAINT IF EXISTS luma_playlists_pkey;
ALTER TABLE luma_playlists ADD CONSTRAINT luma_playlists_pkey PRIMARY KEY (profile_id, playlist_id);
ALTER TABLE luma_playlist_tracks ADD CONSTRAINT luma_playlist_tracks_playlist_profile_fkey
    FOREIGN KEY (profile_id, playlist_id)
    REFERENCES luma_playlists(profile_id, playlist_id) ON DELETE CASCADE;
ALTER TABLE luma_playlist_tracks ADD CONSTRAINT luma_playlist_tracks_pkey
    PRIMARY KEY (profile_id, playlist_id, video_id);

CREATE TABLE IF NOT EXISTS luma_listening_history (
    profile_id text NOT NULL REFERENCES luma_profiles(profile_id) ON DELETE CASCADE,
    video_id text NOT NULL REFERENCES luma_tracks(video_id) ON DELETE CASCADE,
    play_count bigint NOT NULL DEFAULT 1 CHECK (play_count >= 0),
    last_played_ms bigint NOT NULL DEFAULT 0,
    PRIMARY KEY (profile_id, video_id)
);

-- Lifetime listening totals are independent of the short history list that
-- clients sync for Recently Played. A device can evict old songs from that
-- list without erasing their profile statistics.
CREATE TABLE IF NOT EXISTS luma_listening_play_counts (
    profile_id text NOT NULL REFERENCES luma_profiles(profile_id) ON DELETE CASCADE,
    video_id text NOT NULL REFERENCES luma_tracks(video_id) ON DELETE CASCADE,
    device_id text NOT NULL,
    play_count bigint NOT NULL DEFAULT 0 CHECK (play_count >= 0),
    last_played_ms bigint NOT NULL DEFAULT 0,
    PRIMARY KEY (profile_id, video_id, device_id)
);

CREATE INDEX IF NOT EXISTS luma_play_counts_profile_track_idx
    ON luma_listening_play_counts(profile_id, video_id);

-- Older installations stored millisecond timestamps in a 32-bit integer.
-- Upgrade both counters in place so syncing an existing listening history
-- cannot fail with PostgreSQL's "integer out of range" error.
ALTER TABLE luma_listening_history
    ALTER COLUMN play_count TYPE bigint USING play_count::bigint,
    ALTER COLUMN last_played_ms TYPE bigint USING last_played_ms::bigint;

CREATE TABLE IF NOT EXISTS luma_playback_history (
    profile_id text NOT NULL REFERENCES luma_profiles(profile_id) ON DELETE CASCADE,
    position integer NOT NULL,
    video_id text NOT NULL REFERENCES luma_tracks(video_id) ON DELETE CASCADE,
    PRIMARY KEY (profile_id, position)
);

CREATE TABLE IF NOT EXISTS luma_queue (
    profile_id text NOT NULL REFERENCES luma_profiles(profile_id) ON DELETE CASCADE,
    position integer NOT NULL,
    video_id text NOT NULL REFERENCES luma_tracks(video_id) ON DELETE CASCADE,
    PRIMARY KEY (profile_id, position)
);

CREATE INDEX IF NOT EXISTS luma_likes_profile_position_idx ON luma_likes(profile_id, position);
CREATE INDEX IF NOT EXISTS luma_playlists_profile_idx ON luma_playlists(profile_id);
CREATE INDEX IF NOT EXISTS luma_history_profile_last_played_idx ON luma_listening_history(profile_id, last_played_ms DESC);
CREATE INDEX IF NOT EXISTS luma_queue_profile_position_idx ON luma_queue(profile_id, position);

CREATE TABLE IF NOT EXISTS luma_founder_entitlements (
    email text PRIMARY KEY,
    tier text NOT NULL DEFAULT 'founder',
    granted_by text NOT NULL DEFAULT 'admin',
    note text NOT NULL DEFAULT '',
    active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS luma_founder_entitlements_active_idx
    ON luma_founder_entitlements(active, updated_at DESC);
