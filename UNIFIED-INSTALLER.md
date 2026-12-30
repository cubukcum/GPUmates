# GPUmates unified Windows installer

`GPUmates-Setup-0.4.4.exe` is the offline installer for Windows 11 GPU PCs.
On an existing unified installation, choose [Keep my role and settings](#keep-my-role-and-settings)
or [Change this PC's role](#change-this-pcs-role). For a fresh install,
choose one role per computer.

| Role | Install it on | Purpose |
| --- | --- | --- |
| Main PC / Coordinator | PC1 only | Stores GGUF models, uses PC1's GPU, controls workers, inference, sharing, and the dashboard |
| GPU Worker | PC2 and every additional NVIDIA GPU PC | Contributes its GPU over RPC and sends read-only telemetry to PC1 |

Do not choose both roles on one computer. PC1 already uses its GPU directly.
A browser-only client installs nothing.

## Before installation

- Use Windows 11 x64, a current NVIDIA driver with working `nvidia-smi`, and
  the Microsoft Visual C++ v14 x64 runtime.
- Give PC1 and all workers unique DHCP-reserved or static private IPv4
  addresses on a trusted LAN.
- Before an update, finish jobs and save edits. Setup handles
  [automatic shutdown](#automatic-shutdown) on the PC you are updating.
- Keep the EXE beside its `.sha256` file and verify it after copying. Version
  0.4.4 is not Authenticode-signed, so SmartScreen may show **Unknown
  publisher**.
- If either older standalone GPUmates Coordinator or Worker package is
  installed, uninstall it first. Unified Setup deliberately blocks mixed
  legacy/unified installations because their uninstallers and firewall rules
  overlap.

## Install PC1

1. Run `GPUmates-Setup-0.4.4.exe`, approve UAC, and choose **Main PC /
   Coordinator**.
2. Confirm PC1's name and its reserved private IPv4 address.
   Choose three different free TCP ports from 1024 to 65535, or keep the
   chat, dashboard and Control Center defaults of 8080, 8090 and 8091.
3. Leave **Open GPUmates Coordinator now** selected.
4. In **Settings**, generate the Agent, Dashboard, and Llama API keys.
   Copy them into a password manager before choosing **Save keys**.
5. In **Models**, choose **Add GGUF model** with the router stopped. Select
   a file on PC1, confirm its name and choose **Add model**.
6. Use **Devices → Add worker** for each worker. Choose **Select available**
   to include reachable workers, then **Start all**. Choose **Load** in **Models**.

Open **Start menu → GPUmates Coordinator** once per browser profile each time
the Control Center starts. When **Devices** appears, bookmark the address
`http://127.0.0.1:CONTROL-PORT/` (8091 by default). With site storage enabled
you can refresh or reopen that address in the same profile until you shut down
or restart the Control Center. Use the shortcut again if you clear site data.
Setup does not include GGUF files.

## Install PC2 and later workers

1. Copy the same `GPUmates-Setup-0.4.4.exe` and checksum sidecar to the worker.
2. Run Setup, approve UAC, and choose **GPU Worker**.
3. Enter a unique worker name, PC1's private IPv4, and this worker's detected
   private IPv4. Use PC1's dashboard port (8090 by default).
4. Leave **Enable persistent worker tensor cache** selected for faster reloads on
   a trusted worker. Clear it to disable future caching. To erase tensor files
   already stored by an earlier installation, use **GPUmates Worker Cache
   Settings > Clear cache** after Setup.
5. Leave **Start GPUmates Worker now** selected.
6. On the first telemetry start, paste the same AgentKey saved by PC1. It is
   protected for that Windows account with DPAPI and associated with PC1's IP.
   Changing that IP prompts for the new Coordinator's AgentKey. A key saved
   without a coordinator address also prompts once after upgrading.

The worker creates inbound TCP 50052 and 9835 rules restricted to PC1's exact
IP. Its two visible PowerShell windows must stay open. After a reboot, use
**Start menu -> GPUmates Worker -> Start GPUmates Worker**.

The first model load still transfers this worker's tensor share over the LAN.
With caching enabled, unloading frees VRAM while the tensor files remain under
`%LOCALAPPDATA%\GPUmates\Worker\TensorCache\b13810\rpc`, so later loads can read them from the worker's
SSD. Use **GPUmates Worker Cache Settings** on the worker to enable, disable,
inspect, or clear the cache. A worker restart is required after changing the
enabled setting.

## Let other PCs use inference and the dashboard

Browser clients do not install GPUmates. In PC1's Control Center, add every
client's exact private IP under **Sharing** and apply the firewall change:

- Chat and model UI: `http://PC1-IP:ROUTER-PORT` with the Llama API key (8080 by default).
- Read-only node dashboard: `http://PC1-IP:DASHBOARD-PORT` with the DashboardKey (8090 by default).
- PC1 administration: `http://127.0.0.1:CONTROL-PORT` on PC1 only (8091 by default).

Use the URLs shown in the Control Center. Applying **Sharing** creates Windows
Firewall rules for the selected chat and dashboard ports, restricted to the
exact private client IPs you allow. The Control Center stays local to PC1.
Enable LAN chat sharing and start the relevant service for its LAN URL to work.

RPC online and telemetry online are separate signals. A worker must have RPC
TCP 50052 online to contribute to inference. Telemetry TCP 9835 controls its
dashboard card.

## Upgrade, change role, and uninstall

### Automatic shutdown

Finish jobs and save edits, then run `GPUmates-Setup-0.4.4.exe` and approve
UAC. You can leave GPUmates running. When you choose **Install** and confirm
any role change, Setup stops the existing unified installation on this PC.
On a main PC, it stops the Control Center, dashboard and model router. On a
worker, it closes the RPC and telemetry windows. Your browser stays open.

If Setup detects inference or RPC connections, it asks before stopping
GPUmates. Continuing can interrupt jobs on the cluster. If someone is still
using the GPU, decline the prompt and retry after the jobs finish. If another
program occupies a required port, Setup leaves it running. Resolve the
conflict and choose **Retry**.

Leave the launch option selected at the end of Setup or open **GPUmates
Coordinator** or **Start GPUmates Worker** from Start. A browser tab from
the previous session may say **Control Center offline**. Use the newly
opened tab. After a main PC update, load your model again in **Models**.

### Keep my role and settings

This default updates the current role. Setup reuses saved settings and skips
the name, address, port and cache pages when the settings are valid. If the
saved local IP is no longer assigned to this PC, review the address in Setup.
Check **Edit settings** to change a name, address, port or worker cache choice
without switching roles. An older worker with no saved cache choice starts
with caching disabled.

Use the same Windows account to reopen GPUmates. On the main PC, check
**Settings** for saved keys and **Models** for the library. If you changed
ports, apply **Sharing** again and update the dashboard port on the workers.
If you changed the main PC's identity or switched back to Main PC, review
the saved clients in **Sharing**. Re-enable LAN chat if needed and choose
**Apply sharing & firewall** before clients reconnect. With saved devices
or sharing permissions, automatic startup pauses until you finish this review.
Start both windows on each worker you want to use. Review your selection in
**Devices**, choose **Start all** and load the model again in **Models**.

Use **Troubleshoot** for an offline worker. On that PC, open **GPUmates Worker
Status** and enter **S** to start missing services. Enter **R** to refresh.
**Main PC only** lets you keep working while all remote PCs are offline.

### Change this PC's role

Choose this option on the PC that will change roles. Review the new network
settings and [what the old uninstaller removes](#what-stays-on-this-pc)
before confirming. Setup runs the previous unified uninstaller and then
installs the new role. You can leave the other PCs installed.

| Change | In Setup | After Setup |
| --- | --- | --- |
| Main PC → GPU Worker | Enter the new main PC's private IPv4 and dashboard port. Verify this worker's own name and private IPv4. | Start the worker, enter the new main PC's AgentKey when prompted and leave both windows open. On the new main PC, choose **Devices → Add worker**. |
| GPU Worker → Main PC | Verify this PC's own private IPv4 and choose the chat, dashboard and Control Center ports. | Open **GPUmates Coordinator**. Review saved keys, devices, models and sharing, or [set up PC1](#install-pc1) on first use. Update each worker's main PC address and dashboard port. |

Setup does not move models or keys between PCs. Copy any needed GGUF files
to the new main PC separately and register them in **Models**. If a listed
worker became a main PC, remove its old entry under **Devices** on the
previous coordinator.

If the new installation fails after the old role has been removed, resolve
the error shown in Setup and rerun the installer. Select the intended role
on the fresh installation screen.

### What stays on this PC

Changing roles and uninstalling use the same cleanup for the previous role.

- **Main PC** keeps per-user settings, model presets and protected keys in
  `%LOCALAPPDATA%\GPUmates\Coordinator`. Keep this folder private. If you
  switch back later, check these settings before starting services.
- **GPU Worker** removes configuration and logs in
  `%ProgramData%\GPUmates\Worker` and the saved AgentKey for the Windows
  account running the uninstaller. Other accounts should use **Forget saved
  AgentKey** before the switch. Cached tensors stay on disk under
  `%LOCALAPPDATA%\GPUmates\Worker\TensorCache\b13810\rpc`. To remove them,
  use **GPUmates Worker Cache Settings → Clear cache** before switching.

## Silent installation

Silent setup supports fresh installs and updates that keep the current role.
If it detects active inference or RPC connections, it stops the update and
leaves GPUmates running. Retry after those connections close. Use the
interactive wizard to change roles.

Coordinator, with explicit values recommended:

```powershell
.\GPUmates-Setup-0.4.4.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /ROLE=coordinator /COORDINATORIP=172.25.50.14 /NODENAME=PC1 /ROUTERPORT=18080 /DASHBOARDPORT=18090 /CONTROLPORT=18091
```

Worker requires all four role/network parameters:

```powershell
.\GPUmates-Setup-0.4.4.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /ROLE=worker /COORDINATORIP=172.25.50.14 /WORKERIP=172.25.50.49 /NODENAME=PC2 /DASHBOARDPORT=18090 /CACHE=1
```

Use `/CACHE=0` to opt out of persistent worker tensor caching.
Port parameters are optional: Setup reuses saved choices on an upgrade and
uses 8080/8090/8091 for a fresh Coordinator install. Invalid, duplicate, or
occupied Coordinator ports block silent installation too. The standalone
Coordinator installer accepts the same `/COORDINATORIP`, `/NODENAME`, and three
port parameters. Coordinator port choices are written to the installation's
`config\network.json` for its launcher, runtime services, and sharing rules.
For silent Worker installation or upgrade, `/CACHE=1` or `/CACHE=0` is
required so persistent model-data storage is always an explicit choice.

## Security

Versions 0.4.1 through 0.4.4 share the b13810 RPC protocol and worker cache.
Upgrade older PCs before resuming jobs. Workers upgrading from b10488
rebuild their cache on the first load. The old files stay in their original
directory and can still occupy disk space.

The worker now checks the coordinator's IP before reading RPC data. The
Windows Firewall rule must also match that IP. RPC and shared HTTP endpoints
have no transport encryption. Keep the network private, allow only trusted
clients and never forward ports 50052, 9835, 8080, 8090 or 8091. Load only
trusted GGUF models and templates. For details see the [advisory review](scripts/security/README.md).

## Rebuild

Building the installer needs internet access for live checks. Installed PCs
can run offline. Use Windows x64, Git, Visual Studio 2022 C++ Build Tools with
CMake and a Windows SDK, Node.js 24, npm, pnpm 11.25.0 and Inno Setup 6.
Run in PowerShell 7 in the project root. The checked-in chat files are
verified against their manifest. If chat inputs changed, rebuild with
`chat\Build-ChatUi.ps1` before the runtime step.

```powershell
& '.\scripts\Test-DependencySecurity.ps1'
& '.\scripts\Install-LlamaCpp.ps1'
pnpm --dir dashboard install --frozen-lockfile
pnpm --dir dashboard test
pnpm --dir dashboard run lint
& '.\scripts\Test-ControlCenterModelStatus.ps1'
& '.\scripts\Test-ControlCenterDevices.ps1'
& '.\scripts\Test-ControlCenterApi.ps1'
& '.\scripts\Test-WorkerManagement.ps1'
& '.\scripts\Test-RoleChangeSafety.ps1'
& '.\scripts\Test-UpdateShutdown.ps1'
& '.\scripts\Test-CoordinatorIdentity.ps1'
& '.\scripts\Test-SetupChoices.ps1'
& '.\scripts\Test-PrepareGPUmatesChatUi.ps1'
& '.\scripts\Test-ChatTelemetryCors.ps1'
& '.\installer\unified\Build-UnifiedInstaller.ps1'
& '.\scripts\Test-UnifiedInstaller.ps1'
```

The unified builder also tests the wizard choices and role checks with
simulated installations. The installer scripts audit both full dependency graphs, compare the live
NVD feed with the review table, query OSV, verify the native manifest and
chat assets, then rebuild both dashboard interfaces from the frozen lockfile.
A failed check blocks packaging. Keep using the wrapper script so the gates
run. The GitHub workflow runs dependency checks on pushes, pull requests and
Mondays after it is pushed to a repository with Actions enabled.

For the optional GPU test, place the [upstream test model](https://huggingface.co/ggml-org-dev/stories15M/resolve/main/stories15M.gguf)
at `results/stories15M.gguf`. Run `node scripts/test-inference.mjs` on a
Windows PC with an NVIDIA GPU. It verifies the upstream SHA-256, uses
loopback and temporary settings, loads the model, generates tokens and
unloads in local and RPC modes. Add `--browser` with Playwright available
and Edge installed to verify sign-in and chat rendering.
