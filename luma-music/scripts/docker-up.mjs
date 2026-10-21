import { spawn, spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const port = Number(process.env.LUMA_WEB_PORT || 8787);
const configuredOrigin = process.env.LUMA_PUBLIC_ORIGIN?.trim();
const readEnvFileOrigin = () => {
  try {
    const line = readFileSync(path.join(root, ".env"), "utf8")
      .split(/\r?\n/)
      .find((entry) => /^\s*LUMA_PUBLIC_ORIGIN\s*=/.test(entry));
    return line?.split("=").slice(1).join("=").trim().replace(/^(["'])(.*)\1$/, "$2") || "";
  } catch {
    return "";
  }
};

const readTailscaleDnsName = () => {
  const result = spawnSync("tailscale", ["status", "--json"], {
    encoding: "utf8",
    timeout: 3000,
    windowsHide: true,
  });

  if (result.error || result.status !== 0 || !result.stdout) return "";

  try {
    const status = JSON.parse(result.stdout);
    return typeof status?.Self?.DNSName === "string"
      ? status.Self.DNSName.trim().replace(/\.$/, "")
      : "";
  } catch {
    return "";
  }
};

const tailscaleDnsName = readTailscaleDnsName();
const envFileOrigin = readEnvFileOrigin();
const publicOrigin = configuredOrigin || (tailscaleDnsName ? `http://${tailscaleDnsName}:${port}` : envFileOrigin || `http://localhost:${port}`);
const childEnv = { ...process.env };
if (!configuredOrigin && tailscaleDnsName) childEnv.LUMA_PUBLIC_ORIGIN = publicOrigin;

console.log(`Luma URL: ${publicOrigin}`);
if (tailscaleDnsName) {
  console.log("MagicDNS detectado. Los clientes remotos deben estar conectados al mismo tailnet.");
} else if (configuredOrigin) {
  console.log("Usando LUMA_PUBLIC_ORIGIN configurado manualmente.");
} else {
  console.log("No se detectó MagicDNS; para compartir por nombre, conecta Tailscale o configura un origen y DNS de LAN.");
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
