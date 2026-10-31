import type { ReportCategory, ReportStatus, UserReport } from "@/features/music/data/user-reports";

const STATUS_LABELS: Record<ReportStatus, string> = {
  new: "New",
  reviewing: "Reviewing",
  accepted: "Accepted",
  duplicate: "Duplicate",
  rejected: "Rejected",
  resolved: "Resolved",
};

function categoryLabel(category: ReportCategory) {
  return category === "bug" ? "Bug" : category === "suggestion" ? "Suggestion" : "Preference";
}

function textFence(text: string) {
  const longestBacktickRun = Math.max(0, ...Array.from(text.matchAll(/`+/g), ([run]) => run.length));
  return "`".repeat(Math.max(3, longestBacktickRun + 1));
}

function tableCell(value: string) {
  return value.replaceAll("|", "\\|").replace(/[\r\n]+/g, " ").trim() || "—";
}

function isoDate(value: string) {
  const timestamp = Date.parse(value);
  return Number.isFinite(timestamp) ? new Date(timestamp).toISOString() : "Unknown";
}

export function downloadUserReportMarkdown(report: UserReport) {
  const descriptionFence = textFence(report.description);
  const noteFence = textFence(report.adminNote);
  const owner = report.claimedBy
    ? `${report.claimedBy}${report.claimedAt ? ` · taken ${isoDate(report.claimedAt)}` : ""}`
    : "Unassigned";
  const markdown = [
    `# ${report.title.trim() || "Untitled ticket"}`,
    "",
    `> Luma ticket · ${categoryLabel(report.category)} · ${STATUS_LABELS[report.status]} · Reference \`${report.id}\``,
    "",
    "## Ticket details",
    "",
    "| Field | Value |",
    "| --- | --- |",
    `| Type | ${tableCell(categoryLabel(report.category))} |`,
    `| Status | ${tableCell(STATUS_LABELS[report.status])} |`,
    `| Reported by | ${tableCell(report.submitterName)} |`,
    `| Page | \`${tableCell(report.pagePath)}\` |`,
    `| Created | ${isoDate(report.createdAt)} |`,
    `| Updated | ${isoDate(report.updatedAt)} |`,
    `| Owner | ${tableCell(owner)} |`,
    "",
    "## User report",
    "",
    "### Description",
    "",
    descriptionFence + "text",
    report.description,
    descriptionFence,
    "",
    "### Screenshot",
    "",
    report.hasScreenshot
      ? `Attached in Luma${report.screenshotMime ? ` as ${report.screenshotMime}` : ""}. The image is not embedded in this file; open the ticket in Luma to view it.`
      : "No screenshot was attached.",
    "",
    "## Maintainer context (private)",
    "",
    "This note is visible only to report maintainers in Luma.",
    "",
    report.adminNote ? `${noteFence}text\n${report.adminNote}\n${noteFence}` : "No private note was added.",
    "",
    "## Investigation checklist",
    "",
    "- [ ] Reproduce the reported behavior using the details above.",
    "- [ ] Trace the affected UI and data flow before changing code.",
    "- [ ] Preserve existing account and playback behavior while fixing it.",
    "- [ ] Verify the fix and note any remaining limitations.",
    "",
  ].join("\n");

  const safeTitle = report.title.normalize("NFKD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "").slice(0, 48) || "luma-report";
  const url = URL.createObjectURL(new Blob([markdown], { type: "text/markdown;charset=utf-8" }));
  const link = document.createElement("a");
  link.href = url;
  link.download = `${safeTitle}-${report.id.slice(0, 8)}.md`;
  link.click();
  window.setTimeout(() => URL.revokeObjectURL(url), 1000);
}
