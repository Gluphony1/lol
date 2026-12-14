import { spawn } from "node:child_process";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const secret = process.env.LUMA_BACKEND_PROXY_SECRET?.trim() || "";
if (!/^[A-Za-z0-9_-]{32,256}$/.test(secret)) {
  console.error("Set LUMA_BACKEND_PROXY_SECRET to a 32+ character URL-safe value shared with the backend.");
  process.exit(1);
}

const wrangler = path.join(root, "node_modules", "wrangler", "bin", "wrangler.js");
const child = spawn(process.execPath, [
  "--import", path.join(root, "scripts", "sites-env.mjs"),
  wrangler,
  "dev",
  "--config", path.join(root, "dist", "server", "wrangler.json"),
  "--local",
  "--persist-to", path.join(root, ".wrangler", "state"),
  "--var", `LUMA_INTERNAL_AUDIO_ORIGIN:${process.env.LUMA_INTERNAL_AUDIO_ORIGIN || "http://backend:8765"}`,
  "--var", `LUMA_BACKEND_PROXY_SECRET:${secret}`,
  "--ip", "0.0.0.0",
  "--port", "8787",
  "--inspector-port", "0",
], { cwd: root, env: process.env, stdio: "inherit", windowsHide: true });

for (const signal of ["SIGINT", "SIGTERM"]) {
  process.on(signal, () => child.kill(signal));
}

child.on("error", (error) => {
  console.error(`Could not start the Luma web worker: ${error.message}`);
  process.exitCode = 1;
});
child.on("exit", (code, signal) => {
  if (signal && !process.exitCode) process.exitCode = 1;
  else process.exitCode = code ?? 1;
});
