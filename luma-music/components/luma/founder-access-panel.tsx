"use client";

import { useEffect, useRef, useState } from "react";
import { z } from "zod";

const endpoint = "/api/luma/admin/entitlements";
const grantsSchema = z.object({ emails: z.array(z.string()) });
const entitlementSchema = z.object({ email: z.string(), founder: z.boolean() });
const errorSchema = z.object({ error: z.string() });
const buttonClass = "min-h-11 w-fit rounded-md border border-zinc-700 px-4 text-sm font-medium hover:bg-zinc-800 disabled:cursor-not-allowed disabled:opacity-50";

async function readResponse(response: Response): Promise<unknown> {
  const data: unknown = await response.json().catch(() => null);
  if (!response.ok) {
    const message = errorSchema.safeParse(data);
    throw new Error(message.success ? message.data.error : "Founder access is temporarily unavailable.");
  }
  return data;
}

export function FounderAccessPanel() {
  const [grants, setGrants] = useState<string[] | null>(null);
  const [email, setEmail] = useState("");
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [refresh, setRefresh] = useState(0);
  const [loadError, setLoadError] = useState("");
  const [saveError, setSaveError] = useState("");
  const [notice, setNotice] = useState("");
  const emailInput = useRef<HTMLInputElement>(null);

  useEffect(() => {
    const controller = new AbortController();
    void fetch(endpoint, { cache: "no-store", signal: controller.signal })
      .then(readResponse)
      .then((data) => {
        if (!controller.signal.aborted) setGrants(grantsSchema.parse(data).emails);
      })
      .catch(() => {
        if (!controller.signal.aborted) setLoadError("Couldn't load Founder access. Check that you are signed in as the owner and try again.");
      })
      .finally(() => {
        if (!controller.signal.aborted) setLoading(false);
      });
    return () => controller.abort();
  }, [refresh]);

  async function updateAccess(targetEmail: string, active: boolean) {
    if (saving || !grants || !targetEmail.trim()) return;
    setSaving(true);
    setSaveError("");
    setNotice("");
    try {
      const response = await fetch(endpoint, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email: targetEmail.trim(), active }),
      });
      const result = entitlementSchema.parse(await readResponse(response));
      setGrants((current) => {
        const next = (current ?? []).filter((entry) => entry !== result.email);
        return result.founder ? [...next, result.email].sort() : next;
      });
      setNotice(result.founder ? `Founder access granted to ${result.email}.` : `Founder access revoked for ${result.email}.`);
      if (active) setEmail("");
      else emailInput.current?.focus();
    } catch (error) {
      setSaveError(error instanceof Error && !(error instanceof z.ZodError) ? error.message : "Couldn't update Founder access.");
    } finally {
      setSaving(false);
    }
  }

  return (
    <section className="mx-auto mt-5 grid w-full max-w-3xl min-w-0 gap-5 rounded-lg border border-zinc-800 bg-zinc-900/40 p-4 sm:p-6" aria-labelledby="founder-access-title">
      <header>
        <h2 id="founder-access-title" className="text-xl font-semibold tracking-tight sm:text-2xl">Founder access</h2>
        <p className="mt-1.5 text-sm text-zinc-400">Unlock Founder features on the web for a listener’s Google account.</p>
      </header>

      <form className="grid items-end gap-3 sm:grid-cols-[minmax(0,1fr)_auto]" onSubmit={(event) => { event.preventDefault(); void updateAccess(email, true); }}>
        <label className="grid min-w-0 gap-1.5 text-sm text-zinc-300">
          Google account email
          <input ref={emailInput} type="email" autoComplete="off" required maxLength={254} value={email} onChange={(event) => setEmail(event.target.value)} placeholder="name@example.com" className="min-h-11 min-w-0 rounded-md border border-zinc-700 bg-zinc-950 px-3 text-base text-zinc-100 placeholder:text-zinc-500" />
        </label>
        <button type="submit" disabled={saving || loading || !grants || !email.trim()} className={`${buttonClass} border-zinc-100 bg-zinc-100 font-semibold text-zinc-950 hover:bg-white`}>
          Grant access
        </button>
      </form>
      {saveError && <p role="alert" className="break-words text-sm text-red-300">{saveError}</p>}
      {notice && <p role="status" className="break-words text-sm text-zinc-200">{notice}</p>}

      <div className="grid gap-2 border-t border-zinc-800 pt-4">
        <h3 className="text-sm font-semibold">Active grants</h3>
        {loading ? <p role="status" className="text-sm text-zinc-400">Loading accounts…</p> : loadError ? (
          <div className="grid gap-2">
            <p role="alert" className="text-sm text-zinc-400">{loadError}</p>
            <button type="button" className={buttonClass} onClick={() => { setLoading(true); setLoadError(""); setRefresh((value) => value + 1); }}>Try again</button>
          </div>
        ) : grants?.length ? (
          <ul className="divide-y divide-zinc-800">
            {grants.map((address) => (
              <li key={address} className="flex flex-wrap items-center justify-between gap-2 py-2">
                <span className="min-w-0 break-all text-sm">{address}</span>
                <button type="button" className={buttonClass} disabled={saving} aria-label={`Revoke access for ${address}`} onClick={() => void updateAccess(address, false)}>Revoke</button>
              </li>
            ))}
          </ul>
        ) : <p className="text-sm text-zinc-400">No accounts have been granted access yet.</p>}
      </div>
    </section>
  );
}
