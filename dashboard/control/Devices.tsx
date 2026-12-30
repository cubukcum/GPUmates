import { useState, type FormEvent } from "react";
import { parseRegistration, sameMembers, validateWorker, vramText, type Device, type Worker, type selectionState } from "./cluster";
import { message, post, type Control } from "./api";
import { Dialog, Icon, State } from "./ui";

function GpuInfo({ device, dashboard, connected = true }: { device: Device; dashboard: boolean; connected?: boolean }) {
  if (!dashboard || !connected || device.telemetryError || !device.gpu?.length) {
    return <span className="sub">{!connected || device.telemetryError ? "Unavailable" : dashboard ? "Awaiting data" : "Dashboard off"}</span>;
  }
  return <div className="gpuList">{device.gpu.map((gpu, index) => <div key={index}>
    <strong title={gpu.name}>{gpu.name.replace(/^NVIDIA (GeForce )?/i, "")}</strong>
    <small>{vramText(gpu)}</small>
  </div>)}</div>;
}

function Troubleshooting({ worker, mainIp }: { worker: Worker; mainIp: string }) {
  const { name, rpcOnline, telemetryOnline, telemetryPort = 9835, telemetryError } = worker;
  const failed = !rpcOnline || !telemetryOnline;
  const needsKey = /401|unauthor|auth|key/i.test(telemetryError ?? "");
  return <div className={failed || telemetryError ? "callout" : "callout good"}>
    <strong>{!rpcOnline ? "GPU connection offline" : !telemetryOnline || telemetryError ? "GPU reachable, monitoring unavailable" : "Both ports are reachable"}</strong>
    {failed && <ol>
      <li>On {name}, open <b>GPUmates Worker Status</b> in Start. Check that the address matches {worker.ip} and the main PC is {mainIp}.</li>
      <li>Choose <b>S · Start missing</b> to start the {rpcOnline ? "telemetry service" : telemetryOnline ? "RPC service" : "services"}. Keep the worker windows open.</li>
      <li>If still offline, check that Windows Firewall permits {mainIp} on TCP {[!rpcOnline && "50052", !telemetryOnline && String(telemetryPort)].filter(Boolean).join(" and ")} on {name}.</li>
    </ol>}
    {telemetryOnline && telemetryError && <p>{telemetryError === "forbidden"
      ? "The worker rejected this PC. Check its saved coordinator address against " + mainIp + "."
      : needsKey
      ? "Check the AgentKey on the worker. Close its telemetry window, choose Forget saved AgentKey, then start telemetry again with the key saved on the main PC."
      : "Check the telemetry window and AgentKey on the worker. Use the dashboard for details."}</p>}
    {rpcOnline && (!telemetryOnline || telemetryError) && <p>You can still select this worker for inference.</p>}
    {!rpcOnline && <p>To run without {name}, choose <b>Select available</b> on Devices.</p>}
    {!failed && !telemetryError && <p>RPC uses TCP 50052. Monitoring uses TCP {telemetryPort}.</p>}
    {(worker.gpu?.length ?? 0) > 1 && <p>The worker shares CUDA0. Monitoring shows all installed GPUs.</p>}
  </div>;
}

