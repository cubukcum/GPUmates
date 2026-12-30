# GPU bar in llama.cpp chat

GPUmates 0.4.1 builds the chat UI from [llama.cpp b13810](https://github.com/ggml-org/llama.cpp/tree/2bbde6cd123cb9e344cb7fe4f58746c7f28a204d/ui/apps/chat).
The upstream UI supplies chat history, model selection, streaming and diagram
rendering. Its Pele renderer displays Mermaid diagrams. This build disables the
new optional Hugging Face sharing integration.

`gpu-bar.js` and `gpu-bar.css` add the compact 44px GPU monitor. The widget
reads the dashboard's authenticated `/api/v1/cluster` endpoint. It never
connects to workers or receives the Agent or Llama API key. Each tab stores
the Dashboard key in session storage, and Disconnect removes it. Device
utilization can include applications other than llama.cpp.

## Build

On the build PC, use Node 24, npm 11, PowerShell 7, Windows tar and access to
the public npm registry. Run these commands from the repository root.

```powershell
pwsh -NoProfile -File chat/Build-ChatUi.ps1
pwsh -NoProfile -File scripts/Build-PatchedRpc.ps1
```

The first script downloads the pinned upstream source tarball, verifies its
SHA-256, then extracts only the UI to an isolated folder under `results`.
Use `-SourceArchive downloads/llama-b13810-source.tar.gz` to reuse an existing
copy. The same digest check applies. An online npm audit is still required.

`package.json` contains the dependencies used to produce the web assets.
`Prepare-ChatSource.mjs` removes the upstream Storybook and browser-test
hooks from Vite in the extracted folder. The script also assigns a version
derived from the build inputs and adds the per-PC cache revision placeholder.
`npm ci` installs from the locked package versions with lifecycle scripts
disabled. The explicit build generates icons and compiles the Svelte app.

All web libraries are build inputs, including those marked as development
dependencies. Always audit the complete lockfile. Run this from `chat/`.

```powershell
npm.cmd audit --include=dev --package-lock-only --ignore-scripts --audit-level=low
```

If a dependency changes, rebuild the chat UI and then the native runtime.
The second build embeds the exact same static files, so the authenticated
server recognizes their hashed filenames as public assets. Installer builds
verify the manifest and file hashes. Deployment PCs do not need Node or npm.

## Updates

The coordinator inserts its local dashboard address into a writable copy
of the index and gives the service worker a cache revision derived from that
index. The older `sw.js` retires the previous worker so `service-worker.js`
can take over. Finish active responses and save drafts before updating.
Reopen the chat tab if it still displays an older build.

See `THIRD-PARTY-NOTICES.txt` for upstream attribution.

## Verification

```powershell
node --test chat/tests/*.test.mjs
powershell -NoProfile -File chat/Test-ChatUiBuild.ps1
powershell -NoProfile -File scripts/Test-PrepareGPUmatesChatUi.ps1
powershell -NoProfile -File scripts/Test-ChatTelemetryCors.ps1
```

The chat checks verify the pinned source identity, package integrity metadata,
every asset hash, both service worker markers, the offline asset list and
DOMPurify's compiled version. The widget tests cover key handling, polling,
offline readings and stale responses.
