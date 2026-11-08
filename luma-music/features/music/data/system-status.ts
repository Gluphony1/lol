export type LumaMaintenanceState = {
  enabled: boolean;
  message: string;
  updatedAt: string;
  history?: { id: string; enabled: boolean; message: string; updatedAt: string }[];
};

async function parseMaintenance(response: Response) {
  const payload = await response.json().catch(() => ({})) as {
    maintenance?: LumaMaintenanceState;
    error?: string;
  };
  if (!response.ok) throw new Error(payload.error || "The system status is unavailable.");
  return payload.maintenance || { enabled: false, message: "", updatedAt: "" };
}

export async function fetchMaintenanceState(signal?: AbortSignal): Promise<LumaMaintenanceState> {
  const response = await fetch("/api/luma/system/status", { cache: "no-store", credentials: "same-origin", signal });
  return parseMaintenance(response);
}

export async function saveMaintenanceState(enabled: boolean, message: string): Promise<LumaMaintenanceState> {
  const response = await fetch("/api/luma/system/maintenance", {
    method: "POST",
    credentials: "same-origin",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ enabled, message }),
  });
  return parseMaintenance(response);
}