function WorkerDialog({ control, worker, close, saved }: {
  control: Control; worker?: Worker; close: () => void; saved: (newIp?: string) => void;
}) {
  const { status, run, pending, refresh, checking, problem } = control;
  const [draft, setDraft] = useState({ name: worker?.name ?? "", ip: worker?.ip ?? "" });
  const [error, setError] = useState("");
  const [copied, setCopied] = useState(false);
  const busy = Boolean(pending);
  const { name, ip } = { name: draft.name.trim(), ip: draft.ip.trim() };
  const unchanged = worker && worker.ip === ip && worker.name === name;
  const shared = worker && [...status.sharing.chatClientIps, ...status.sharing.dashboardClientIps].includes(worker.ip);
  const save = async (event: FormEvent) => {
    event.preventDefault();
    const validation = validateWorker({ name, ip }, status, worker?.ip);
    if (validation) return setError(validation);
    setError("");
    try {
      const result = await run("Saving worker", () => worker
        ? post("workers/update", { originalIp: worker.ip, name, ip })
        : post("workers/add", { name, ip }), undefined, true);
      if (result) saved(ip);
    } catch (err) { setError(message(err)); }
  };
  const remove = async () => {
    if (!worker || !window.confirm(`Remove ${worker.name} (${worker.ip}) from this list? The remote PC will stay installed.${shared ? " Review this IP in Sharing to revoke access." : ""}`)) return;
    try {
      if (await run("Removing worker", () => post("workers/remove", { ip: worker.ip }), undefined, true)) saved();
    } catch (err) { setError(message(err)); }
  };
  return <Dialog title={worker ? worker.name : "Add worker"} busy={busy} onClose={close}>
    {worker ? <>
      <Troubleshooting worker={worker} mainIp={status.coordinator.ip} />
      <div className="row between">
        <small>{problem || "Checked " + control.updated?.toLocaleTimeString()}</small>
        <button disabled={checking || busy} onClick={() => void refresh(true)}><Icon name="refresh" />{checking ? "Checking…" : "Check again"}</button>
      </div>
    </> : <>
      <p>Run GPUmates Setup as a GPU Worker on the other PC. Use this main PC address during setup.</p>
      <div className="row between box"><code>{status.coordinator.ip}</code>
        <button onClick={async () => {
          try { await navigator.clipboard.writeText(status.coordinator.ip); setCopied(true); }
          catch { setError("Select and copy the main PC address manually."); }
        }}><Icon name="copy" />{copied ? "Copied" : "Copy IP"}</button>
      </div>
      <p>Type the worker details or paste the line copied from <b>GPUmates Worker Status</b> into the name field.</p>
    </>}
    <form onSubmit={save} className="stack">
      <fieldset className="fields" disabled={busy}>
        <label>Worker name<input required maxLength={64} placeholder="Studio PC" value={draft.name}
          onPaste={(event) => {
            const parsed = parseRegistration(event.clipboardData.getData("text"));
            if (parsed) { event.preventDefault(); setDraft(parsed); setError(""); }
          }}
          onChange={(event) => setDraft({ ...draft, name: event.target.value })} /></label>
        <label>Private IPv4 address<input required placeholder="192.168.1.52" inputMode="decimal" value={draft.ip}
          onChange={(event) => setDraft({ ...draft, ip: event.target.value })} /></label>
      </fieldset>
      {worker && <small>Changes affect the main PC’s list only. Update the worker itself in Setup.</small>}
      {shared && <p className="callout">This address is in Sharing. After changing or removing it, review the old address there.</p>}
      {error && <p role="alert" className="bad">{error}</p>}
      <footer className="row">
        {worker && <button type="button" className="danger" disabled={busy || Boolean(problem)} onClick={remove}>Remove</button>}
        <button className="push" type="button" disabled={busy} onClick={close}>Cancel</button>
        <button className="primary" disabled={busy || Boolean(problem) || unchanged}>{pending ? pending + "…" : worker ? "Save changes" : "Add worker"}</button>
      </footer>
    </form>
  </Dialog>;
}

