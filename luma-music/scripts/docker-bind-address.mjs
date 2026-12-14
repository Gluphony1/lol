import { isIPv4 } from "node:net";

export function resolveDockerBindAddress({ configuredAddress = "", tailscaleDnsName = "", tailscaleIpv4 = "" } = {}) {
  const configured = String(configuredAddress || "").trim();
  const tailnetAddress = tailscaleDnsName && isIPv4(tailscaleIpv4) ? tailscaleIpv4 : "";
  const address = configured || tailnetAddress || "127.0.0.1";

  if (!isIPv4(address)) {
    throw new Error("LUMA_BIND_ADDRESS must be an IPv4 address, such as 127.0.0.1, 0.0.0.0, or the computer’s Tailscale IP.");
  }

  return {
    address,
    source: configured ? "configured" : tailnetAddress ? "tailscale" : "localhost",
  };
}
