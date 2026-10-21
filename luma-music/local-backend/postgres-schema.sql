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
    registration_ip text NOT NULL CHECK (registration_ip <> ''),
    profile_id uuid REFERENCES listening_profiles(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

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
    current_track_id text REFERENCES luma_tracks(video_id) ON DELETE SET NULL,
    history_cursor integer NOT NULL DEFAULT 0,
    updated_at timestamptz NOT NULL DEFAULT now()
);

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

CREATE TABLE IF NOT EXISTS luma_listening_history (
    profile_id text NOT NULL REFERENCES luma_profiles(profile_id) ON DELETE CASCADE,
    video_id text NOT NULL REFERENCES luma_tracks(video_id) ON DELETE CASCADE,
    play_count integer NOT NULL DEFAULT 1 CHECK (play_count >= 0),
    last_played_ms bigint NOT NULL DEFAULT 0,
    PRIMARY KEY (profile_id, video_id)
);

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
