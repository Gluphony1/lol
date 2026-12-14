"use client";

import Image from "next/image";
import Link from "next/link";
import { z } from "zod";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { ArrowLeft, Bell, Check, Download, LoaderCircle, RefreshCw, Search, ShieldCheck, Trash2, UserPlus, UserRound, X } from "lucide-react";

import { fetchGoogleSession } from "@/features/music/data/listener-profiles";
import { ListenerAvatar } from "@/components/luma/listener-avatar";
import { FounderAccessPanel } from "@/components/luma/founder-access-panel";
import {
  checkReportInboxAccess,
  assignUserReport,
  claimUserReport,
  getUserReport,
  listReportAccessMembers,
  listReportAssignees,
  listUserReports,
  removeReportAccessMember,
  releaseUserReport,
  ReportRequestError,
  resolveUserReport,
  setReportAccessMember,
  updateUserReport,
  type ReportAccessMember,
  type ReportAccessRole,
  type ReportCategory,
  type ReportStatus,
  type UserReport,
} from "@/features/music/data/user-reports";
import { downloadUserReportMarkdown } from "@/features/music/lib/report-markdown";

const STATUS_OPTIONS: { value: ReportStatus; label: string }[] = [
  { value: "new", label: "New" },
  { value: "reviewing", label: "Reviewing" },
  { value: "accepted", label: "Accepted" },
  { value: "resolved", label: "Resolved" },
  { value: "duplicate", label: "Duplicate" },
  { value: "rejected", label: "Rejected" },
];

type AccessState = "checking" | "allowed" | "denied" | "unavailable";
type StatusFilter = "all" | ReportStatus;
type DeskView = "tickets" | "team" | "founder";

function roleLabel(role: ReportAccessRole) {
  return role === "owner" ? "Owner" : role === "admin" ? "Admin" : "Ticket manager";
}

function roleTone(role: ReportAccessRole) {
  return role === "owner"
    ? "border-violet-400/30 bg-violet-400/10 text-violet-200"
    : role === "admin"
      ? "border-sky-400/30 bg-sky-400/10 text-sky-200"
      : "border-zinc-600 bg-zinc-800 text-zinc-300";
}

function categoryLabel(category: ReportCategory) {
  return category === "bug" ? "Bug" : category === "suggestion" ? "Suggestion" : "Preference";
}

function statusLabel(status: ReportStatus) {
  return STATUS_OPTIONS.find((option) => option.value === status)?.label || status;
}

function statusTone(status: ReportStatus) {
  switch (status) {
    case "new": return "border-sky-400/30 bg-sky-400/10 text-sky-200";
    case "reviewing": return "border-amber-300/30 bg-amber-300/10 text-amber-200";
    case "accepted": return "border-emerald-400/30 bg-emerald-400/10 text-emerald-200";
    case "resolved": return "border-[#568C75]/40 bg-[#568C75]/15 text-[#a8d2b8]";
    case "duplicate": return "border-zinc-600 bg-zinc-700/50 text-zinc-300";
    case "rejected": return "border-rose-400/30 bg-rose-400/10 text-rose-200";
  }
}

function statusDotTone(status: ReportStatus) {
  switch (status) {
    case "new": return "bg-sky-300";
    case "reviewing": return "bg-amber-300";
    case "accepted": return "bg-emerald-300";
    case "resolved": return "bg-[#79ae8e]";
    case "duplicate": return "bg-zinc-400";
    case "rejected": return "bg-rose-300";
  }
}

function statusHelp(status: ReportStatus) {
  switch (status) {
    case "new": return "Waiting for a maintainer to review it.";
    case "reviewing": return "A maintainer has taken the ticket and is investigating.";
    case "accepted": return "Confirmed and ready for a code change.";
    case "resolved": return "The fix is complete and available in Luma.";
    case "duplicate": return "The same issue is already tracked elsewhere.";
    case "rejected": return "Reviewed and not planned for a change.";
  }
}

function formatDate(value: string) {
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? "Unknown date" : date.toLocaleString();
}

const presenceSchema = z.object({
  users: z.array(z.object({ name: z.string(), lastSeen: z.number() })),
  googleAccounts: z.number(),
  googleBrowserSessions: z.number().default(0),
  localListeners: z.number(),
  anonymousBrowsers: z.number(),
  browserSessions: z.number(),
});

function ActiveVisitors() {
  const [data, setData] = useState<z.infer<typeof presenceSchema> | null>(null);
  const [failed, setFailed] = useState(false);
  useEffect(() => {
    let active = true;
    const refresh = async () => {
      try {
        const response = await fetch("/api/luma/presence", { cache: "no-store" });
        if (!response.ok) throw new Error("Presence unavailable");
        const result = presenceSchema.parse(await response.json());
        if (active) { setData(result); setFailed(false); }
      } catch { if (active) setFailed(true); }
    };
    void refresh();
    const timer = window.setInterval(() => void refresh(), 30_000);
    return () => { active = false; window.clearInterval(timer); };
  }, []);
  return <details className="mt-6 rounded-md border border-zinc-800 bg-zinc-900/40 p-4">
    <summary className="cursor-pointer text-sm font-semibold">
      Website activity{data && !failed ? ` · ${data.browserSessions} ${data.browserSessions === 1 ? "session" : "sessions"}` : ""}
    </summary>
    <p className="mt-1 text-xs text-zinc-400">Tabs seen in the last 5 minutes, including those in the background. Browser restrictions can delay signals; multiple tabs may belong to one person.</p>
    {failed ? <p role="status" className="mt-3 text-sm text-zinc-400">Activity information is unavailable.</p> : !data ? <p className="mt-3 text-sm text-zinc-400">Loading activity…</p> : <>
      <p className="mt-3 text-sm">
        <strong>{data.googleAccounts}</strong> unique Google accounts · <strong>{data.googleBrowserSessions}</strong> signed-in browser sessions · <strong>{data.localListeners}</strong> local listeners ·{" "}
        <strong>{data.anonymousBrowsers}</strong> unidentified browser sessions · <strong>{data.browserSessions}</strong> total browser sessions
      </p>
      <p className="mt-1 text-xs text-zinc-400">The same Google account on several tabs or devices counts once as an account and once per active browser tab as a session.</p>
      {data.users.length > 0 && <ul className="mt-3 grid gap-2 sm:grid-cols-2 lg:grid-cols-3">{data.users.map((user, index) => <li key={`${user.name}-${index}`} className="min-w-0 rounded border border-zinc-800 px-3 py-2 text-sm"><span className="break-words">{user.name}</span><span className="ml-2 text-xs text-zinc-400">Last active {new Date(user.lastSeen).toLocaleTimeString()}</span></li>)}</ul>}
    </>}
  </details>;
}

