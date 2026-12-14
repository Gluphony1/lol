const REPORTS_API = "/api/luma/reports";

export type ReportCategory = "bug" | "suggestion" | "preference";
export type ReportStatus = "new" | "reviewing" | "accepted" | "duplicate" | "rejected" | "resolved";
export type ReportAccessRole = "owner" | "admin" | "ticket_manager";
export type ReportAccessMember = { email: string; role: ReportAccessRole; source: "environment" | "database" };
export type ReportInboxAccess = {
  isAdmin: boolean;
  adminEmail: string | null;
  role: ReportAccessRole | null;
  canManageReports: boolean;
  canManageMaintenance: boolean;
  canManageAccess: boolean;
};

export type UserReport = {
  id: string;
  category: ReportCategory;
  title: string;
  description: string;
  pagePath: string;
  submitterProfileId: string;
  submitterName: string;
  submitterAvatarUrl?: string;
  submitterProfileAccent?: string;
  screenshotMime: string;
  hasScreenshot: boolean;
  screenshot?: string;
  status: ReportStatus;
  adminNote: string;
  claimedBy: string;
  claimedAt: string;
  resolvedBy?: string;
  createdAt: string;
  updatedAt: string;
};

export type UserReportUpdate = {
  id: string;
  reportId: string;
  title: string;
  type: "claimed" | "released" | "status_changed" | "updated";
  status: ReportStatus;
  createdAt: string;
  readAt: string;
};

export class ReportRequestError extends Error {
  constructor(message: string, readonly status: number) {
    super(message);
  }
}

async function parseResponse<T>(response: Response): Promise<T> {
  const payload = await response.json().catch(() => ({})) as T & { error?: string };
  if (!response.ok) throw new ReportRequestError(payload.error || "The report service is unavailable. Try again later.", response.status);
  return payload;
}

export async function checkReportInboxAccess() {
  const response = await fetch(`${REPORTS_API}?mode=access`, { cache: "no-store", credentials: "same-origin" });
  return parseResponse<ReportInboxAccess>(response);
}

async function reportAccessAction(payload: Record<string, string>) {
  const response = await fetch(`${REPORTS_API}/admin`, {
    method: "POST",
    credentials: "same-origin",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(payload),
  });
  return parseResponse<{ ok?: true; members: ReportAccessMember[] }>(response);
}

export function listReportAccessMembers() {
  return reportAccessAction({ action: "access_list" });
}

export function listReportAssignees() {
  return reportAccessAction({ action: "assignee_list" });
}

export function setReportAccessMember(email: string, role: Exclude<ReportAccessRole, "owner">) {
  return reportAccessAction({ action: "access_set", email, role });
}

export function removeReportAccessMember(email: string) {
  return reportAccessAction({ action: "access_remove", email });
}

export async function submitUserReport(payload: {
  category: ReportCategory;
  title: string;
  description: string;
  pagePath: string;
  profileId: string;
  screenshot: string;
  contact: string;
}) {
  const response = await fetch(REPORTS_API, {
    method: "POST",
    credentials: "same-origin",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(payload),
  });
  return parseResponse<{ ok: true; report: UserReport }>(response);
}

export async function listUserReports() {
  const response = await fetch(`${REPORTS_API}?limit=100`, { cache: "no-store", credentials: "same-origin" });
  return parseResponse<{ reports: UserReport[] }>(response);
}

export async function listMyReportUpdates(profileId: string) {
  const response = await fetch(`${REPORTS_API}/updates?profile=${encodeURIComponent(profileId)}&limit=50`, {
    cache: "no-store",
    credentials: "same-origin",
  });
  return parseResponse<{ updates: UserReportUpdate[]; unreadCount: number }>(response);
}

export async function markMyReportUpdatesRead(profileId: string, eventIds: string[] = []) {
  const response = await fetch(`${REPORTS_API}/updates/read`, {
    method: "POST",
    credentials: "same-origin",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ profileId, eventIds }),
  });
  return parseResponse<{ ok: true }>(response);
}

export async function getUserReport(id: string) {
  const response = await fetch(`${REPORTS_API}/${encodeURIComponent(id)}`, { cache: "no-store", credentials: "same-origin" });
  return parseResponse<{ report: UserReport }>(response);
}

export async function updateUserReport(id: string, status: ReportStatus, adminNote: string) {
  const response = await fetch(`${REPORTS_API}/admin`, {
    method: "POST",
    credentials: "same-origin",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ action: "update", id, status, adminNote }),
  });
  return parseResponse<{ ok: true; report: UserReport }>(response);
}

export async function resolveUserReport(id: string, adminNote: string) {
  const response = await fetch(`${REPORTS_API}/admin`, {
    method: "POST",
    credentials: "same-origin",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ action: "resolve", id, adminNote }),
  });
  return parseResponse<{ ok: true; report: UserReport }>(response);
}

async function reportAssignmentAction(id: string, action: "claim" | "release") {
  const response = await fetch(`${REPORTS_API}/admin`, {
    method: "POST",
    credentials: "same-origin",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ action, id }),
  });
  return parseResponse<{ ok: true; report: UserReport }>(response);
}

export function claimUserReport(id: string) {
  return reportAssignmentAction(id, "claim");
}

export function releaseUserReport(id: string) {
  return reportAssignmentAction(id, "release");
}

export async function assignUserReport(id: string, assignee: string, expectedAssignee: string) {
  const response = await fetch(`${REPORTS_API}/admin`, {
    method: "POST",
    credentials: "same-origin",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ action: "assign", id, assignee, expectedAssignee }),
  });
  return parseResponse<{ ok: true; report: UserReport }>(response);
}
