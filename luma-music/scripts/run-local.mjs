import { existsSync, rmSync } from "node:fs";
import { spawn, spawnSync } from "node:child_process";
import { networkInterfaces } from "node:os";
import path from "node:path";
import { pathToFileURL } from "node:url";

const root = process.cwd();
const runFramework = path.join(root, "scripts", "run-framework.mjs");
const venvPython = process.platform === "win32"
  ? path.join(root, ".venv", "Scripts", "python.exe")
  : path.join(root, ".venv", "bin", "python");
const bundledPython = process.platform === "win32"
  ? path.join(process.env.USERPROFILE || "", ".cache", "codex-runtimes", "codex-primary-runtime", "dependencies", "python", "python.exe")
  : "";
const flutterPythonPackages = path.join(root, "flutter_app", "build", "app", "python", "pip", "debug", "common");
const backendEnv = {
  ...process.env,
  PYTHONPATH: [existsSync(flutterPythonPackages) ? flutterPythonPackages : "", process.env.PYTHONPATH || ""].filter(Boolean).join(path.delimiter),
};
const useTailscale = process.argv.includes("--tailscale");
const useExternalAudio = process.env.LUMA_EXTERNAL_AUDIO === "1";
const useDevProxy = process.platform === "win32" || process.env.LUMA_USE_PROXY === "1";
const tailscaleAddress = Object.entries(networkInterfaces())
  .find(([name]) => name.toLowerCase().includes("tailscale"))?.[1]
  ?.find((address) => address.family === "IPv4" && !address.internal)?.address;

if (useTailscale && !tailscaleAddress) {
  console.error("Tailscale is not connected or has no IPv4 address.");
  process.exit(1);
}

// Docker needs to listen on every container interface so its published ports
// can be reached from the host. The normal desktop command keeps its safer
// loopback-only default.
const requestedBindHost = process.env.LUMA_BIND_HOST?.trim();
const bindHost = requestedBindHost || (useTailscale ? tailscaleAddress : "127.0.0.1");
const publicOrigin = process.env.LUMA_PUBLIC_ORIGIN?.trim() || `http://${bindHost}:8787`;
const healthHost = bindHost === "0.0.0.0" ? "127.0.0.1" : bindHost;
const loopbackOrigin = "http://127.0.0.1:8787";

const responds = async (url) => {
  try {
    const response = await fetch(url, { signal: AbortSignal.timeout(1500) });
    return response.ok;
  } catch {
    return false;
  }
};

const [webRunning, detectedAudioRunning, loopbackWebRunning, loopbackAudioRunning] = await Promise.all([
  responds(`http://${healthHost}:8787/`),
  responds(`http://${healthHost}:8765/health`),
  useTailscale ? responds(`${loopbackOrigin}/`) : Promise.resolve(true),
  useTailscale ? responds("http://127.0.0.1:8765/health") : Promise.resolve(true),
]);
const audioRunning = useExternalAudio || detectedAudioRunning;

if (webRunning && audioRunning) {
  console.log(`Luma is already running at ${publicOrigin}`);
  console.log("Use the original terminal and press Ctrl+C when you want to stop it.");
}

const python = audioRunning ? null : [process.env.LUMA_PYTHON, venvPython, bundledPython, "python"]
  .filter(Boolean)
  .find((candidate) => {
    const probe = spawnSync(candidate, ["-c", "import yt_dlp, ytmusicapi"], {
      cwd: root,
      env: backendEnv,
      timeout: 10000,
      stdio: "ignore",
    });
    return probe.status === 0;
  });

if (!audioRunning && !python) {
  console.error("No Python with yt_dlp and ytmusicapi was found. Install the local backend dependencies or set LUMA_PYTHON.");
  process.exit(1);
}

if (!webRunning && !useDevProxy) try {
  rmSync(path.join(root, "dist"), {
    recursive: true,
    force: true,
    maxRetries: 10,
    retryDelay: 250,
  });
} catch (error) {
  if (error && typeof error === "object" && "code" in error && error.code === "EBUSY") {
    console.error("The previous local server still has the build folder open.");
    console.error("Close its terminal with Ctrl+C, wait a moment, and run npm run local again.");
  } else {
    console.error(error);
  }
  process.exit(1);
}

