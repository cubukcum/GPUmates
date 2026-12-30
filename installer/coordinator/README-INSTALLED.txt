GPUmates Coordinator
====================

Open "GPUmates Coordinator" from the Start menu or desktop. It starts a
local-only control service and opens the selected port (8091 by default).
Use the shortcut once per browser profile each time the Control Center
starts. With site storage enabled you can refresh the page or reopen the
same address from a bookmark while the Control Center is running. Use the
shortcut again after clearing site data or restarting the Control Center.
The page removes the token from the address and uses no session cookies.

Workers on 0.4.1 through 0.4.3 remain compatible. Upgrade older workers first.

Before updating this PC, finish jobs and save edits. Choose Keep my role
and settings in unified Setup. Check Edit settings to change ports.
When you choose Install, Setup 0.4.4 stops GPUmates on this PC and leaves
your browser open. Use the new Control Center tab after the update.
If needed, open GPUmates Coordinator from Start. Reload your model.

To make this PC a GPU Worker instead, choose Change this PC's role.
Enter the new main PC's address and dashboard port. Your old settings
and protected keys stay on this PC. Copy any GGUF files you need on
the new main PC separately.

Open Devices to see the main PC and its workers. Select available chooses
workers that answer on RPC, even when their monitoring service is down.
Main PC only clears all remote selections. Start the dashboard for GPU
names and memory. Use Manage or Troubleshoot to edit a name or address.
On the worker itself, open GPUmates Worker Status and enter S to start
missing services. The coordinator does not start remote programs.

Add a local GGUF file in Models with the router stopped. Start all on Devices
and choose Load in Models. Save selection stores the workers for the next
start. Restart router changes an active selection and unloads the model.
Only allow trusted viewer IPs under Sharing. Adding or removing a worker
does not change the viewer lists.

PC1 needs Windows 11 x64, a current NVIDIA driver, a usable NVIDIA GPU, and
the Microsoft Visual C++ v14 x64 runtime. GGUF model files are not bundled.

Setup lets you choose the chat, dashboard, and Control Center ports. The
administration page stays on 127.0.0.1 (default port 8091). Other PCs receive
the model UI (default port 8080) and/or read-only dashboard (default port 8090)
when PC1 explicitly allows their fixed IP through Sharing. Use the URLs shown
in the Control Center. After changing ports in Setup, apply Sharing & firewall
again to update the rules. All port examples in this guide use the defaults.

On first run, generate three keys under Settings. Save them in a
password manager before leaving the screen. Give the AgentKey only to worker
telemetry users, the DashboardKey to dashboard viewers, and the llama API key
to approved model users.

The launcher and managed services are not Windows services. After signing in
or rebooting PC1, open GPUmates Coordinator from the Start menu or desktop.
You do not need to run any PowerShell commands.

Never port-forward TCP 50052, 9835, 8080, 8090, or 8091.
