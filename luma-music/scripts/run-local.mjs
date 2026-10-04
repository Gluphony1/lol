import { existsSync, rmSync } from "node:fs";
import { spawn, spawnSync } from "node:child_process";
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
const openBrowserWhenReady = process.argv.includes("--open-browser");
const appUrl = "http://127.0.0.1:8787/";

const openBrowser = () => {
  if (!openBrowserWhenReady) return;
  const command = process.platform === "win32" ? "explorer.exe" : process.platform === "darwin" ? "open" : "xdg-open";
  const browser = spawn(command, [appUrl], { detached: true, stdio: "ignore" });
  browser.on("error", (error) => console.error("Could not open the browser:", error.message));
  browser.unref();
};

const responds = async (url) => {
  try {
    const response = await fetch(url, { signal: AbortSignal.timeout(1500) });
    return response.ok;
  } catch {
    return false;
  }
};

const [webRunning, audioRunning] = await Promise.all([
  responds("http://127.0.0.1:8787/"),
  responds("http://127.0.0.1:8765/health"),
]);

if (webRunning && audioRunning) {
  console.log("Luma is already running at http://127.0.0.1:8787");
  openBrowser();
} else {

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

if (!webRunning && process.platform !== "win32") try {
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

if (!webRunning && process.platform !== "win32") {
  const build = spawn(process.execPath, [runFramework, "build"], {
    cwd: root,
    stdio: "inherit",
  });
  const buildCode = await new Promise((resolve) => build.once("exit", resolve));
  if (buildCode !== 0) process.exit(Number(buildCode) || 1);
}

const processes = [];
if (!audioRunning) processes.push(
  spawn(python, [path.join(root, "local-backend", "server.py")], {
    cwd: root,
    env: backendEnv,
    stdio: "inherit",
  }),
);
if (!webRunning && process.platform === "win32") {
  processes.push(spawn(process.execPath, [runFramework, "dev", "--port", "8788"], {
    cwd: root,
    stdio: "inherit",
  }));
  processes.push(spawn(process.execPath, [path.join(root, "scripts", "ipv4-dev-proxy.mjs")], {
    cwd: root,
    stdio: "inherit",
  }));
}
if (!webRunning && process.platform !== "win32") processes.push(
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
    "127.0.0.1",
    "--inspector-port",
    "0",
  ], {
    cwd: root,
    stdio: "inherit",
  }),
);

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

if (openBrowserWhenReady) {
  void (async () => {
    for (let attempt = 0; attempt < 60 && !closing; attempt += 1) {
      const [webReady, audioReady] = await Promise.all([
        responds(appUrl),
        responds("http://127.0.0.1:8765/health"),
      ]);
      if (webReady && audioReady) {
        console.log(`Luma is ready at ${appUrl}`);
        openBrowser();
        return;
      }
      await new Promise((resolve) => setTimeout(resolve, 1000));
    }
    if (!closing) console.error(`Luma did not become ready. Check the errors above or open ${appUrl} manually.`);
  })();
}
}
