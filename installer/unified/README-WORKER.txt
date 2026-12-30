GPUmates Worker role
====================

Open Start Menu > GPUmates Worker > Start GPUmates Worker after every reboot.
Keep both visible windows open while sharing this GPU. The RPC window provides
compute on TCP 50052; the telemetry window reports read-only status on TCP
9835. Closing either window stops that function.

The first telemetry start asks for the AgentKey generated on PC1. Windows DPAPI
protects it for the signed-in user and links it to the main PC's address.
If the address changes, or if your previous key was saved without a PC
address, enter the main PC's AgentKey once when prompted.

If compute is online but GPU readings are missing after changing groups:
1. Stop both worker windows with Ctrl+C.
2. In Start Menu > GPUmates Worker, choose Forget saved AgentKey using the same
   Windows account that runs the worker.
3. Start GPUmates Worker again and enter the new PC1's AgentKey in the telemetry
   window. This is separate from the dashboard and chat keys.
4. Have the new PC1 owner add or verify this worker's name and current IP under
   GPUmates Coordinator > Devices > Add worker. Check compute and monitoring.

Use Forget saved AgentKey if PC1 changes its key or a new PC takes its IP.

Before updating, finish jobs and save edits. When you choose Install,
Setup 0.4.4 closes the RPC and telemetry windows on this PC. If the main
PC is connected over RPC, Setup asks for confirmation first.

To change PC1's address, run Setup, select Keep my role and settings,
and check Edit settings. Enter PC1's new IP and dashboard port, then verify
the worker's own IP. Leave Start GPUmates Worker now selected.

To make this worker a main PC, choose Change this PC's role in Setup
and confirm this PC's own address and ports. The switch
removes worker configuration, logs and the uninstalling user's AgentKey.
Cached tensors remain on disk. Clear them before switching if needed.

The complete GGUF model remains on PC1.
When caching is enabled, the worker keeps its assigned tensor data
under %LOCALAPPDATA%\GPUmates\Worker\TensorCache\b13810\rpc so repeated model loads avoid another full
network transfer.
Disabling caching keeps existing files. Use GPUmates Worker Cache Settings >
Clear cache to delete them explicitly.

Open GPUmates Worker Status to check the PC's current address and ports.
Enter S to start missing services, then R to refresh. Enter C to copy just the
worker name and IP. On the main PC, paste that line into the worker name
field under GPUmates Coordinator > Devices > Add worker. The main PC owner
can grant chat or monitoring access separately under Sharing.

Start Menu shortcuts:

* Start GPUmates Worker
* GPUmates Worker Status
* GPUmates Worker Cache Settings
* Open GPU Dashboard
* Forget saved AgentKey

Versions 0.4.1 through 0.4.4 use the same RPC protocol. Upgrade older PCs
before running jobs. The b10488 cache is left untouched.
The RPC worker accepts only the main PC's IP. Use a trusted private LAN
and never port-forward GPUmates ports.
