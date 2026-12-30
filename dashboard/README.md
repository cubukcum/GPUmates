# GPUmates dashboard frontend

This is the read-only browser UI for the Windows llama.cpp cluster. The normal
LAN deployment is the standalone build under `static/`, served by
`scripts/Start-GPUmatesDashboard.ps1`; it is not an Internet-hosted site.

## Source layout

- `ui/Dashboard.tsx`: shared live dashboard and access-key screen
- `ui/metrics.ts`: device filtering, per-GPU history and summaries
- `app/`: Sites-compatible development preview
- `local/`: standalone LAN entry point
- `static/`: compiled files consumed by the PowerShell dashboard host

## Device monitor

Use **All devices** to see the coordinator and workers. Search by PC name,
address, role or GPU. **Needs attention** shows PCs with missing telemetry or
no GPUs. Check RPC separately in the Control Center before selecting workers
for inference.

The browser waits two seconds after each successful poll and pauses while the
tab is hidden. On a lost connection it keeps the last reading and retries.
**Lock** forgets the saved key in this browser and clears local chart history.
Only choose **Remember on this browser** on a trusted PC.

The dashboard requests metrics from workers concurrently. It validates changes
to the node configuration on the next request and clears cached readings when
the configuration changes. If the configuration cannot be read or validated,
the server returns HTTP 503 until it is repaired.

## Development

Node.js 22.19 or later and pnpm 11 are required only when changing the UI.
Neither is required to run the already-built LAN dashboard.

```powershell
pnpm install
pnpm run dev
pnpm run build:local
pnpm run build:control
pnpm test
```

The Windows dashboard host test uses temporary files, loopback agents and
synthetic GPU data. Run it separately with `node --test tests/dashboard-host.test.mjs`.

The local administration app lives in `control/` and builds into
`../coordinator/static/`. To run its optional browser test with Edge and
Playwright installed, run `node tests/control-browser.mjs`. The test
intercepts all requests and simulates a small cluster. Set `SCREENSHOT_DIR`
to save desktop and mobile previews. The full type check in `pnpm test`
generates Cloudflare runtime declarations from the preview build.

The browser requests only same-origin `/api/v1/cluster` and sends the access
key in `X-GPUmates-Key`. It never contacts a worker telemetry port directly.
Operational setup is documented in `..\DASHBOARD-LAN-SETUP.md`.