export function ReportDesk() {
  const [access, setAccess] = useState<AccessState>("checking");
  const [adminEmail, setAdminEmail] = useState("");
  const [actorRole, setActorRole] = useState<ReportAccessRole | null>(null);
  const [signedInEmail, setSignedInEmail] = useState("");
  const [canManageAccess, setCanManageAccess] = useState(false);
  const [canManageMaintenance, setCanManageMaintenance] = useState(false);
  const [deskView, setDeskView] = useState<DeskView>("tickets");
  const [teamMembers, setTeamMembers] = useState<ReportAccessMember[]>([]);
  const [assigneeOptions, setAssigneeOptions] = useState<ReportAccessMember[]>([]);
  const [assignmentDraft, setAssignmentDraft] = useState("");
  const [teamRoleEdits, setTeamRoleEdits] = useState<Record<string, Exclude<ReportAccessRole, "owner">>>({});
  const [teamEmail, setTeamEmail] = useState("");
  const [teamRole, setTeamRole] = useState<Exclude<ReportAccessRole, "owner">>("ticket_manager");
  const [teamBusy, setTeamBusy] = useState(false);
  const [teamLoaded, setTeamLoaded] = useState(false);
  const [reports, setReports] = useState<UserReport[]>([]);
  const [selected, setSelected] = useState<UserReport | null>(null);
  const [selectedStatus, setSelectedStatus] = useState<ReportStatus>("new");
  const [privateNote, setPrivateNote] = useState("");
  const [statusFilter, setStatusFilter] = useState<StatusFilter>("all");
  const [mobilePanel, setMobilePanel] = useState<"list" | "detail">("list");
  const [search, setSearch] = useState("");
  const [busy, setBusy] = useState(false);
  const [loadingDetail, setLoadingDetail] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const [incomingReports, setIncomingReports] = useState<UserReport[]>([]);
  const [browserPermission, setBrowserPermission] = useState<NotificationPermission | "unsupported">("unsupported");
  const [browserAlertsEnabled, setBrowserAlertsEnabled] = useState(false);
  const selectedIdRef = useRef("");
  const detailRequestRef = useRef(0);
  const seenReportIdsRef = useRef<Set<string>>(new Set());
  const firstReportSnapshotRef = useRef(false);
  const pollInFlightRef = useRef(false);

  const recordReportSnapshot = useCallback((incoming: UserReport[]) => {
    const known = seenReportIdsRef.current;
    const fresh = firstReportSnapshotRef.current ? incoming.filter((report) => !known.has(report.id)) : [];
    incoming.forEach((report) => known.add(report.id));
    firstReportSnapshotRef.current = true;
    if (!fresh.length) return;

    setIncomingReports((current) => [...fresh.filter((report) => !current.some((item) => item.id === report.id)), ...current].slice(0, 10));
    const newest = fresh[0];
    if (
      typeof window !== "undefined"
      && document.visibilityState === "hidden"
      && window.localStorage.getItem("luma-report-desk-browser-alerts") === "enabled"
      && "Notification" in window
      && Notification.permission === "granted"
    ) {
      try {
        const notification = new Notification(fresh.length === 1 ? "New Luma ticket" : `${fresh.length} new Luma tickets`, {
          body: newest.title,
          tag: `luma-ticket-${newest.id}`,
        });
        notification.onclick = () => {
          window.focus();
          notification.close();
        };
      } catch {
        // The in-page alert remains available if the browser suppresses system notifications.
      }
    }
  }, []);

  const applyReport = (report: UserReport, successMessage = "") => {
    setReports((current) => current.map((item) => item.id === report.id ? report : item));
    if (selectedIdRef.current !== report.id) return;
    detailRequestRef.current += 1;
    setLoadingDetail(false);
    setSelected(report);
    setSelectedStatus(report.status);
    setAssignmentDraft(report.claimedBy || "");
    setPrivateNote(report.adminNote);
    setError("");
    setNotice(successMessage);
  };

  const openReport = async (report: UserReport, conflictMessage = "") => {
    const request = ++detailRequestRef.current;
    const isCurrent = () => selectedIdRef.current === report.id && request === detailRequestRef.current;
    selectedIdRef.current = report.id;
    setMobilePanel("detail");
    setSelected(report);
    setSelectedStatus(report.status);
    setAssignmentDraft(report.claimedBy || "");
    setPrivateNote(report.adminNote);
    setLoadingDetail(true);
    setError("");
    setNotice("");
    try {
      const result = await getUserReport(report.id);
      if (isCurrent()) {
        setSelected(result.report);
        setSelectedStatus(result.report.status);
        setAssignmentDraft(result.report.claimedBy || "");
        setPrivateNote(result.report.adminNote);
        setReports((current) => current.map((item) => item.id === report.id ? result.report : item));
        if (conflictMessage) setError(conflictMessage);
      }
    } catch (reason) {
      if (isCurrent()) setError(reason instanceof Error ? reason.message : "Could not open this ticket.");
    } finally {
      if (isCurrent()) setLoadingDetail(false);
    }
  };

  const loadReports = useCallback(async () => {
    setBusy(true);
    setError("");
    try {
      const result = await listUserReports();
      recordReportSnapshot(result.reports);
      setReports(result.reports);
      const requestedTicketId = typeof window === "undefined" ? "" : new URLSearchParams(window.location.search).get("ticket") || "";
      const next = result.reports.find((item) => item.id === selectedIdRef.current)
        || result.reports.find((item) => item.id === requestedTicketId)
        || result.reports[0];
      if (!next) {
        selectedIdRef.current = "";
        setSelected(null);
        setSelectedStatus("new");
        setPrivateNote("");
      } else {
        await openReport(next);
      }
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : "Could not load the ticket inbox.");
    } finally {
      setBusy(false);
    }
  }, [recordReportSnapshot]);

  const pollNewTickets = useCallback(async () => {
    if (pollInFlightRef.current) return;
    pollInFlightRef.current = true;
    try {
      const result = await listUserReports();
      recordReportSnapshot(result.reports);
      setReports(result.reports);
    } catch {
      // Keep the current ticket list visible if a background refresh fails.
    } finally {
      pollInFlightRef.current = false;
    }
  }, [recordReportSnapshot]);

  const loadTeamMembers = useCallback(async () => {
    setTeamBusy(true);
    setError("");
    try {
      const result = await listReportAccessMembers();
      setTeamMembers(result.members);
      setTeamLoaded(true);
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : "Could not load team access.");
    } finally {
      setTeamBusy(false);
    }
  }, []);

  useEffect(() => {
    let active = true;
    const verifyAccess = async () => {
      try {
        const [inbox, session] = await Promise.all([checkReportInboxAccess(), fetchGoogleSession()]);
        if (!active) return;
        const email = session.authenticated ? session.email || "" : "";
        setSignedInEmail(email);
        if (!inbox.canManageReports || !inbox.adminEmail) {
          setAccess("denied");
          return;
        }
        setAdminEmail(inbox.adminEmail);
        setActorRole(inbox.role);
        setCanManageAccess(inbox.canManageAccess);
        setCanManageMaintenance(inbox.canManageMaintenance);
        setAccess("allowed");
      } catch {
        if (active) setAccess("unavailable");
      }
    };
    void verifyAccess();
    return () => { active = false; };
  }, []);

  useEffect(() => {
    if (access !== "allowed") return;
    let active = true;
    queueMicrotask(() => { if (active) void loadReports(); });
    return () => { active = false; };
  }, [access, loadReports]);

  useEffect(() => {
    if (access !== "allowed") return;
    let active = true;
    void listReportAssignees().then((result) => {
      if (active) setAssigneeOptions(result.members);
    }).catch(() => {
      if (active) setAssigneeOptions([]);
    });
    return () => { active = false; };
  }, [access]);

  useEffect(() => {
    if (access !== "allowed" || !canManageAccess || deskView !== "team" || teamLoaded) return;
    let active = true;
    queueMicrotask(() => { if (active) void loadTeamMembers(); });
    return () => { active = false; };
  }, [access, canManageAccess, deskView, teamLoaded, loadTeamMembers]);

  useEffect(() => {
    if (typeof window === "undefined") return;
    let active = true;
    if (!("Notification" in window)) {
      queueMicrotask(() => { if (active) setBrowserPermission("unsupported"); });
      return () => { active = false; };
    }
    const permission = Notification.permission;
    const alertsEnabled = permission === "granted" && window.localStorage.getItem("luma-report-desk-browser-alerts") === "enabled";
    queueMicrotask(() => {
      if (!active) return;
      setBrowserPermission(permission);
      setBrowserAlertsEnabled(alertsEnabled);
    });
    return () => { active = false; };
  }, []);

  useEffect(() => {
    if (access !== "allowed") return;
    const interval = window.setInterval(() => void pollNewTickets(), 20_000);
    const refreshOnFocus = () => { if (document.visibilityState === "visible") void pollNewTickets(); };
    window.addEventListener("focus", refreshOnFocus);
    document.addEventListener("visibilitychange", refreshOnFocus);
    return () => {
      window.clearInterval(interval);
      window.removeEventListener("focus", refreshOnFocus);
      document.removeEventListener("visibilitychange", refreshOnFocus);
    };
  }, [access, pollNewTickets]);

  const filteredReports = useMemo(() => {
    const term = search.trim().toLocaleLowerCase();
    return reports.filter((report) => {
      const matchesStatus = statusFilter === "all" || report.status === statusFilter;
      const matchesSearch = !term || `${report.title} ${report.description} ${report.submitterName} ${report.claimedBy}`.toLocaleLowerCase().includes(term);
      return matchesStatus && matchesSearch;
    });
  }, [reports, search, statusFilter]);

  const counts = useMemo(() => ({
    all: reports.length,
    ...Object.fromEntries(STATUS_OPTIONS.map(({ value }) => [value, reports.filter((report) => report.status === value).length])),
  }), [reports]) as Record<StatusFilter, number>;

  const ownsSelected = Boolean(selected && selected.claimedBy.toLocaleLowerCase() === adminEmail.toLocaleLowerCase());

  const assignReport = async () => {
    if (!selected || busy || loadingDetail || (actorRole !== "owner" && actorRole !== "admin")) return;
    setBusy(true);
    setError("");
    setNotice("");
    try {
      const result = await assignUserReport(selected.id, assignmentDraft, selected.claimedBy || "");
      applyReport(result.report, assignmentDraft ? `Ticket assigned to ${assignmentDraft}.` : "Ticket returned to the unassigned queue.");
    } catch (reason) {
      if (selectedIdRef.current !== selected.id) return;
      if (reason instanceof ReportRequestError && reason.status === 409) await openReport(selected, reason.message);
      else setError(reason instanceof Error ? reason.message : "Could not assign this ticket.");
    } finally {
      setBusy(false);
    }
  };

  const takeReport = async () => {
    if (!selected) return;
    setBusy(true);
    setError("");
    setNotice("");
    try {
      const result = await claimUserReport(selected.id);
      applyReport(result.report, "Ticket taken. You can now update its progress.");
    } catch (reason) {
      if (selectedIdRef.current !== selected.id) return;
      if (reason instanceof ReportRequestError && reason.status === 409) await openReport(selected, reason.message);
      else setError(reason instanceof Error ? reason.message : "Could not take this ticket.");
    } finally {
      setBusy(false);
    }
  };

  const releaseReport = async () => {
    if (!selected) return;
    setBusy(true);
    setError("");
    setNotice("");
    try {
      const result = await releaseUserReport(selected.id);
      applyReport(result.report, "Ticket released to the team.");
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : "Could not release this ticket.");
    } finally {
      setBusy(false);
    }
  };

  const saveProgress = async () => {
    if (!selected || !ownsSelected) return;
    setBusy(true);
    setError("");
    setNotice("");
    try {
      const result = await updateUserReport(selected.id, selectedStatus, privateNote);
      applyReport(result.report, "Ticket progress saved.");
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : "Could not save ticket progress.");
    } finally {
      setBusy(false);
    }
  };

  const markResolved = async () => {
    if (!selected || !ownsSelected) return;
    setBusy(true);
    setError("");
    setNotice("");
    try {
      const result = await resolveUserReport(selected.id, privateNote);
      applyReport(result.report, "Ticket marked resolved.");
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : "Could not resolve this ticket.");
    } finally {
      setBusy(false);
    }
  };

  const saveTeamMember = async () => {
    const email = teamEmail.trim().toLocaleLowerCase();
    if (!canManageAccess || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
      setError("Enter a valid Google account email.");
      return;
    }
    setTeamBusy(true);
    setError("");
    setNotice("");
    try {
      const result = await setReportAccessMember(email, teamRole);
      setTeamMembers(result.members);
      setTeamRoleEdits((current) => { const next = { ...current }; delete next[email]; return next; });
      setTeamEmail("");
      setTeamLoaded(true);
      setNotice(`${email} can now access ${teamRole === "admin" ? "tickets and maintenance" : "tickets"}.`);
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : "Could not update team access.");
    } finally {
      setTeamBusy(false);
    }
  };

  const revokeTeamMember = async (member: ReportAccessMember) => {
    if (!canManageAccess || member.role === "owner") return;
    setTeamBusy(true);
    setError("");
    setNotice("");
    try {
      const result = await removeReportAccessMember(member.email);
      setTeamMembers(result.members);
      setTeamRoleEdits((current) => { const next = { ...current }; delete next[member.email]; return next; });
      setNotice(`Access removed for ${member.email}.`);
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : "Could not remove team access.");
    } finally {
      setTeamBusy(false);
    }
  };

  const saveMemberRole = async (member: ReportAccessMember) => {
    if (!canManageAccess || member.role === "owner") return;
    const role = teamRoleEdits[member.email] || (member.role as Exclude<ReportAccessRole, "owner">);
    if (role === member.role) return;
    setTeamBusy(true);
    setError("");
    setNotice("");
    try {
      const result = await setReportAccessMember(member.email, role);
      setTeamMembers(result.members);
      setTeamRoleEdits((current) => { const next = { ...current }; delete next[member.email]; return next; });
      setNotice(`${member.email} is now a ${roleLabel(role)}.`);
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : "Could not update this role.");
    } finally {
      setTeamBusy(false);
    }
  };

  const filters: { value: StatusFilter; label: string }[] = [
    { value: "all", label: "All" },
    ...STATUS_OPTIONS.map(({ value, label }) => ({ value, label })),
  ];

  const toggleBrowserAlerts = async () => {
    if (browserAlertsEnabled) {
      window.localStorage.setItem("luma-report-desk-browser-alerts", "disabled");
      setBrowserAlertsEnabled(false);
      setNotice("Browser alerts turned off on this device.");
      return;
    }
    if (!("Notification" in window)) {
      setBrowserPermission("unsupported");
      setNotice("This browser does not support desktop notifications.");
      return;
    }
    if (!window.isSecureContext) {
      window.localStorage.setItem("luma-report-desk-browser-alerts", "disabled");
      setNotice("Browser notifications require HTTPS or localhost. In-page alerts still work here.");
      return;
    }
    try {
      const permission = Notification.permission === "default" ? await Notification.requestPermission() : Notification.permission;
      setBrowserPermission(permission);
      if (permission === "granted") {
        window.localStorage.setItem("luma-report-desk-browser-alerts", "enabled");
        setBrowserAlertsEnabled(true);
        setNotice("Browser alerts are on. New tickets are checked while the report desk is open.");
      } else {
        window.localStorage.setItem("luma-report-desk-browser-alerts", "disabled");
        setNotice(permission === "denied" ? "Notifications are blocked in your browser settings." : "Browser alerts were not enabled.");
      }
    } catch {
      setNotice("Could not enable browser notifications. Check this site's browser permissions.");
    }
  };

  const latestIncomingReport = incomingReports[0];

  return <main className="report-desk-root min-h-dvh bg-zinc-950 text-zinc-100">
    <div className="mx-auto w-full max-w-[1600px] px-4 pb-12 pt-4 sm:px-6 sm:pt-6 lg:px-8">
      <header className="report-desk-header mb-6 border-b border-zinc-800 pb-5">
        <Link href="/?view=browse" className="mb-5 inline-flex min-h-9 items-center gap-2 rounded-[4px] border border-zinc-800 px-3 text-xs font-medium text-zinc-300 transition-colors hover:bg-zinc-900 hover:text-white focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-zinc-400">
          <ArrowLeft size={14} /> Back to Browse
        </Link>
        <div className="flex flex-wrap items-end justify-between gap-4">
          <div>
            <h1 className="font-sans text-3xl font-semibold leading-tight tracking-tight sm:text-4xl">Manage tickets</h1>
          </div>
          {access === "allowed" && <div className="flex flex-wrap items-center gap-3 text-xs text-zinc-400">
            <button type="button" onClick={() => void toggleBrowserAlerts()} disabled={browserPermission === "unsupported" || browserPermission === "denied" && !browserAlertsEnabled} aria-pressed={browserAlertsEnabled} className={`inline-flex min-h-9 items-center gap-2 rounded-md border px-3 transition-colors disabled:cursor-not-allowed disabled:opacity-50 ${browserAlertsEnabled ? "border-[#568C75]/50 bg-[#568C75]/15 text-[#b6dfc4] hover:bg-[#568C75]/20" : "border-zinc-700 bg-zinc-900/70 text-zinc-300 hover:border-zinc-600 hover:bg-zinc-800"}`} title={browserPermission === "denied" ? "Allow notifications in your browser settings" : "Get notified about new tickets while the report desk is open"}><Bell size={14} />{browserAlertsEnabled ? "Alerts on" : browserPermission === "denied" ? "Alerts blocked" : "Enable alerts"}</button>
            <div className="flex min-w-0 items-center gap-2"><ShieldCheck size={15} className="shrink-0 text-zinc-400" /><span className="min-w-0 break-all">{roleLabel(canManageAccess ? "owner" : canManageMaintenance ? "admin" : "ticket_manager")} · <strong className="font-medium text-zinc-200">{adminEmail}</strong></span></div>
          </div>}
        </div>
      </header>

      {access === "allowed" && <nav aria-label="Report desk sections" className="mb-5 flex flex-wrap items-center gap-2 border-b border-zinc-800 pb-3">
        <button type="button" aria-current={deskView === "tickets" ? "page" : undefined} onClick={() => setDeskView("tickets")} className={`inline-flex min-h-9 items-center gap-2 rounded-md border px-3 text-xs font-medium transition-colors ${deskView === "tickets" ? "border-zinc-600 bg-zinc-800 text-white" : "border-transparent text-zinc-400 hover:border-zinc-800 hover:bg-zinc-900 hover:text-zinc-100"}`}>
          Tickets<span className="font-mono text-[10px] tabular-nums text-zinc-400">{reports.length}</span>
        </button>
        {canManageAccess && <button type="button" aria-current={deskView === "team" ? "page" : undefined} onClick={() => setDeskView("team")} className={`inline-flex min-h-9 items-center gap-2 rounded-md border px-3 text-xs font-medium transition-colors ${deskView === "team" ? "border-zinc-600 bg-zinc-800 text-white" : "border-transparent text-zinc-400 hover:border-zinc-800 hover:bg-zinc-900 hover:text-zinc-100"}`}>
          Team access<span className="font-mono text-[10px] tabular-nums text-zinc-400">{teamMembers.length || "—"}</span>
        </button>}
        {canManageAccess && <button type="button" aria-current={deskView === "founder" ? "page" : undefined} onClick={() => setDeskView("founder")} className={`inline-flex min-h-9 items-center gap-2 rounded-md border px-3 text-xs font-medium transition-colors ${deskView === "founder" ? "border-zinc-600 bg-zinc-800 text-white" : "border-transparent text-zinc-400 hover:border-zinc-800 hover:bg-zinc-900 hover:text-zinc-100"}`}>
          Founder access
        </button>}
      </nav>}

      {access === "checking" && <div className="flex min-h-52 items-center justify-center gap-2 text-sm text-zinc-400"><LoaderCircle size={16} className="animate-spin" />Checking maintainer access…</div>}
      {access === "unavailable" && <section className="mx-auto max-w-xl rounded-md border border-zinc-800 p-6"><h2 className="text-base font-semibold">Ticket service unavailable</h2><p className="mt-2 text-sm text-zinc-400">Luma could not verify access right now. Check that the website and backend are running, then try again.</p><button type="button" onClick={() => window.location.reload()} className="mt-4 min-h-9 rounded-[4px] border border-zinc-700 px-3 text-xs font-medium hover:bg-zinc-900">Try again</button></section>}
      {access === "denied" && <section className="mx-auto max-w-xl rounded-md border border-zinc-800 p-6"><h2 className="text-base font-semibold">This page is for report maintainers</h2><p className="mt-2 text-sm leading-relaxed text-zinc-400">{signedInEmail ? `The Google account ${signedInEmail} does not have permission to manage Luma tickets.` : "Sign in to Luma with an authorized Google account, then open this page again."}</p></section>}

      {access === "allowed" && <>
        <div className={deskView === "tickets" ? "grid gap-5" : "hidden"}>
        {latestIncomingReport && <div role="status" aria-live="polite" className="report-ticket-alert mb-4 flex flex-wrap items-center justify-between gap-3 rounded-md border border-sky-400/25 bg-sky-400/[0.08] px-4 py-3 text-sm">
          <div className="flex min-w-0 items-start gap-3"><span className="mt-0.5 grid size-8 shrink-0 place-items-center rounded-md bg-sky-400/15 text-sky-200"><Bell size={15} /></span><div className="min-w-0"><strong className="block text-sky-100">{incomingReports.length === 1 ? "New ticket received" : `${incomingReports.length} new tickets received`}</strong><span className="mt-0.5 block break-words text-xs text-sky-100/70">{latestIncomingReport.title}</span></div></div>
          <div className="flex shrink-0 items-center gap-2"><button type="button" onClick={() => { void openReport(latestIncomingReport); setIncomingReports((items) => items.filter((item) => item.id !== latestIncomingReport.id)); }} className="min-h-8 rounded border border-sky-300/30 px-2.5 text-xs font-medium text-sky-100 transition-colors hover:bg-sky-300/10">Review ticket</button><button type="button" aria-label="Dismiss new ticket notification" onClick={() => setIncomingReports([])} className="grid size-8 place-items-center rounded text-sky-100/70 hover:bg-sky-300/10 hover:text-white"><X size={14} /></button></div>
        </div>}

        <div className="report-desk-workspace">
          <nav aria-label="Filter tickets by status" className={`report-desk-filter ${mobilePanel === "detail" ? "is-mobile-hidden" : ""}`}>
            <h2>Status</h2>
            <div className="report-desk-filter-options">
              {filters.map((filter) => (
                <button key={filter.value} type="button" aria-pressed={statusFilter === filter.value} onClick={() => setStatusFilter(filter.value)}>
                  {filter.value !== "all" && <span className={`size-1.5 shrink-0 rounded-full ${statusDotTone(filter.value)}`} aria-hidden="true" />}
                  <span>{filter.label}</span>
                  <span className="report-desk-filter-count">{counts[filter.value]}</span>
                </button>
              ))}
            </div>
          </nav>
          <section className={(mobilePanel === "list" ? "block" : "hidden") + " report-desk-list min-w-0 overflow-hidden rounded-md border border-zinc-800 bg-zinc-900/40 lg:block"} aria-label="Ticket list">
            <div className="flex items-center justify-between gap-3 border-b border-zinc-800/90 px-4 py-3"><div><h2 className="text-sm font-semibold">Tickets</h2><p className="mt-0.5 text-[11px] text-zinc-500">{filteredReports.length} shown · {reports.length} total</p></div><button type="button" onClick={() => void loadReports()} disabled={busy} aria-label="Refresh tickets" title="Refresh tickets" className="grid size-9 place-items-center rounded-md border border-zinc-700 text-zinc-400 transition-colors hover:border-zinc-600 hover:bg-zinc-800 hover:text-white disabled:opacity-50"><RefreshCw size={14} className={busy ? "animate-spin" : ""} /></button></div>
            <div className="grid gap-3 px-3 py-3">
              <label className="flex h-10 min-w-0 items-center gap-2 rounded-md border border-zinc-800 bg-zinc-950 px-2.5 text-zinc-400 focus-within:border-zinc-500"><Search size={15} className="shrink-0" /><input value={search} onChange={(event) => setSearch(event.target.value)} placeholder="Search tickets" aria-label="Search tickets" className="min-w-0 flex-1 bg-transparent text-sm text-zinc-100 outline-none placeholder:text-zinc-600" /></label>
            </div>
            <div className="min-h-48 overflow-y-auto border-t border-zinc-800/90 lg:max-h-[calc(100dvh-360px)]">
              {busy && !reports.length ? <p className="p-4 text-xs text-zinc-500">Loading tickets…</p> : !filteredReports.length ? <div className="grid min-h-48 place-items-center px-4 text-center text-xs text-zinc-500">{reports.length ? "No tickets match this filter." : "There are no user reports yet."}</div> : filteredReports.map((report) => <button key={report.id} type="button" onClick={() => void openReport(report)} aria-current={selected?.id === report.id ? "true" : undefined} className={`report-desk-ticket-row grid w-full gap-1 border-b border-zinc-800/60 border-l-2 px-4 py-3 text-left hover:bg-zinc-800/70 last:border-b-0 ${selected?.id === report.id ? "border-l-zinc-300 bg-zinc-800" : "border-l-transparent"}`}>
                <span className="flex min-w-0 items-start justify-between gap-2"><strong className="min-w-0 break-words text-sm font-semibold text-zinc-100">{report.title}</strong><span className={`inline-flex shrink-0 items-center gap-1.5 rounded border px-2 py-1 text-[10px] font-medium ${statusTone(report.status)}`}><span className={`size-1.5 rounded-full ${statusDotTone(report.status)}`} />{statusLabel(report.status)}</span></span>
                <span className="flex flex-wrap gap-x-1.5 text-[10px] text-zinc-500"><span>{categoryLabel(report.category)}</span><span>·</span><span>{report.submitterName}</span><span>·</span><time>{new Date(report.createdAt).toLocaleDateString()}</time></span>
                {report.status === "resolved" && report.resolvedBy && <span className="text-[10px] text-emerald-400">Resolved by {report.resolvedBy.toLocaleLowerCase() === adminEmail.toLocaleLowerCase() ? "you" : report.resolvedBy}</span>}
                {report.claimedBy && report.status !== "resolved" && <span className="text-[10px] text-zinc-500">{report.claimedBy.toLocaleLowerCase() === adminEmail.toLocaleLowerCase() ? "Taken by you" : `Taken by ${report.claimedBy}`}</span>}
              </button>)}
            </div>
          </section>

          <section data-status={selected?.status || "new"} className={(mobilePanel === "detail" ? "block" : "hidden") + " report-desk-detail min-w-0 rounded-md border border-zinc-800 bg-zinc-900/40 p-4 sm:p-5 lg:block"} aria-label="Ticket details">
            <button type="button" onClick={() => setMobilePanel("list")} className="mb-4 inline-flex min-h-9 items-center gap-2 rounded-[4px] border border-zinc-800 px-3 text-xs text-zinc-300 hover:bg-zinc-900 lg:hidden"><ArrowLeft size={14} />All tickets</button>
            {!selected ? <div className="grid min-h-64 place-items-center text-center text-sm text-zinc-500">Select a ticket to review it.</div> : <div key={selected.id} className="report-desk-ticket-content grid gap-4">
              <div className="flex flex-wrap items-start justify-between gap-3 border-b border-zinc-800 pb-4">
                <div className="min-w-0 flex-1">
                  <div className="flex flex-wrap items-center gap-2"><span className="text-xs text-zinc-500">{categoryLabel(selected.category)}</span><span className={`inline-flex items-center gap-1.5 rounded border px-2 py-1 text-[10px] font-medium ${statusTone(selected.status)}`}><span className={`size-1.5 rounded-full ${statusDotTone(selected.status)}`} />{statusLabel(selected.status)}</span></div>
                  <h2 className="mt-2 break-words text-xl font-semibold leading-snug tracking-tight sm:text-2xl">{selected.title}</h2>
                  <p className="mt-2 break-words text-xs text-zinc-500">{selected.pagePath} · {formatDate(selected.createdAt)}</p>
                  {selected.status === "resolved" && selected.resolvedBy && <p className="mt-2 inline-flex w-fit items-center gap-1.5 rounded-full border border-emerald-900/70 bg-emerald-950/35 px-2.5 py-1 text-[11px] text-emerald-300"><Check size={12} />Resolved by {selected.resolvedBy.toLocaleLowerCase() === adminEmail.toLocaleLowerCase() ? "you" : selected.resolvedBy}</p>}
                  <div className="mt-3 flex flex-wrap items-center gap-2.5">
                    <ListenerAvatar src={selected.submitterAvatarUrl} name={selected.submitterName} size={32} accent={selected.submitterProfileAccent} />
                    <span className="text-xs text-zinc-300">Reported by <strong className="font-semibold text-zinc-100">{selected.submitterName}</strong></span>
                  </div>
                </div>
                <button type="button" onClick={() => downloadUserReportMarkdown(selected)} className="inline-flex min-h-8 shrink-0 items-center gap-1.5 rounded-[4px] border border-zinc-700 px-2.5 text-[11px] text-zinc-300 hover:bg-zinc-900 hover:text-white" title="Download this ticket as Markdown"><Download size={13} />Download .md</button>
              </div>

              {(actorRole === "owner" || actorRole === "admin") ? <div className="grid gap-3 rounded-md border border-sky-400/20 bg-sky-400/[0.045] px-3 py-3 sm:grid-cols-[minmax(0,1fr)_minmax(250px,auto)] sm:items-center">
                <div className="min-w-0"><p className="text-xs font-semibold text-sky-100">Ticket assignment</p><p className="mt-1 break-words text-[11px] text-zinc-400">{selected.claimedBy ? `Assigned to ${selected.claimedBy}${selected.claimedAt ? ` · ${formatDate(selected.claimedAt)}` : ""}.` : "This ticket is in the unassigned queue."} Assign it to an active Luma ticket manager.</p></div>
                <div className="flex min-w-0 flex-wrap gap-2">
                  <select aria-label="Assign ticket to a team member" value={assignmentDraft} disabled={busy || loadingDetail || (!assigneeOptions.length && !selected.claimedBy)} onChange={(event) => setAssignmentDraft(event.target.value)} className="h-10 min-w-0 flex-1 rounded-[4px] border border-zinc-700 bg-zinc-950 px-3 text-xs text-zinc-100 outline-none focus-visible:ring-2 focus-visible:ring-sky-400/60 sm:min-w-52">
                    <option value="">Unassigned</option>
                    {selected.claimedBy && !assigneeOptions.some(({ email }) => email === selected.claimedBy) && <option value={selected.claimedBy}>{selected.claimedBy} · Current assignee</option>}
                    {assigneeOptions.map((member) => <option key={member.email} value={member.email}>{member.email} · {roleLabel(member.role)}</option>)}
                  </select>
                  <button type="button" onClick={() => void assignReport()} disabled={busy || loadingDetail || assignmentDraft === (selected.claimedBy || "")} className="inline-flex min-h-10 items-center justify-center gap-2 rounded-[4px] border border-sky-300/30 bg-sky-300/10 px-3 text-xs font-semibold text-sky-100 transition-colors hover:bg-sky-300/15 disabled:cursor-not-allowed disabled:opacity-50">{busy ? <LoaderCircle size={14} className="animate-spin" /> : <UserPlus size={14} />}{assignmentDraft ? "Assign ticket" : "Remove assignment"}</button>
                </div>
              </div> : <div className="flex flex-wrap items-center justify-between gap-3 rounded-md border border-zinc-800 bg-zinc-900/60 px-3 py-3">
                <div className="min-w-0"><p className="text-xs font-medium">{selected.claimedBy ? selected.claimedBy.toLocaleLowerCase() === adminEmail.toLocaleLowerCase() ? "You’re handling this ticket" : `Assigned to ${selected.claimedBy}` : "This ticket is unassigned"}</p><p className="mt-1 text-[10px] text-zinc-500">{selected.claimedAt ? `Taken ${formatDate(selected.claimedAt)}` : "Take it to reserve it and update its progress."}</p></div>
                {!selected.claimedBy ? <button type="button" onClick={() => void takeReport()} disabled={busy} className="inline-flex min-h-9 items-center gap-2 rounded-[4px] border border-zinc-600 px-3 text-xs font-semibold hover:bg-zinc-900 disabled:opacity-50">{busy ? <LoaderCircle size={14} className="animate-spin" /> : <Check size={14} />}Take ticket</button> : ownsSelected ? <button type="button" onClick={() => void releaseReport()} disabled={busy} className="inline-flex min-h-9 items-center gap-2 rounded-[4px] border border-zinc-800 px-3 text-xs text-zinc-300 hover:bg-zinc-900 disabled:opacity-50">{busy ? <LoaderCircle size={14} className="animate-spin" /> : <X size={14} />}Release</button> : null}
              </div>}

              <div className="rounded-md border border-zinc-800 bg-zinc-900/60 px-3 py-3"><p className="mb-2 text-xs font-semibold text-zinc-300">What happened</p><p className="max-w-[72ch] whitespace-pre-wrap break-words text-sm leading-relaxed text-zinc-300">{selected.description}</p></div>
              {selected.screenshot && <a href={selected.screenshot} target="_blank" rel="noreferrer" className="block overflow-hidden rounded-[4px] border border-zinc-800"><Image src={selected.screenshot} alt={`Screenshot attached to ${selected.title}`} width={1200} height={800} unoptimized className="max-h-[420px] w-full object-contain" /></a>}

              <div className="grid gap-2 border-t border-zinc-800 pt-4">
                <label htmlFor="ticket-status" className="text-xs font-semibold">Progress</label>
                <select id="ticket-status" value={selectedStatus} disabled={!ownsSelected || busy || loadingDetail} onChange={(event) => setSelectedStatus(event.target.value as ReportStatus)} className="h-10 rounded-[4px] border border-zinc-700 bg-zinc-900 px-3 text-xs text-zinc-100 outline-none focus-visible:ring-2 focus-visible:ring-zinc-500 disabled:opacity-50">{STATUS_OPTIONS.map((option) => <option key={option.value} value={option.value}>{option.label}</option>)}</select>
                <p className="text-[11px] text-zinc-500">{statusHelp(selectedStatus)}</p>
                <label htmlFor="ticket-note" className="mt-2 text-xs font-semibold">Private maintainer note <span className="font-normal text-zinc-500">(only the team can see this)</span></label>
                <textarea id="ticket-note" value={privateNote} disabled={!ownsSelected || busy || loadingDetail} onChange={(event) => setPrivateNote(event.target.value)} rows={3} maxLength={500} placeholder="Add investigation details or explain the decision." className="resize-y rounded-[4px] border border-zinc-700 bg-zinc-900 px-3 py-2 text-xs leading-relaxed text-zinc-100 outline-none placeholder:text-zinc-600 focus-visible:ring-2 focus-visible:ring-zinc-500 disabled:opacity-50" />
                <div className="report-desk-actions mt-1 flex flex-wrap items-center justify-between gap-2"><span className="text-[10px] text-zinc-500">{ownsSelected ? "Save progress to update the ticket." : "Take this ticket before editing it."}</span><div className="flex flex-wrap gap-2"><button type="button" onClick={() => void saveProgress()} disabled={!ownsSelected || busy || loadingDetail} className="inline-flex min-h-10 items-center justify-center gap-2 rounded-[4px] border border-zinc-700 bg-zinc-900 px-3 text-xs font-medium text-zinc-200 hover:bg-zinc-800 disabled:cursor-not-allowed disabled:opacity-50">{busy ? <LoaderCircle size={14} className="animate-spin" /> : <Check size={14} />}Save progress</button>{selected.status !== "resolved" && <button type="button" onClick={() => void markResolved()} disabled={!ownsSelected || busy || loadingDetail} className="inline-flex min-h-10 min-w-[132px] items-center justify-center gap-2 rounded-[4px] border border-emerald-700 bg-emerald-500 px-3 text-xs font-semibold text-emerald-950 hover:bg-emerald-400 disabled:cursor-not-allowed disabled:border-zinc-700 disabled:bg-zinc-800 disabled:text-zinc-400 disabled:opacity-100">{busy ? <LoaderCircle size={14} className="animate-spin" /> : <Check size={14} />}Mark resolved</button>}</div></div>
              </div>
              {error && <p role="alert" className="rounded-[4px] border border-red-900/70 bg-red-950/30 px-3 py-2 text-xs text-red-300">{error}</p>}
              {notice && <p role="status" className="rounded-[4px] border border-zinc-700 bg-zinc-900 px-3 py-2 text-xs text-zinc-200">{notice}</p>}
              {loadingDetail && <p className="flex items-center gap-2 text-[11px] text-zinc-500"><LoaderCircle size={13} className="animate-spin" />Loading screenshot…</p>}
            </div>}
          </section>
        </div>
        </div>

        {canManageMaintenance && deskView !== "founder" && <ActiveVisitors />}
        {canManageAccess && deskView === "founder" && <FounderAccessPanel />}

        {canManageAccess && deskView === "team" && <section aria-labelledby="team-access-title" className="report-desk-team grid min-w-0 gap-5 rounded-md border border-zinc-800 bg-zinc-950/70 p-4 sm:p-6">
          <div className="flex flex-wrap items-start justify-between gap-4 border-b border-zinc-800 pb-4">
            <div className="max-w-2xl"><div className="mb-2 flex items-center gap-2 text-zinc-400"><ShieldCheck size={16} /><span className="text-[11px] font-medium uppercase tracking-[0.12em]">Workspace permissions</span></div><h2 id="team-access-title" className="text-xl font-semibold tracking-tight text-zinc-100 sm:text-2xl">Team access</h2><p className="mt-1.5 text-sm leading-relaxed text-zinc-400">Give people the access they need. Everyone else stays a regular listener and can still send reports.</p></div>
            <button type="button" onClick={() => { setTeamLoaded(false); void loadTeamMembers(); }} disabled={teamBusy} className="inline-flex min-h-9 items-center gap-2 rounded-md border border-zinc-700 px-3 text-xs font-medium text-zinc-300 transition-colors hover:bg-zinc-900 disabled:opacity-50"><RefreshCw size={13} className={teamBusy ? "animate-spin" : ""} />Refresh team</button>
          </div>

          <div className="grid gap-3 md:grid-cols-3" aria-label="Permission levels">
            {(["ticket_manager", "admin", "owner"] as const).map((role) => <article key={role} className="min-w-0 rounded-md border border-zinc-800 bg-zinc-900/50 p-3.5">
              <span className={`inline-flex rounded border px-2 py-1 text-[10px] font-semibold ${roleTone(role)}`}>{roleLabel(role)}</span>
              <p className="mt-2 text-xs leading-relaxed text-zinc-400">{role === "ticket_manager" ? "Review, claim, and resolve user tickets." : role === "admin" ? "Manage tickets and control maintenance notices." : "Manage all permissions and the Luma workspace."}</p>
            </article>)}
          </div>

          <form className="grid gap-3 rounded-md border border-zinc-800 bg-zinc-900/40 p-3.5 sm:grid-cols-[minmax(0,1fr)_190px_auto] sm:items-end" onSubmit={(event) => { event.preventDefault(); void saveTeamMember(); }}>
            <label className="grid min-w-0 gap-1.5 text-xs font-medium text-zinc-300"><span>Google account email</span><input type="email" autoComplete="off" required value={teamEmail} onChange={(event) => setTeamEmail(event.target.value)} placeholder="name@example.com" className="h-10 min-w-0 rounded-md border border-zinc-700 bg-zinc-950 px-3 text-sm text-zinc-100 outline-none placeholder:text-zinc-600 focus-visible:border-zinc-500" /></label>
            <label className="grid gap-1.5 text-xs font-medium text-zinc-300"><span>Access level</span><select value={teamRole} onChange={(event) => setTeamRole(event.target.value as Exclude<ReportAccessRole, "owner">)} className="h-10 rounded-md border border-zinc-700 bg-zinc-950 px-3 text-sm text-zinc-100 outline-none focus-visible:border-zinc-500"><option value="ticket_manager">Ticket manager</option><option value="admin">Admin</option></select></label>
            <button type="submit" disabled={teamBusy || !teamEmail.trim()} className="inline-flex min-h-10 items-center justify-center gap-2 rounded-md border border-zinc-600 bg-zinc-100 px-4 text-xs font-semibold text-zinc-950 transition-colors hover:bg-white disabled:cursor-not-allowed disabled:border-zinc-700 disabled:bg-zinc-800 disabled:text-zinc-400 disabled:opacity-100"><UserPlus size={14} />Grant access</button>
            <p className="text-[11px] leading-relaxed text-zinc-500 sm:col-span-3">They need to sign in to Luma with this exact Google account. Google sign-in by itself does not grant staff access.</p>
          </form>

          {error && <p role="alert" className="rounded-md border border-red-900/70 bg-red-950/30 px-3 py-2 text-xs text-red-300">{error}</p>}
          {notice && <p role="status" className="rounded-md border border-zinc-700 bg-zinc-900 px-3 py-2 text-xs text-zinc-200">{notice}</p>}

          <div className="overflow-hidden rounded-md border border-zinc-800">
            <div className="grid grid-cols-[minmax(0,1fr)_auto] gap-3 border-b border-zinc-800 bg-zinc-900/70 px-3 py-2.5 text-[10px] font-semibold uppercase tracking-[0.1em] text-zinc-500 sm:grid-cols-[minmax(0,1fr)_150px_150px_auto]"><span>Account</span><span className="hidden sm:block">Role</span><span className="hidden sm:block">Access source</span><span className="sr-only">Actions</span></div>
            {teamBusy && !teamMembers.length ? <div className="flex min-h-28 items-center justify-center gap-2 text-xs text-zinc-500"><LoaderCircle size={14} className="animate-spin" />Loading team…</div> : !teamMembers.length ? <div className="grid min-h-28 place-items-center px-4 text-center text-xs text-zinc-500">No team roles configured.</div> : <ul className="divide-y divide-zinc-800">
              {teamMembers.map((member) => {
                const editableRole = member.role === "owner" ? "ticket_manager" : teamRoleEdits[member.email] || member.role;
                return <li key={member.email} className="grid min-w-0 gap-3 px-3 py-3 sm:grid-cols-[minmax(0,1fr)_150px_150px_auto] sm:items-center">
                  <div className="flex min-w-0 items-center gap-2.5"><span className="grid size-8 shrink-0 place-items-center rounded-md border border-zinc-700 bg-zinc-900 text-zinc-300"><UserRound size={15} /></span><span className="min-w-0"><strong className="block break-all text-xs font-medium text-zinc-200">{member.email}</strong><small className="mt-0.5 block text-[10px] text-zinc-500">{member.role === "owner" ? "Owner account" : member.source === "environment" ? "Legacy server access" : "Managed in Luma"}</small></span></div>
                  <div className="flex items-center gap-2 sm:block">{member.role !== "owner" ? <label className="sr-only" htmlFor={`role-${member.email}`}>Role for {member.email}</label> : null}<span className="text-[10px] text-zinc-500 sm:hidden">Role</span>{member.role === "owner" ? <span className={`inline-flex rounded border px-2 py-1 text-[10px] font-semibold ${roleTone("owner")}`}>Owner</span> : <select id={`role-${member.email}`} value={editableRole} disabled={teamBusy} onChange={(event) => setTeamRoleEdits((current) => ({ ...current, [member.email]: event.target.value as Exclude<ReportAccessRole, "owner"> }))} className="h-8 max-w-full rounded border border-zinc-700 bg-zinc-950 px-2 text-[11px] text-zinc-200"><option value="ticket_manager">Ticket manager</option><option value="admin">Admin</option></select>}</div>
                  <div className="flex items-center gap-2 text-[11px] text-zinc-400"><span className="text-[10px] text-zinc-500 sm:hidden">Source</span>{member.role === "owner" ? "Server owner" : member.source === "environment" ? "Legacy .env list" : "PostgreSQL"}</div>
                  <div className="flex justify-end gap-2">{member.role !== "owner" && <><button type="button" onClick={() => void saveMemberRole(member)} disabled={teamBusy || editableRole === member.role} className="min-h-8 rounded border border-zinc-700 px-2.5 text-[10px] font-medium text-zinc-300 hover:bg-zinc-800 disabled:cursor-not-allowed disabled:opacity-40">Save role</button><button type="button" onClick={() => void revokeTeamMember(member)} disabled={teamBusy} aria-label={`Remove access for ${member.email}`} title="Remove access" className="grid size-8 place-items-center rounded border border-zinc-800 text-zinc-500 hover:border-red-900/70 hover:bg-red-950/30 hover:text-red-300 disabled:opacity-40"><Trash2 size={13} /></button></>}</div>
                </li>;
              })}
            </ul>}
          </div>
          <p className="text-[11px] leading-relaxed text-zinc-500">Owners are set with <code className="rounded border border-zinc-800 bg-zinc-900 px-1.5 py-0.5 font-mono text-zinc-300">LUMA_OWNER_EMAILS</code> on the server so a normal admin cannot promote themselves to owner.</p>
        </section>}
      </>}
    </div>
  </main>;
}
