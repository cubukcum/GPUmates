GPUmates Worker role
====================

Open Start Menu > GPUmates Worker > Start GPUmates Worker after every reboot.
Keep both visible windows open while sharing this GPU. The RPC window provides
compute on TCP 50052; the telemetry window reports read-only status on TCP
9835. Closing either window stops that function.

The first telemetry start asks for the AgentKey generated on PC1. Windows DPAPI
protects it for the signed-in user. The complete GGUF model remains on PC1.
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

Use version 0.4.1 on every GPU PC. The b10488 cache is left untouched.
The RPC worker accepts only the main PC's IP. If it changes, rerun Setup on
this worker. Use a trusted private LAN and never port-forward GPUmates ports.
