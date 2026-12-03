"use client";

import Image from "next/image";
import { useRouter } from "next/navigation";
import { useEffect, useRef, useState, type FormEvent } from "react";
import { Bug, Check, Clock3, Download, ImagePlus, LoaderCircle, MessageSquareText, Send, X } from "lucide-react";

import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { fetchGoogleSession } from "@/features/music/data/listener-profiles";
import { downloadUserReportMarkdown } from "@/features/music/lib/report-markdown";
import {
  checkReportInboxAccess,
  claimUserReport,
  getUserReport,
  listUserReports,
  releaseUserReport,
  submitUserReport,
  updateUserReport,
  type ReportCategory,
  type ReportStatus,
  type UserReport,
} from "@/features/music/data/user-reports";

type ReportCenterDialogProps = {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  onReconnectGoogle: () => Promise<void>;
  profileGoogleEmail: string;
  profileId: string;
  profileName: string;
  darkMode: boolean;
};

const SURFACE = {
  dark: "border-zinc-800 bg-zinc-950 text-zinc-100",
  light: "border-zinc-300 bg-white text-zinc-900",
};
const MUTED = {
  dark: "text-zinc-400",
  light: "text-zinc-600",
};
const FIELD = {
  dark: "border-zinc-700 bg-zinc-900 text-zinc-100 placeholder:text-zinc-500 focus:border-zinc-400",
  light: "border-zinc-300 bg-white text-zinc-900 placeholder:text-zinc-500 focus:border-zinc-500",
};
const STATUS_OPTIONS: { value: ReportStatus; label: string }[] = [
  { value: "new", label: "New" },
  { value: "reviewing", label: "Reviewing" },
  { value: "accepted", label: "Accepted" },
  { value: "duplicate", label: "Duplicate" },
  { value: "rejected", label: "Rejected" },
  { value: "resolved", label: "Resolved" },
];

async function compressScreenshot(file: File): Promise<string> {
  if (!file.type.match(/^image\/(jpeg|png|webp)$/)) throw new Error("Choose a PNG, JPG, or WebP screenshot.");
  if (file.size > 20 * 1024 * 1024) throw new Error("Choose an image smaller than 20 MB. It will be compressed before upload.");
  let bitmap: ImageBitmap;
  try {
    bitmap = await createImageBitmap(file);
  } catch {
    throw new Error("Luma could not read that image.");
  }
  if (!bitmap.width || !bitmap.height || bitmap.width * bitmap.height > 60_000_000) {
    bitmap.close();
    throw new Error("This image is too large to process. Choose one under 60 megapixels.");
  }
  const maxBytes = 280 * 1024;
  let maxEdge = 1600;
  try {
    while (maxEdge >= 640) {
      const ratio = Math.min(1, maxEdge / Math.max(bitmap.width, bitmap.height));
      const canvas = document.createElement("canvas");
      canvas.width = Math.max(1, Math.round(bitmap.width * ratio));
      canvas.height = Math.max(1, Math.round(bitmap.height * ratio));
      const context = canvas.getContext("2d", { alpha: false });
      if (!context) throw new Error("Could not prepare that screenshot.");
      context.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
      for (const quality of [0.78, 0.68, 0.58, 0.48]) {
        const blob = await new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, "image/jpeg", quality));
        if (blob && blob.size <= maxBytes) {
          return await new Promise<string>((resolve, reject) => {
            const reader = new FileReader();
            reader.onload = () => typeof reader.result === "string" ? resolve(reader.result) : reject(new Error("Could not read that screenshot."));
            reader.onerror = () => reject(new Error("Could not read that screenshot."));
            reader.readAsDataURL(blob);
          });
        }
      }
      maxEdge = Math.floor(maxEdge * 0.8);
    }
  } finally {
    bitmap.close();
  }
  throw new Error("This screenshot could not be compressed below 280 KB.");
}

function categoryLabel(category: ReportCategory) {
  return category === "bug" ? "Bug" : category === "suggestion" ? "Suggestion" : "Preference";
}

function statusLabel(status: ReportStatus) {
  return STATUS_OPTIONS.find((option) => option.value === status)?.label || status;
}

function statusDescription(status: ReportStatus) {
  switch (status) {
    case "new": return "Not reviewed yet.";
    case "reviewing": return "A maintainer is checking whether it can be reproduced.";
    case "accepted": return "Confirmed and approved for a code change.";
    case "duplicate": return "Covered by another report.";
    case "rejected": return "Reviewed and not planned for a change.";
    case "resolved": return "The change is complete and available in Luma.";
  }
}

