import { spawn, spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { resolveDockerBindAddress } from "./docker-bind-address.mjs";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const port = Number(process.env.LUMA_WEB_PORT || 8787);
const configuredOrigin = process.env.LUMA_PUBLIC_ORIGIN?.trim();
const readEnvFileValue = (name) => {
  try {
    const line = readFileSync(path.join(root, ".env"), "utf8")
      .split(/\r?\n/)
      .find((entry) => new RegExp(`^\\s*${name}\\s*=`).test(entry));
    return line?.split("=").slice(1).join("=").trim().replace(/^(["'])(.*)\1$/, "$2") || "";
  } catch {
    return "";
  }
};

const readTailscaleInfo = () => {
  const result = spawnSync("tailscale", ["status", "--json"], {
    encoding: "utf8",
    timeout: 3000,
    windowsHide: true,
  });

  if (result.error || result.status !== 0 || !result.stdout) return { dnsName: "", ipv4: "" };

  try {
    const status = JSON.parse(result.stdout);
    const dnsName = typeof status?.Self?.DNSName === "string" ? status.Self.DNSName.trim().replace(/\.$/, "") : "";
    const addresses = Array.isArray(status?.Self?.TailscaleIPs) ? status.Self.TailscaleIPs : [];
    const ipv4 = addresses.find((address) => typeof address === "string" && isIPv4(address)) || "";
    return { dnsName, ipv4 };
  } catch {
    return { dnsName: "", ipv4: "" };
  }
};

const tailscale = readTailscaleInfo();
const tailscaleDnsName = tailscale.dnsName;
const envFileOrigin = readEnvFileValue("LUMA_PUBLIC_ORIGIN");
const envFileBindAddress = readEnvFileValue("LUMA_BIND_ADDRESS");
const publicOrigin = configuredOrigin || (tailscaleDnsName ? `http://${tailscaleDnsName}:${port}` : envFileOrigin || `http://localhost:${port}`);
const childEnv = { ...process.env };
if (!configuredOrigin && tailscaleDnsName) childEnv.LUMA_PUBLIC_ORIGIN = publicOrigin;
const configuredBindAddress = process.env.LUMA_BIND_ADDRESS?.trim() || envFileBindAddress;
let bind;
try {
  bind = resolveDockerBindAddress({ configuredAddress: configuredBindAddress, tailscaleDnsName, tailscaleIpv4: tailscale.ipv4 });
} catch (error) {
  console.error(error instanceof Error ? error.message : "Invalid LUMA_BIND_ADDRESS.");
  process.exit(1);
}
const bindAddress = bind.address;
childEnv.LUMA_BIND_ADDRESS = bindAddress;

console.log(`Luma URL: ${publicOrigin}`);
console.log(`Web bind address: ${bindAddress}`);
if (bind.source === "tailscale") {
  console.log("MagicDNS detectado. Luma solo escucha en la IP Tailscale; los clientes deben estar en el mismo tailnet.");
} else if (bind.source === "configured") {
  console.log("Usando LUMA_BIND_ADDRESS configurado.");
} else if (tailscaleDnsName) {
  console.log("No se pudo leer la IP Tailscale; Luma queda en localhost. Define LUMA_BIND_ADDRESS para habilitar acceso remoto.");
} else if (configuredOrigin) {
  console.log("Usando LUMA_PUBLIC_ORIGIN configurado manualmente; configura LUMA_BIND_ADDRESS si otros dispositivos deben acceder.");
} else {
  console.log("No se detectó MagicDNS; Luma queda en localhost. Configura LUMA_BIND_ADDRESS para compartir por LAN.");
}

const args = ["compose", "up", "--build", ...process.argv.slice(2)];
const docker = spawn(process.platform === "win32" ? "docker.exe" : "docker", args, {
  cwd: root,
  env: childEnv,
  stdio: "inherit",
  windowsHide: true,
});

docker.on("error", (error) => {
  console.error(`No se pudo iniciar Docker Compose: ${error.message}`);
  process.exitCode = 1;
});

docker.on("exit", (code, signal) => {
  if (signal) {
    process.kill(process.pid, signal);
    return;
  }
  process.exitCode = code ?? 1;
});