if (!webRunning && !useDevProxy) {
  const build = spawn(process.execPath, [runFramework, "build"], {
    cwd: root,
    stdio: "inherit",
  });
  const buildCode = await new Promise((resolve) => build.once("exit", resolve));
  if (buildCode !== 0) process.exit(Number(buildCode) || 1);
  const normalizedConfig = spawnSync(process.execPath, [
    path.join(root, "scripts", "normalize-wrangler-config.mjs"),
  ], { cwd: root, stdio: "inherit" });
  if (normalizedConfig.error) throw normalizedConfig.error;
  if (normalizedConfig.status !== 0) process.exit(normalizedConfig.status ?? 1);
}

const processes = [];
if (!audioRunning) processes.push(spawn(python, [path.join(root, "local-backend", "server.py")], {
  cwd: root,
  stdio: "inherit",
  env: {
    ...backendEnv,
    LUMA_HOST: bindHost,
    LUMA_ALLOWED_ORIGINS: publicOrigin,
  },
}));
if (useTailscale && !loopbackAudioRunning) processes.push(spawn(python, [path.join(root, "local-backend", "server.py")], {
  cwd: root,
  stdio: "inherit",
  env: {
    ...backendEnv,
    LUMA_HOST: "127.0.0.1",
    LUMA_ALLOWED_ORIGINS: loopbackOrigin,
  },
}));
if (useDevProxy) {
  if (!webRunning) {
    processes.push(spawn(process.execPath, [runFramework, "dev", "--port", "8788"], {
      cwd: root,
      stdio: "inherit",
    }));
    processes.push(spawn(process.execPath, [path.join(root, "scripts", "ipv4-dev-proxy.mjs")], {
      cwd: root,
      stdio: "inherit",
      env: {
        ...process.env,
        LUMA_PROXY_HOST: bindHost,
        LUMA_AUDIO_HOST: process.env.LUMA_AUDIO_HOST || bindHost,
      },
    }));
  }
  if (useTailscale && !loopbackWebRunning) processes.push(spawn(process.execPath, [path.join(root, "scripts", "ipv4-dev-proxy.mjs")], {
    cwd: root,
    stdio: "inherit",
      env: {
        ...process.env,
        LUMA_PROXY_HOST: "127.0.0.1",
        LUMA_AUDIO_HOST: process.env.LUMA_AUDIO_HOST || "127.0.0.1",
      },
  }));
}
if (!webRunning && !useDevProxy) processes.push(
  spawn(process.execPath, [
    "--import",
    pathToFileURL(path.join(root, "scripts", "sites-env.mjs")).href,
    path.join(root, "node_modules", "wrangler", "bin", "wrangler.js"),
    "dev",
    "--config",
    path.join(root, "dist", "server", "wrangler.json"),
    "--local",
    "--persist-to",
    path.join(root, ".wrangler", "state"),
    "--ip",
    bindHost,
    "--inspector-port",
    "0",
  ], {
    cwd: root,
    stdio: "inherit",
  }),
);

console.log(`Luma web will be available at ${publicOrigin}`);
if (useTailscale) console.log(`Luma audio will be available to the tailnet at http://${bindHost}:8765`);

let closing = false;
const shutdown = () => {
  if (closing) return;
  closing = true;
  for (const child of processes) {
    if (!child.pid || child.exitCode !== null) continue;
    if (process.platform === "win32") {
      spawnSync("taskkill", ["/pid", String(child.pid), "/t", "/f"], { stdio: "ignore" });
    } else {
      child.kill("SIGTERM");
    }
  }
};

for (const child of processes) {
  child.on("exit", (code) => {
    if (!closing && code) process.exitCode = code;
    shutdown();
  });
}

process.on("SIGINT", shutdown);
process.on("SIGTERM", shutdown);