export function ReportCenterDialog({ open, onOpenChange, onReconnectGoogle, profileGoogleEmail, profileId, profileName, darkMode }: ReportCenterDialogProps) {
  const router = useRouter();
  const theme = darkMode ? "dark" : "light";
  const contactRef = useRef<HTMLInputElement | null>(null);
  const [isAdmin, setIsAdmin] = useState(false);
  const [adminEmail, setAdminEmail] = useState("");
  const [googleSessionEmail, setGoogleSessionEmail] = useState("");
  const [activeTab, setActiveTab] = useState<"send" | "inbox">("send");
  const [category, setCategory] = useState<ReportCategory>("bug");
  const [title, setTitle] = useState("");
  const [description, setDescription] = useState("");
  const [screenshot, setScreenshot] = useState("");
  const [screenshotName, setScreenshotName] = useState("");
  const [busy, setBusy] = useState(false);
  const [compressing, setCompressing] = useState(false);
  const [error, setError] = useState("");
  const [submittedId, setSubmittedId] = useState("");
  const [reports, setReports] = useState<UserReport[]>([]);
  const [selected, setSelected] = useState<UserReport | null>(null);
  const [selectedStatus, setSelectedStatus] = useState<ReportStatus>("new");
  const [adminNote, setAdminNote] = useState("");
  const [statusFilter, setStatusFilter] = useState<ReportStatus | "all">("all");
  const canSubmitReport = title.trim().length >= 8 && description.trim().length >= 20;
  const submitReportDisabled = busy || compressing || !canSubmitReport;

  useEffect(() => {
    if (!open) return;
    let active = true;
    void checkReportInboxAccess().then((access) => {
      if (!active) return;
      setIsAdmin(access.isAdmin);
      setAdminEmail(access.adminEmail || "");
      if (!access.isAdmin) setActiveTab("send");
    }).catch(() => {
      if (active) {
        setIsAdmin(false);
        setAdminEmail("");
      }
    });
    void fetchGoogleSession().then((session) => {
      if (active) setGoogleSessionEmail(session.authenticated ? session.email || "" : "");
    }).catch(() => { if (active) setGoogleSessionEmail(""); });
    return () => { active = false; };
  }, [open]);

  const handleOpenChange = (nextOpen: boolean) => {
    if (!nextOpen) {
      setError("");
      setActiveTab("send");
    }
    onOpenChange(nextOpen);
  };

  const reconnectGoogle = async () => {
    setBusy(true);
    setError("");
    try {
      await onReconnectGoogle();
      const access = await checkReportInboxAccess();
      const session = await fetchGoogleSession().catch(() => null);
      setIsAdmin(access.isAdmin);
      setAdminEmail(access.adminEmail || "");
      setGoogleSessionEmail(session?.authenticated ? session.email || "" : "");
      if (access.isAdmin) {
        router.push("/reports");
      } else {
        setError(session?.authenticated
          ? `Google is signed in as ${session.email}, but this account does not have report inbox access on the server.`
          : "Google sign-in did not create an active session in this browser. Try reconnecting from your profile.");
      }
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : "Could not reconnect Google.");
    } finally {
      setBusy(false);
    }
  };

  const loadReports = async () => {
    setBusy(true);
    setError("");
    try {
      const result = await listUserReports();
      setReports(result.reports);
      if (selected) {
        const current = result.reports.find((report) => report.id === selected.id);
        if (current) {
          setSelected(current);
          setSelectedStatus(current.status);
          setAdminNote(current.adminNote);
        }
      } else if (result.reports.length) {
        setSelected(result.reports[0]);
        setSelectedStatus(result.reports[0].status);
        setAdminNote(result.reports[0].adminNote);
      }
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : "Could not load the report inbox.");
    } finally {
      setBusy(false);
    }
  };

  const selectReport = async (report: UserReport) => {
    setSelected(report);
    setSelectedStatus(report.status);
    setAdminNote(report.adminNote);
    try {
      const result = await getUserReport(report.id);
      setSelected(result.report);
      setSelectedStatus(result.report.status);
      setAdminNote(result.report.adminNote);
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : "Could not open this report.");
    }
  };

  const chooseScreenshot = async (file: File | undefined) => {
    if (!file) return;
    setCompressing(true);
    setError("");
    try {
      const compressed = await compressScreenshot(file);
      setScreenshot(compressed);
      setScreenshotName(file.name);
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : "Could not prepare the screenshot.");
    } finally {
      setCompressing(false);
    }
  };

  const sendReport = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (busy || compressing) return;
    setBusy(true);
    setError("");
    try {
      const result = await submitUserReport({
        category,
        title,
        description,
        pagePath: typeof window === "undefined" ? "/" : window.location.pathname,
        profileId,
        screenshot,
        contact: contactRef.current?.value || "",
      });
      setSubmittedId(result.report.id);
      setTitle("");
      setDescription("");
      setScreenshot("");
      setScreenshotName("");
      setCategory("bug");
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : "Could not send your report. Try again.");
    } finally {
      setBusy(false);
    }
  };

  const saveReview = async () => {
    if (!selected) return;
    if (!adminEmail || selected.claimedBy.toLocaleLowerCase() !== adminEmail.toLocaleLowerCase()) {
      setError("Take this report before saving a review.");
      return;
    }
    setBusy(true);
    setError("");
    try {
      const result = await updateUserReport(selected.id, selectedStatus, adminNote);
      setSelected(result.report);
      setSelectedStatus(result.report.status);
      setAdminNote(result.report.adminNote);
      setReports((existing) => existing.map((report) => report.id === result.report.id ? result.report : report));
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : "Could not save the review.");
    } finally {
      setBusy(false);
    }
  };

  const updateAssignment = async (action: "claim" | "release") => {
    if (!selected) return;
    setBusy(true);
    setError("");
    try {
      const result = action === "claim"
        ? await claimUserReport(selected.id)
        : await releaseUserReport(selected.id);
      setSelected(result.report);
      setSelectedStatus(result.report.status);
      setAdminNote(result.report.adminNote);
      setReports((existing) => existing.map((report) => report.id === result.report.id ? result.report : report));
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : "Could not update who is handling this report.");
      try {
        const latest = await getUserReport(selected.id);
        setSelected(latest.report);
        setSelectedStatus(latest.report.status);
        setAdminNote(latest.report.adminNote);
        setReports((existing) => existing.map((report) => report.id === latest.report.id ? latest.report : report));
      } catch {
        // Keep the assignment conflict visible if the refresh also fails.
      }
    } finally {
      setBusy(false);
    }
  };

  const reviewOwnedByCurrentAdmin = Boolean(
    selected && adminEmail && selected.claimedBy.toLocaleLowerCase() === adminEmail.toLocaleLowerCase(),
  );
  const filteredReports = statusFilter === "all" ? reports : reports.filter((report) => report.status === statusFilter);

  return (
    <Dialog open={open} onOpenChange={handleOpenChange}>
      <DialogContent className={`flex max-h-[calc(100dvh-1rem)] w-[calc(100%-1rem)] max-w-3xl flex-col gap-0 overflow-hidden rounded-md border p-0 shadow-none sm:max-h-[min(90dvh,780px)] sm:w-[calc(100%-1.5rem)] sm:max-w-3xl ${SURFACE[theme]}`}>
        <DialogHeader className={`shrink-0 border-b px-5 py-4 pr-12 text-left ${darkMode ? "border-zinc-800" : "border-zinc-200"}`}>
          <div className="flex items-center gap-2">
            {activeTab === "inbox" ? <MessageSquareText size={17} className={MUTED[theme]} /> : <Bug size={17} className={MUTED[theme]} />}
            <DialogTitle className="text-base tracking-tight">{activeTab === "inbox" ? "Report inbox" : "Send feedback"}</DialogTitle>
          </div>
          <DialogDescription className={`text-xs leading-relaxed ${MUTED[theme]}`}>
            {activeTab === "inbox" ? "Review reports before deciding whether they need a code change." : `Tell us what happened or what would make Luma better. Reporting as ${profileName || "Listener"}. Reports are reviewed before any changes are made.`}
          </DialogDescription>
        </DialogHeader>

        {!isAdmin && (profileGoogleEmail || googleSessionEmail) && <div className={`flex flex-wrap items-center justify-between gap-3 border-b px-5 py-3 ${darkMode ? "border-zinc-800 bg-zinc-900/40" : "border-zinc-200 bg-zinc-50"}`}>
          <div className="min-w-0">
            <strong className="block text-xs">Report inbox unavailable</strong>
            <span className={`mt-1 block text-[11px] ${MUTED[theme]}`}>
              {googleSessionEmail
                ? `Signed in as ${googleSessionEmail}, but the server has not granted inbox access to this account.`
                : `The profile remembers ${profileGoogleEmail}, but this browser has no active Google session.`}
            </span>
          </div>
          <button type="button" disabled={busy} onClick={() => void reconnectGoogle()} className={`min-h-8 shrink-0 rounded-[4px] border px-2.5 text-xs font-medium disabled:opacity-50 ${darkMode ? "border-zinc-700 hover:bg-zinc-800" : "border-zinc-300 hover:bg-white"}`}>
            {busy ? "Checking…" : googleSessionEmail ? "Switch or reconnect" : "Reconnect Google"}
          </button>
        </div>}

        <div className="min-h-0 flex-1 overflow-y-auto overscroll-contain px-4 py-4 sm:px-5 sm:py-5">
          {activeTab === "send" && (submittedId ? <div className="mx-auto grid max-w-md gap-4 py-8 text-center">
            <span className={`mx-auto grid size-11 place-items-center rounded-full border ${darkMode ? "border-zinc-700 bg-zinc-900" : "border-zinc-300 bg-zinc-100"}`}><Check size={20} /></span>
            <div><h3 className="text-sm font-semibold">Report received</h3><p className={`mt-2 text-xs leading-relaxed ${MUTED[theme]}`}>It is in the review inbox. Someone will verify the details and screenshot before deciding what to do.</p></div>
            <code className={`mx-auto max-w-full break-all rounded border px-3 py-2 font-mono text-[10px] ${darkMode ? "border-zinc-800 text-zinc-500" : "border-zinc-200 text-zinc-600"}`}>Reference {submittedId}</code>
            <button type="button" onClick={() => setSubmittedId("")} className={`mx-auto rounded-[4px] border px-3 py-2 text-xs ${darkMode ? "border-zinc-700 hover:bg-zinc-900" : "border-zinc-300 hover:bg-zinc-50"}`}>Send another report</button>
          </div> : <form id="report-form" onSubmit={(event) => void sendReport(event)} className="mx-auto grid max-w-2xl gap-4 pb-1">
            <div className="grid gap-1.5">
              <label htmlFor="report-category" className="text-xs font-medium">What is this about?</label>
              <select id="report-category" value={category} onChange={(event) => setCategory(event.target.value as ReportCategory)} className={`h-10 rounded-[4px] border px-3 text-sm outline-none focus-visible:ring-2 focus-visible:ring-zinc-500 ${FIELD[theme]}`}>
                <option value="bug">A bug or something broken</option>
                <option value="suggestion">An idea or improvement</option>
                <option value="preference">A design or usability preference</option>
              </select>
            </div>
            <div className="grid gap-1.5">
              <label htmlFor="report-title" className="text-xs font-medium">Short title</label>
              <input id="report-title" required minLength={8} maxLength={100} value={title} onChange={(event) => setTitle(event.target.value)} placeholder="For example: Album cover is stretched" className={`h-10 rounded-[4px] border px-3 text-sm outline-none focus-visible:ring-2 focus-visible:ring-zinc-500 ${FIELD[theme]}`} />
              <span className={`text-right font-mono text-[10px] ${MUTED[theme]}`}>{title.length}/100</span>
            </div>
            <div className="grid gap-1.5">
              <label htmlFor="report-description" className="text-xs font-medium">What happened?</label>
              <textarea id="report-description" required minLength={20} maxLength={2400} value={description} onChange={(event) => setDescription(event.target.value)} rows={5} placeholder="What did you do, what did you expect, and what happened instead? Include the song, album, or screen if it helps." className={`min-h-28 max-h-56 resize-y rounded-[4px] border px-3 py-2 text-sm leading-relaxed outline-none focus-visible:ring-2 focus-visible:ring-zinc-500 ${FIELD[theme]}`} />
              <span className={`text-right font-mono text-[10px] ${MUTED[theme]}`}>{description.length}/2,400</span>
            </div>
            <div className={`rounded-[4px] border p-3 ${darkMode ? "border-zinc-800" : "border-zinc-200"}`}>
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div><strong className="block text-xs font-medium">Screenshot <span className={`font-normal ${MUTED[theme]}`}>optional</span></strong><span className={`mt-1 block text-[11px] ${MUTED[theme]}`}>PNG, JPG, or WebP. Compressed to at most 280 KB.</span></div>
                <label className={`inline-flex min-h-9 cursor-pointer items-center gap-2 rounded-[4px] border px-3 text-xs font-medium transition-colors ${darkMode ? "border-zinc-700 hover:bg-zinc-900" : "border-zinc-300 hover:bg-zinc-50"}`}>
                  {compressing ? <LoaderCircle size={14} className="animate-spin" /> : <ImagePlus size={14} />}
                  {compressing ? "Preparing…" : screenshot ? "Replace image" : "Add image"}
                  <input type="file" accept="image/png,image/jpeg,image/webp" className="sr-only" disabled={compressing || busy} onChange={(event) => { void chooseScreenshot(event.target.files?.[0]); event.currentTarget.value = ""; }} />
                </label>
              </div>
              {screenshot && <div className={`mt-3 flex items-center gap-3 rounded-[4px] border p-2 ${darkMode ? "border-zinc-800 bg-zinc-900/50" : "border-zinc-200 bg-zinc-50"}`}>
                <Image src={screenshot} alt="Screenshot attached to report" width={112} height={72} unoptimized className="h-[52px] w-[82px] rounded-[3px] border border-zinc-700 object-cover" />
                <span className={`min-w-0 flex-1 truncate text-xs ${MUTED[theme]}`}>{screenshotName}</span>
                <button type="button" onClick={() => { setScreenshot(""); setScreenshotName(""); }} className={`grid size-8 shrink-0 place-items-center rounded-[4px] ${darkMode ? "text-zinc-400 hover:bg-zinc-800 hover:text-white" : "text-zinc-600 hover:bg-zinc-200"}`} aria-label="Remove screenshot"><X size={15} /></button>
              </div>}
            </div>
            <div className={`grid gap-1 rounded-[4px] border p-3 text-[11px] leading-relaxed ${darkMode ? "border-zinc-800 bg-zinc-900/40 text-zinc-400" : "border-zinc-200 bg-zinc-50 text-zinc-600"}`}>
              <strong className={`text-xs ${darkMode ? "text-zinc-200" : "text-zinc-800"}`}>A useful report includes</strong>
              <span>• The steps that led to it, what you expected, and what actually happened.</span>
              <span>• A screenshot of Luma if the issue is visual. Please do not include passwords or private information.</span>
            </div>
            <label aria-hidden="true" className="absolute -left-[10000px] top-auto h-px w-px overflow-hidden"><span>Leave this field empty</span><input ref={contactRef} tabIndex={-1} autoComplete="off" /></label>
            <div className={`flex items-start gap-2 text-[11px] leading-relaxed ${MUTED[theme]}`}><Clock3 size={14} className="mt-0.5 shrink-0" /><span>The current Luma screen is included automatically. Reports are private to Luma maintainers and reviewed before action.</span></div>
            {error && <p role="alert" className="rounded-[4px] border border-red-900/70 bg-red-950/30 px-3 py-2 text-xs text-red-300">{error}</p>}
          </form>)}

          {activeTab === "inbox" && <div className="grid gap-4">
            <section className={`rounded-[4px] border px-3 py-3 ${darkMode ? "border-zinc-800 bg-zinc-900/40" : "border-zinc-200 bg-zinc-50"}`} aria-label="How to review a report">
              <p className="text-xs font-semibold">A simple review flow</p>
              <p className={`mt-1 text-[11px] leading-relaxed ${MUTED[theme]}`}><strong className={darkMode ? "text-zinc-200" : "text-zinc-800"}>Take report</strong> to reserve it → <strong className={darkMode ? "text-zinc-200" : "text-zinc-800"}>Accepted</strong> when you confirm it needs a change → make the fix → <strong className={darkMode ? "text-zinc-200" : "text-zinc-800"}>Resolved</strong> when it is available. Use Duplicate or Rejected when appropriate.</p>
            </section>
            <div className="grid gap-4 lg:grid-cols-[minmax(0,0.85fr)_minmax(0,1.15fr)]">
              <section className={`min-h-48 overflow-hidden rounded-[4px] border ${darkMode ? "border-zinc-800" : "border-zinc-200"}`} aria-label="User reports">
                <div className={`flex items-center justify-between border-b px-3 py-2 ${darkMode ? "border-zinc-800" : "border-zinc-200"}`}><strong className="text-xs">Reports <span className={`ml-1 font-mono text-[10px] ${MUTED[theme]}`}>{filteredReports.length}{statusFilter !== "all" ? ` / ${reports.length}` : ""}</span></strong><button type="button" disabled={busy} onClick={() => void loadReports()} className={`text-[11px] ${MUTED[theme]} hover:text-current`}>Refresh</button></div>
                <div className={`flex flex-wrap gap-1.5 border-b p-2 ${darkMode ? "border-zinc-800" : "border-zinc-200"}`} aria-label="Filter reports by status">
                  {[{ value: "all" as const, label: "All", count: reports.length }, ...STATUS_OPTIONS.map((option) => ({ ...option, count: reports.filter((report) => report.status === option.value).length }))].map((option) => <button key={option.value} type="button" aria-pressed={statusFilter === option.value} onClick={() => setStatusFilter(option.value)} className={`rounded-[3px] border px-2 py-1 text-[10px] transition-colors ${statusFilter === option.value ? (darkMode ? "border-zinc-600 bg-zinc-800 text-white" : "border-zinc-400 bg-white text-zinc-950") : (darkMode ? "border-transparent text-zinc-400 hover:bg-zinc-900 hover:text-zinc-200" : "border-transparent text-zinc-600 hover:bg-white hover:text-zinc-950")}`}>{option.label}<span className="ml-1 font-mono opacity-70">{option.count}</span></button>)}
                </div>
                {busy && reports.length === 0 ? <div className={`p-4 text-xs ${MUTED[theme]}`}>Loading reports…</div> : filteredReports.length === 0 ? <div className={`grid min-h-32 place-items-center p-4 text-center text-xs ${MUTED[theme]}`}>{reports.length === 0 ? "No reports yet." : "No reports in this status."}</div> : <div className="max-h-[50dvh] overflow-y-auto">
                  {filteredReports.map((report) => <button key={report.id} type="button" onClick={() => void selectReport(report)} aria-current={selected?.id === report.id ? "true" : undefined} className={`grid w-full gap-1 border-b px-3 py-3 text-left transition-colors last:border-b-0 ${selected?.id === report.id ? (darkMode ? "bg-zinc-900" : "bg-zinc-100") : darkMode ? "border-zinc-900 hover:bg-zinc-900/60" : "border-zinc-100 hover:bg-zinc-50"}`}>
                    <span className="flex items-center justify-between gap-2"><strong className="min-w-0 break-words text-xs">{report.title}</strong><span className={`shrink-0 font-mono text-[9px] uppercase ${MUTED[theme]}`}>{statusLabel(report.status)}</span></span>
                    <span className={`flex flex-wrap gap-x-2 text-[10px] ${MUTED[theme]}`}><span>{categoryLabel(report.category)}</span><span>·</span><span>{report.submitterName}</span><span>·</span><time>{new Date(report.createdAt).toLocaleDateString()}</time>{report.claimedBy && <><span>·</span><span>{report.claimedBy === adminEmail ? "Taken by you" : `Taken by ${report.claimedBy}`}</span></>}</span>
                  </button>)}
                </div>}
              </section>
              <section className={`min-h-48 rounded-[4px] border p-4 ${darkMode ? "border-zinc-800" : "border-zinc-200"}`} aria-label="Report details">
                {selected ? <div className="grid gap-3">
                  <div className="flex flex-wrap items-start justify-between gap-3"><div className="min-w-0 flex-1"><p className={`font-mono text-[10px] uppercase ${MUTED[theme]}`}>{categoryLabel(selected.category)} · {selected.submitterName}</p><h3 className="mt-1 break-words text-sm font-semibold">{selected.title}</h3></div><div className="flex items-center gap-2"><span className={`shrink-0 rounded-[3px] border px-2 py-1 font-mono text-[9px] uppercase ${darkMode ? "border-zinc-700 text-zinc-400" : "border-zinc-300 text-zinc-600"}`}>{statusLabel(selected.status)}</span><button type="button" onClick={() => downloadUserReportMarkdown(selected)} className={`inline-flex min-h-8 items-center gap-1.5 rounded-[4px] border px-2.5 text-[11px] font-medium ${darkMode ? "border-zinc-700 text-zinc-300 hover:bg-zinc-900" : "border-zinc-300 text-zinc-700 hover:bg-zinc-50"}`} title="Download this report as Markdown to share with Codex"><Download size={13} />Download .md</button></div></div>
                  <p className={`-mt-2 text-[10px] ${MUTED[theme]}`}>{statusDescription(selected.status)}</p>
                  <p className={`text-[11px] ${MUTED[theme]}`}>Page <code className="font-mono">{selected.pagePath}</code> · {new Date(selected.createdAt).toLocaleString()}</p>
                  <div className={`flex flex-wrap items-center justify-between gap-2 rounded-[4px] border px-3 py-2 ${darkMode ? "border-zinc-800 bg-zinc-900/50" : "border-zinc-200 bg-zinc-50"}`}>
                    <div className="min-w-0 flex-1"><p className={`text-[11px] ${MUTED[theme]}`}>{selected.claimedBy ? <>Being handled by <strong className={darkMode ? "text-zinc-200" : "text-zinc-800"}>{selected.claimedBy.toLocaleLowerCase() === adminEmail.toLocaleLowerCase() ? "you" : selected.claimedBy}</strong></> : "Nobody is handling this report yet."}</p>{selected.claimedAt && <p className={`mt-0.5 text-[10px] ${MUTED[theme]}`}>Taken {new Date(selected.claimedAt).toLocaleString()}</p>}</div>
                    {!selected.claimedBy ? <button type="button" onClick={() => void updateAssignment("claim")} disabled={busy} className={`inline-flex min-h-8 shrink-0 items-center gap-1.5 rounded-[4px] border px-2.5 text-xs font-semibold disabled:opacity-50 ${darkMode ? "border-zinc-600 hover:bg-zinc-800" : "border-zinc-300 hover:bg-white"}`}>{busy ? <LoaderCircle size={13} className="animate-spin" /> : <Check size={13} />}Take report</button>
                      : reviewOwnedByCurrentAdmin ? <button type="button" onClick={() => void updateAssignment("release")} disabled={busy} className={`inline-flex min-h-8 shrink-0 items-center gap-1.5 rounded-[4px] border px-2.5 text-xs disabled:opacity-50 ${darkMode ? "border-zinc-700 text-zinc-300 hover:bg-zinc-800" : "border-zinc-300 text-zinc-700 hover:bg-white"}`}>{busy ? <LoaderCircle size={13} className="animate-spin" /> : <X size={13} />}Release</button>
                      : <span className={`shrink-0 text-[10px] ${MUTED[theme]}`}>Another maintainer has taken it</span>}
                  </div>
                  <div className={`rounded-[4px] border p-3 ${darkMode ? "border-zinc-800 bg-zinc-900/30" : "border-zinc-200 bg-zinc-50"}`}><p className={`mb-1 text-[10px] font-semibold uppercase tracking-wide ${MUTED[theme]}`}>User report</p><p className={`whitespace-pre-wrap break-words text-xs leading-relaxed ${darkMode ? "text-zinc-300" : "text-zinc-700"}`}>{selected.description}</p></div>
                  {selected.screenshot && <a href={selected.screenshot} target="_blank" rel="noreferrer" className={`block overflow-hidden rounded-[4px] border ${darkMode ? "border-zinc-800" : "border-zinc-200"}`}><Image src={selected.screenshot} alt={`Screenshot for ${selected.title}`} width={1000} height={640} unoptimized className="max-h-64 w-full object-contain" /></a>}
                  <div className={`grid gap-2 border-t pt-3 ${darkMode ? "border-zinc-800" : "border-zinc-200"}`}>
                    <label htmlFor="report-status" className="text-[11px] font-medium">Progress</label>
                    <select id="report-status" disabled={!reviewOwnedByCurrentAdmin || busy} value={selectedStatus} onChange={(event) => setSelectedStatus(event.target.value as ReportStatus)} className={`h-9 rounded-[4px] border px-2 text-xs outline-none focus-visible:ring-2 focus-visible:ring-zinc-500 disabled:cursor-not-allowed disabled:opacity-50 ${FIELD[theme]}`}>{STATUS_OPTIONS.map((option) => <option key={option.value} value={option.value}>{option.label}</option>)}</select>
                    <p className={`-mt-1 text-[10px] ${MUTED[theme]}`}>{statusDescription(selectedStatus)}</p>
                    <label htmlFor="report-note" className="mt-1 text-[11px] font-medium">Private note <span className={`font-normal ${MUTED[theme]}`}>(maintainers only)</span></label>
                    <textarea id="report-note" disabled={!reviewOwnedByCurrentAdmin || busy} value={adminNote} onChange={(event) => setAdminNote(event.target.value)} maxLength={500} rows={2} placeholder="Add context for the team, or explain why it is a duplicate or rejected." className={`resize-y rounded-[4px] border px-2 py-2 text-xs outline-none focus-visible:ring-2 focus-visible:ring-zinc-500 disabled:cursor-not-allowed disabled:opacity-50 ${FIELD[theme]}`} />
                    <div className="flex flex-wrap items-center justify-between gap-2"><p className={`text-[10px] ${MUTED[theme]}`}>{!reviewOwnedByCurrentAdmin ? "Take this report to change its progress or private note." : "The person who sent it cannot see this note."}</p><button type="button" onClick={() => void saveReview()} disabled={!reviewOwnedByCurrentAdmin || busy} className={`inline-flex min-h-8 items-center gap-2 rounded-[4px] border px-3 text-xs font-semibold disabled:cursor-not-allowed disabled:opacity-50 ${darkMode ? "border-zinc-700 hover:bg-zinc-900" : "border-zinc-300 hover:bg-zinc-50"}`}>{busy ? <LoaderCircle size={13} className="animate-spin" /> : <Check size={13} />}Save progress</button></div>
                  </div>
                  <p className={`text-[10px] ${MUTED[theme]}`}>Download the <strong>.md</strong> file to share the report with Codex. The screenshot stays in Luma and is not added to the Markdown file.</p>
                </div> : <div className={`grid min-h-40 place-items-center text-center text-xs ${MUTED[theme]}`}>Choose a report to see its details and review actions.</div>}
              </section>
              {error && <p role="alert" className="rounded-[4px] border border-red-900/70 bg-red-950/30 px-3 py-2 text-xs text-red-300 lg:col-span-2">{error}</p>}
            </div>
          </div>}
        </div>
        {activeTab === "send" && !submittedId && <div className={`report-center-footer z-10 flex shrink-0 justify-end gap-2 border-t px-4 py-3 pb-[calc(.75rem+env(safe-area-inset-bottom))] sm:px-5 ${darkMode ? "border-zinc-800 bg-zinc-950" : "border-zinc-200 bg-white"}`}>
          <button type="button" onClick={() => onOpenChange(false)} className={`min-h-10 flex-1 rounded-[4px] border px-4 text-xs font-medium transition-colors sm:flex-none ${darkMode ? "border-zinc-700 text-zinc-200 hover:bg-zinc-900" : "border-zinc-300 text-zinc-700 hover:bg-zinc-50"}`}>Cancel</button>
          <button
            type="submit"
            form="report-form"
            disabled={submitReportDisabled}
            title={submitReportDisabled && !busy && !compressing ? "Add a title with at least 8 characters and a description with at least 20 characters." : undefined}
            className={`inline-flex min-h-10 flex-1 items-center justify-center gap-2 rounded-[4px] border px-4 text-xs font-semibold transition-colors disabled:cursor-not-allowed disabled:opacity-100 sm:flex-none ${darkMode ? "border-zinc-200 bg-zinc-100 text-zinc-950 hover:bg-white disabled:border-zinc-700 disabled:bg-zinc-800 disabled:text-zinc-300" : "border-zinc-800 bg-zinc-900 text-white hover:bg-black disabled:border-zinc-300 disabled:bg-zinc-200 disabled:text-zinc-600"}`}
            style={{
              color: submitReportDisabled ? (darkMode ? "#d4d4d8" : "#52525b") : (darkMode ? "#09090b" : "#ffffff"),
              backgroundColor: submitReportDisabled ? (darkMode ? "#27272a" : "#e4e4e7") : (darkMode ? "#f4f4f5" : "#18181b"),
              borderColor: submitReportDisabled ? (darkMode ? "#52525b" : "#d4d4d8") : (darkMode ? "#e4e4e7" : "#27272a"),
            }}
          >
            {busy ? <LoaderCircle size={14} className="animate-spin" /> : <Send size={14} />}
            {busy ? "Sending…" : "Send report"}
          </button>
        </div>}
      </DialogContent>
    </Dialog>
  );
}
