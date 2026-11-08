"use client";

import { useState, type FormEvent } from "react";
import Image from "next/image";
import { Check, ChevronRight, Pencil, Plus, Trash2, X } from "lucide-react";
import type { ListenerProfile } from "@/features/music/lib/listener-identity";
import { isProfileAvatarToken, profileAvatarEmoji } from "@/components/luma/profile-avatar";

type ProfileSelectionScreenProps = {
  profiles: ListenerProfile[];
  notice?: string;
  onSelect: (profileId: string) => void;
  onCreate: (name: string) => Promise<void> | void;
  onRename: (profileId: string, name: string) => Promise<void> | void;
  onDelete: (profileId: string) => Promise<void> | void;
  googleAvailable?: boolean;
  onGoogleContinue?: () => Promise<void> | void;
};

export function ProfileSelectionScreen({ profiles, notice, onSelect, onCreate, onRename, onDelete, googleAvailable, onGoogleContinue }: ProfileSelectionScreenProps) {
  const [adding, setAdding] = useState(false);
  const [managing, setManaging] = useState(false);
  const [name, setName] = useState("");
  const [editingProfileId, setEditingProfileId] = useState<string | null>(null);
  const [editingName, setEditingName] = useState("");
  const [deletingProfileId, setDeletingProfileId] = useState<string | null>(null);
  const [actionError, setActionError] = useState("");
  const [busy, setBusy] = useState(false);

  const submitProfile = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const cleanName = name.trim();
    if (!cleanName || profiles.length >= 7 || busy) return;
    setBusy(true);
    try {
      await onCreate(cleanName);
      setName("");
      setAdding(false);
      setActionError("");
    } catch (error) {
      setActionError(error instanceof Error ? error.message : "Luma could not add this profile.");
    } finally {
      setBusy(false);
    }
  };

  const submitRename = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const cleanName = editingName.trim();
    if (!editingProfileId || !cleanName || busy) return;
    setBusy(true);
    try {
      await onRename(editingProfileId, cleanName);
      setEditingProfileId(null);
      setEditingName("");
    } finally {
      setBusy(false);
    }
  };

  const confirmDelete = async (profileId: string) => {
    if (profiles.length <= 1 || busy) return;
    setBusy(true);
    setActionError("");
    try {
      await onDelete(profileId);
      setDeletingProfileId(null);
    } catch (error) {
      setActionError(error instanceof Error ? error.message : "Luma could not delete this profile.");
    } finally {
      setBusy(false);
    }
  };

  return (
    <main className="luma-profile-screen fixed inset-0 z-40 flex min-h-dvh flex-col items-center justify-center overflow-y-auto px-6 py-10 text-zinc-100" data-profile-selection>
      <div className="luma-profile-picker w-full">
        <header className="luma-profile-header">
          <div className="luma-profile-wordmark"><span className="luma-profile-mark" aria-hidden="true"><i /><i /><i /></span><span>LUMA</span></div>
          <span className="luma-profile-header-note">A personal listening space</span>
        </header>

        <section className="luma-profile-main" aria-labelledby="profile-picker-title">
          <p className="luma-profile-kicker">Your library, your sound</p>
          <h1 id="profile-picker-title">Who&apos;s listening?</h1>
          <p className="luma-profile-intro">Everyone keeps their own music, favorites, and listening history.</p>

          <div className="luma-profile-choices" role="list" aria-label="Available profiles">
            {profiles.map((profile) => (
              <article className="luma-profile-choice" key={profile.id} role="listitem">
                {(() => {
                  const mascot = profileAvatarEmoji(profile.avatarDataUrl);
                  return (
                <button className="luma-profile-select" type="button" disabled={managing} onClick={() => onSelect(profile.id)} aria-label={`Continue as ${profile.name}`}>
                  <span className="luma-profile-avatar" style={{ borderColor: profile.profileAccent || "#606B78", backgroundColor: `${profile.profileAccent || "#606B78"}22` }}>
                    {mascot ? <span aria-hidden="true">{mascot}</span> : profile.avatarDataUrl && !isProfileAvatarToken(profile.avatarDataUrl)
                      ? <Image src={profile.avatarDataUrl} alt="" width={112} height={112} unoptimized />
                      : <span aria-hidden="true">{profile.name.trim().slice(0, 2).toUpperCase() || "LU"}</span>}
                  </span>
                  <span className="luma-profile-name">{profile.name}</span>
                  <span className="luma-profile-continue">Listen as <ChevronRight size={14} /></span>
                </button>
                  );
                })()}
                {managing && (
                  <>
                    <div className="luma-profile-actions">
                      <button className="luma-profile-rename" type="button" onClick={() => { setEditingProfileId(profile.id); setEditingName(profile.name); setDeletingProfileId(null); }}>
                        <Pencil size={13} /> Rename
                      </button>
                      <button className="luma-profile-delete" type="button" disabled={profiles.length <= 1 || busy} onClick={() => { setDeletingProfileId(profile.id); setEditingProfileId(null); setActionError(""); }}>
                        <Trash2 size={13} /> Delete
                      </button>
                    </div>
                    {deletingProfileId === profile.id && (
                      <div className="luma-profile-delete-confirm" role="group" aria-label={`Confirm deleting ${profile.name}`}>
                        <p>Delete {profile.name} and their shared likes, playlists, and history?</p>
                        <button type="button" disabled={busy} onClick={() => void confirmDelete(profile.id)}>{busy ? "Deleting…" : "Delete profile"}</button>
                        <button type="button" disabled={busy} onClick={() => setDeletingProfileId(null)}>Cancel</button>
                      </div>
                    )}
                  </>
                )}
              </article>
            ))}

            {profiles.length < 7 && (
              <article className="luma-profile-choice luma-profile-add" role="listitem">
                <button className="luma-profile-select" type="button" onClick={() => { setAdding(true); setManaging(false); }} aria-label="Add listener profile">
                  <span className="luma-profile-avatar luma-profile-add-avatar"><Plus size={24} strokeWidth={1.5} /></span>
                  <span className="luma-profile-name">Add listener</span>
                  <span className="luma-profile-continue">Create a profile</span>
                </button>
              </article>
            )}
          </div>
          {profiles.length >= 7 && <p className="luma-profile-notice">Seven profiles are registered on this device. Choose a profile, connect Google in its settings, then add more from the profile manager.</p>}

          {adding && (
            <form className="luma-profile-form" onSubmit={(event) => void submitProfile(event)}>
              <div><label htmlFor="new-listener-name">New listener</label><input id="new-listener-name" autoFocus maxLength={60} value={name} onChange={(event) => setName(event.target.value)} placeholder="Name" /></div>
              <button type="submit" disabled={!name.trim() || busy}>{busy ? "Saving…" : "Add profile"}</button>
              <button className="luma-profile-cancel" type="button" onClick={() => { setAdding(false); setName(""); }} aria-label="Cancel"><X size={16} /></button>
            </form>
          )}

          {googleAvailable && onGoogleContinue && <button className="luma-google-continue" type="button" disabled={busy} onClick={() => {
            setBusy(true);
            setActionError("");
            void Promise.resolve(onGoogleContinue()).catch((error: unknown) => setActionError(error instanceof Error ? error.message : "Google could not connect this listener.")).finally(() => setBusy(false));
          }}>{busy ? "Connecting…" : "Continue with Google"}</button>}

          {editingProfileId && (
            <form className="luma-profile-form" onSubmit={(event) => void submitRename(event)}>
              <div><label htmlFor="rename-listener">Profile name</label><input id="rename-listener" autoFocus maxLength={60} value={editingName} onChange={(event) => setEditingName(event.target.value)} /></div>
              <button type="submit" disabled={!editingName.trim() || busy}><Check size={15} /> Save name</button>
              <button className="luma-profile-cancel" type="button" onClick={() => setEditingProfileId(null)} aria-label="Cancel rename"><X size={16} /></button>
            </form>
          )}

          <div className="luma-profile-manage-row">
            <button className="luma-profile-manage" type="button" onClick={() => { setManaging((value) => !value); setEditingProfileId(null); }} disabled={!profiles.length}>
              {managing ? "Done" : "Manage profiles"}
            </button>
            <span>{profiles.length} {profiles.length === 1 ? "listener" : "listeners"}</span>
          </div>
          {notice && <p className="luma-profile-notice" role="status">{notice}</p>}
          {actionError && <p className="luma-profile-action-error" role="alert">{actionError}</p>}
        </section>

        <footer className="luma-profile-footer"><span>Every profile has its own library.</span><span>Choose a listener to continue</span></footer>
      </div>
    </main>
  );
}