export function Devices({ control, selection, select, restart, canStart }: {
  control: Control; selection: ReturnType<typeof selectionState>; select: (ips: string[] | null) => void;
  restart: () => void; canStart: boolean;
}) {
  const { status, pending, run, problem } = control;
  const { workers, coordinator, services: { router, dashboard } } = status;
  const { selected, available, blocked, changed, needsRestart } = selection;
  const [editing, edit] = useState<string | null>(null);
  const worker = workers.find((item) => item.ip === editing);
  const locked = Boolean(pending || problem);
  const saveSelection = async () => {
    if (await run("Saving selection", () => post("settings/save", { selectedWorkerIps: selected }), "Worker selection saved.")) select(null);
  };
  const active = router.running ? router.workerIps : null;
  const activeNames = active?.map((ip) => workers.find((w) => w.ip === ip)?.name ?? ip);
  const selectedText = selected.length ? `Main PC + ${selected.length} worker${selected.length === 1 ? "" : "s"}` : "Main PC only";
  const offline = blocked.map((w) => w.name).join(", ");
  return <>
    <header className="pageTitle row between">
      <div><h1>Devices</h1><p>{workers.length ? `${available.length} of ${workers.length} worker${workers.length === 1 ? "" : "s"} available for inference` : "The main PC can run models on its own."}</p></div>
      <button className="primary" disabled={locked} onClick={() => edit("new")}><Icon name="plus" />Add worker</button>
    </header>

    <section className="panel devices" aria-label="GPU selection">
      <div className="toolbar row between">
        <h2>GPU selection</h2>
        {workers.length > 0 && <div className="row">
          <button disabled={locked || sameMembers(available, selected)} onClick={() => select(available)}>
            <Icon name="check" />Select available
          </button>
          <button disabled={locked || selected.length === 0} onClick={() => select([])}>Main PC only</button>
        </div>}
      </div>
      <table aria-label="Cluster devices">
        <thead><tr><th scope="col">Use</th><th scope="col">Device</th><th scope="col">GPU &amp; memory</th>
          <th scope="col">Compute <span>(RPC)</span></th><th scope="col">Monitoring</th><th scope="col"><span className="sr">Actions</span></th>
        </tr></thead>
        <tbody>
          <tr>
            <td><Icon name="lock" /></td>
            <th scope="row"><div className="identity"><Icon name="monitor" size={21} />
              <div><strong>{coordinator.name}</strong> <span className="tag">Main PC</span><code>{coordinator.ip}</code></div></div>
            </th>
            <td><GpuInfo device={coordinator} dashboard={dashboard.running} /></td>
            <td data-label="Compute"><State tone="ok">Local</State></td>
            <td data-label="Monitoring"><State tone={coordinator.telemetryError ? "warn" : dashboard.running ? "ok" : ""}>
              {coordinator.telemetryError ? "Unavailable" : dashboard.running ? "Running" : "Stopped"}
            </State></td>
            <td><span className="sub">Always used</span></td>
          </tr>
          {workers.map((w) => {
            const checked = selected.includes(w.ip);
            const issue = !w.rpcOnline || !w.telemetryOnline || Boolean(w.telemetryError);
            return <tr key={w.ip}>
              <td><input type="checkbox" aria-label={`Use ${w.name} on next router start`} checked={checked} disabled={locked}
                onChange={() => select(checked ? selected.filter((ip) => ip !== w.ip) : [...selected, w.ip])} /></td>
              <th scope="row"><div className="identity"><Icon name="server" size={21} />
                <div><strong>{w.name}</strong><code>{w.ip}</code></div></div>
              </th>
              <td><GpuInfo device={w} dashboard={dashboard.running} connected={w.telemetryOnline} /></td>
              <td data-label="Compute"><State tone={w.rpcOnline ? "ok" : "bad"}>{w.rpcOnline ? "Available" : "Offline"}</State></td>
              <td data-label="Monitoring"><State tone={!w.telemetryOnline || w.telemetryError ? "warn" : "ok"}>
                {!w.telemetryOnline ? "Offline" : w.telemetryError ? "Check agent" : w.gpu?.length && dashboard.running ? "Live" : "Port open"}
              </State></td>
              <td><button className={issue ? "attention" : "quiet"} aria-label={`${issue ? "Troubleshoot" : "Manage"} ${w.name}`}
                onClick={() => edit(w.ip)} disabled={Boolean(pending)}>{issue ? "Troubleshoot" : "Manage"}<Icon name="arrow" size={14} /></button></td>
            </tr>;
          })}
        </tbody>
      </table>
      <footer className="row between">
        <div aria-live="polite">
          <strong>{selectedText}</strong>{changed && <span className="tag unsaved">Unsaved</span>}
          {needsRestart ? <small>Router currently uses the main PC{activeNames?.length ? " + " + activeNames.join(", ") : " only"}. Restart to switch.</small>
            : <small>{router.running && !active ? "Selection applies on the next router start." : router.running ? "Matches the running router." : "Used when the model router starts."}</small>}
        </div>
        <div className="row">
          {changed && <><button disabled={locked} className="quiet" onClick={() => select(null)}>Undo</button>
            <button disabled={locked} onClick={saveSelection}>Save selection</button></>}
          {needsRestart && <button className="primary" disabled={locked || !canStart} onClick={restart}><Icon name="refresh" />Restart router</button>}
        </div>
      </footer>
      {blocked.length > 0 && <div className="warning row">
        <Icon name="alert" size={19} />
        <span><b>{offline}</b> {blocked.length === 1 ? "is" : "are"} offline. Choose <b>Select available</b> to start without {blocked.length === 1 ? "this worker" : "these workers"}, or troubleshoot the connection.</span>
      </div>}
    </section>
    {(worker || editing === "new") && <WorkerDialog control={control} worker={worker} close={() => edit(null)} saved={(newIp) => {
      if (changed) {
        const next = selected.filter((ip) => ip !== worker?.ip);
        if (newIp && (!worker || selected.includes(worker.ip))) next.push(newIp);
        select(next);
      }
      edit(null);
    }} />}
  </>;
}
