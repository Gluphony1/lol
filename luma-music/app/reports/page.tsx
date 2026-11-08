import type { Metadata } from "next";

import { ReportDesk } from "@/components/luma/report-desk";

export const metadata: Metadata = {
  title: "Report desk — Luma",
  description: "Private maintainer workspace for reviewing Luma user reports.",
  icons: {
    icon: "/report-desk.svg",
    shortcut: "/report-desk.svg",
  },
};

export default function ReportDeskPage() {
  return <ReportDesk />;
}
