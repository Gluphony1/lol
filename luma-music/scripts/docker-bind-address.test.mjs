import assert from "node:assert/strict";
import test from "node:test";
import { resolveDockerBindAddress } from "./docker-bind-address.mjs";

test("binds to localhost when no remote interface is configured", () => {
  assert.deepEqual(resolveDockerBindAddress(), { address: "127.0.0.1", source: "localhost" });
});

test("uses only the detected Tailscale IPv4 when MagicDNS is available", () => {
  assert.deepEqual(resolveDockerBindAddress({ tailscaleDnsName: "luma.example.ts.net", tailscaleIpv4: "100.64.0.10" }), {
    address: "100.64.0.10",
    source: "tailscale",
  });
});

test("keeps a manually configured bind address", () => {
  assert.deepEqual(resolveDockerBindAddress({
    configuredAddress: "192.168.1.12",
    tailscaleDnsName: "luma.example.ts.net",
    tailscaleIpv4: "100.64.0.10",
  }), { address: "192.168.1.12", source: "configured" });
});

test("rejects malformed bind addresses instead of widening the listener", () => {
  assert.throws(() => resolveDockerBindAddress({ configuredAddress: "0.0.0.0:8787" }), /LUMA_BIND_ADDRESS must be an IPv4 address/);
});

test("does not use a Tailscale IP unless its MagicDNS name is detected", () => {
  assert.deepEqual(resolveDockerBindAddress({ tailscaleIpv4: "100.64.0.10" }), { address: "127.0.0.1", source: "localhost" });
});
