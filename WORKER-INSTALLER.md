# GPUmates unified installer: Worker role

The preview installer packages the llama.cpp CUDA/RPC runtime, monitoring agent,
restricted Windows Firewall setup, configuration validation, and Start Menu
shortcuts into one offline EXE.

## Requirements

- Windows 11 x64
- a current NVIDIA driver and a visible NVIDIA GPU
- Microsoft Visual C++ v14 x64 runtime (Setup checks this prerequisite)
- a trusted private LAN
- a fixed/DHCP-reserved RFC1918 address for the worker and coordinator
- the coordinator's GPUmates AgentKey for first telemetry start

Workers on 0.4.1 through 0.4.3 remain compatible with 0.4.4. Upgrade workers
older than 0.4.1 first for RPC compatibility.

## Update or repurpose a PC

Finish jobs and save edits before updating. You can leave the worker running.
When you choose **Install**, Setup [closes the RPC and telemetry windows](UNIFIED-INSTALLER.md#automatic-shutdown)
on this PC. If Setup detects an RPC connection, it asks before disconnecting
the main PC. Wait for any jobs to finish before continuing.

- **Keep my role and settings** updates a worker with its saved addresses,
  dashboard port and cache preference. To connect to a different main PC,
  check **Edit settings** in Setup and enter that PC's IP and
  dashboard port.
- **Change this PC's role** converts a former main PC to a GPU worker or
  a worker to a main PC. Review the
  [role change and data retention steps](UNIFIED-INSTALLER.md#change-this-pcs-role)
  before confirming. A former main PC joining a cluster needs the new main
  PC's AgentKey for monitoring.

## Install a worker

1. Copy `dist\installer\GPUmates-Setup-0.4.4.exe` to the worker PC.
2. Verify the adjacent SHA-256 file after transfer.
3. Double-click the EXE normally; Setup requests Administrator permission.
4. Choose **GPU Worker**, then enter a worker name, the coordinator/PC1 IPv4,
   this worker's detected private IPv4 and PC1's dashboard port.
5. Leave **Enable persistent worker tensor cache** selected for faster repeat
   loads on a trusted worker.
6. Leave **Start GPUmates Worker now** selected.

Setup installs under `C:\Program Files\GPUmates\Worker`, keeps non-secret
configuration under `C:\ProgramData\GPUmates\Worker`, and recreates two
inbound rules restricted to the exact coordinator IP and local ports.

On first monitoring start, paste the shared AgentKey. It is protected for that
Windows user with Windows DPAPI; it is not stored in configuration, installer
logs, shortcut arguments, or the registry. GPUmates associates it with the
configured Coordinator IP and reuses it only for that IP. A different IP or a
key saved without an IP prompts again. Use the **Forget saved AgentKey**
shortcut to remove it.

The PC owner explicitly starts two visible windows from **Start GPUmates
Worker** and can stop either with `Ctrl+C`. No hidden service or automatic
startup is installed. Setup shows a **Enable persistent worker tensor cache**
option, enabled by default for faster repeat loads. It stores only the tensor
data assigned to this worker rather than copying the complete GGUF, and keeps
that raw model data after unload or restart. Clear or disable it later with
**GPUmates Worker Cache
Settings** in the Start Menu; restart the RPC worker after changing the setting.

The cache is stored under
`%LOCALAPPDATA%\GPUmates\Worker\TensorCache\b13810\rpc`. It may use
several gigabytes and has no automatic size quota in the bundled llama.cpp
runtime. Disabling caching prevents new cache use but deliberately keeps files
that already exist; use **GPUmates Worker Cache Settings -> Clear cache** to
remove them. Disable it during Setup if this PC is not trusted to retain raw
model tensor data.

## Register it on PC1

The worker installer does not remotely modify PC1. Tell the coordinator owner
the worker name and IP. In PC1's **GPUmates Coordinator** Control Center:

1. In **Devices → Add worker**, enter the name and fixed IP or paste the
   details copied with **C** in **GPUmates Worker Status**.
2. Check that **Compute (RPC)** shows **Available**. On the worker,
   **GPUmates Worker Status** offers **S** to start missing services,
   **R** to refresh and **T** to open cache settings.
3. For browser access, check the relevant permissions in **Sharing** and
   choose **Apply sharing & firewall**. Approve the Windows prompt.
4. Start or restart the model router so the selected worker joins inference.

Browser-only clients install nothing and go only into the Sharing lists. The
equivalent registration command remains available for source-checkout
troubleshooting:

```powershell
& '.\scripts\Register-WorkerOnCoordinator.ps1' -WorkerIP 172.25.50.60 -NodeName 'PC3'
```

The script validates the address, backs up and updates
`config\telemetry-nodes.json`, preserves the complete dashboard client list,
and prints the exact multi-worker router and Administrator firewall commands.
The dashboard picks up registration changes on its next refresh.

For example, two workers use one line on PC1:

```powershell
& '.\scripts\Start-ModelRouter.ps1' -WorkerIP 172.25.50.49,172.25.50.60 -ListenHost 172.25.50.14 -ApiKey $env:GPUMATES_LLAMA_API_KEY
```

Every listed RPC worker must be running before the router starts.

## Change coordinator or replace a saved AgentKey

Version 0.3.3 and earlier could reuse a saved AgentKey after you changed the
Coordinator IP during Setup. RPC compute does not use that key, so it can show
**ONLINE** while telemetry authentication fails and the dashboard cannot read
your GPU. The **GPUmates Worker Status** shortcut also checks local listening
ports; that does not confirm the Coordinator can authenticate to telemetry.

To fix an existing worker without waiting for an upgrade:

1. Stop both visible worker windows with `Ctrl+C`.
2. Open **Start menu -> GPUmates Worker -> Forget saved AgentKey** using the
   same Windows account that runs the worker. If version 0.3.3 reports a
   `Confirm` argument error, run the workaround below in that shortcut's
   PowerShell window.
3. Choose **Start GPUmates Worker** and enter the new Coordinator's **AgentKey**
   in the telemetry window. Use its AgentKey, separate from the DashboardKey
   used in a browser and the Llama API key used for chat.
4. On the new Coordinator, add or verify this worker's name and current IP under
   **Devices → Add worker**. Confirm both **Compute** and **Monitoring**
   are **ONLINE**.

The version 0.3.3 shortcut workaround is this direct command. Adjust the path
if you chose a different installation folder, then continue with step 3:

```powershell
& 'C:\Program Files\GPUmates\Worker\scripts\Clear-WorkerAgentKey.ps1'
```

Since version 0.4.1, workers prompt automatically when the configured
Coordinator IP changes. That release also fixed the **Forget saved AgentKey**
shortcut's `Confirm` argument error.
The first telemetry start after upgrading from an older saved key also asks
once because that key has no Coordinator IP association. Replacing the main
PC at the same IP or rotating its AgentKey still requires **Forget saved
AgentKey** followed by a worker restart.

If telemetry remains offline, confirm Setup has the new Coordinator's IP and
this worker's current IP. Rerun Worker Setup with those addresses to recreate
the RPC (TCP 50052) and telemetry (TCP 9835) inbound rules for the new
Coordinator. Keep both worker windows open. PC1's **Sharing** rules control
browser access to chat and the dashboard; the worker's rules control PC1's
access to compute and telemetry.

## Security and signing

The RPC protocol remains experimental, unencrypted, and unauthenticated. Never
port-forward its ports. The exact-IP firewall rule is the security boundary;
telemetry additionally requires the AgentKey.

Version `0.4.4` is not Authenticode-signed, so Windows SmartScreen may display
**Unknown publisher**. Verify the SHA-256 checksum. A trusted code-signing
certificate is needed before distributing this as a polished public installer.

Uninstall stops this installed worker, removes its two firewall rules, config,
logs, and the DPAPI AgentKey belonging to the Windows account running the
uninstaller. If several Windows accounts used monitoring, each should run the
**Forget saved AgentKey** shortcut before uninstalling.

## Rebuild

With Inno Setup 6 installed:

```powershell
& '.\installer\unified\Build-UnifiedInstaller.ps1'
```

The reproducible source is `installer\unified\GPUmatesUnified.iss`.
