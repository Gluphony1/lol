import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const configPath = fileURLToPath(new URL("../dist/server/wrangler.json", import.meta.url));

if (!existsSync(configPath)) {
  console.error("The built Wrangler configuration was not found.");
  process.exit(1);
}

const config = JSON.parse(readFileSync(configPath, "utf8"));
if (Object.hasOwn(config, "legacy_env")) {
  // Vinext still emits this removed Wrangler field. Wrangler 4.111+ defaults
  // to the same environment behavior, so deleting it is behavior preserving.
  delete config.legacy_env;
  writeFileSync(configPath, `${JSON.stringify(config, null, 2)}\n`);
}
