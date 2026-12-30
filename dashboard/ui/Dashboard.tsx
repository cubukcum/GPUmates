"use client";

import { memo, useEffect, useState } from "react";
import {
  addSample, filterDevices, gpuId, issueText, needsAttention, readCluster, summarize,
  type Cluster, type Device, type Gpu, type History,
} from "./metrics";

const STORAGE_KEY = "gpumates-dashboard-key";
const HISTORY_LIMIT = 450;
const POLL_MS = 2_000;

type Credentials = { key: string; remember: boolean };
type Reading = { snapshot: Cluster; history: History };

function readKey(): Credentials | null {
  try {
    const saved = localStorage.getItem(STORAGE_KEY);
    if (saved) return { key: saved, remember: true };
    const key = sessionStorage.getItem(STORAGE_KEY);
    if (key) return { key, remember: false };
  } catch { /* Storage can be disabled on managed PCs. */ }
  return null;
}

function saveKey(credentials: Credentials | null) {
  try {
    localStorage.removeItem(STORAGE_KEY);
    sessionStorage.removeItem(STORAGE_KEY);
    if (credentials) {
      const { key, remember } = credentials;
      (remember ? localStorage : sessionStorage).setItem(STORAGE_KEY, key);
    }
  } catch { /* Keep the live session usable without browser storage. */ }
}

function Brand() {
  return (
    <div className="brand">
      <span aria-hidden="true">
        <svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
          <path d="M12 3 2 8l10 5 10-5-10-5ZM2 12l10 5 10-5M2 16l10 5 10-5" />
        </svg>
      </span>
      GPUmates
    </div>
  );
}

function AccessGate({ checking, message, connect }: {
  checking: boolean;
  message: string;
  connect: (credentials: Credentials) => void;
}) {
  const [key, setKey] = useState("");
  const [remember, setRemember] = useState(false);

  return (
    <main className="accessShell">
      <section className="accessCard" aria-labelledby="access-title">
        <header className="row"><Brand /><span className="lan">Private LAN</span></header>
        <h1 id="access-title">Device monitor</h1>
        <p>Enter the DashboardKey from the coordinator to view read-only GPU and PC metrics.</p>
        <form onSubmit={(event) => {
          event.preventDefault();
          if (key.trim()) connect({ key: key.trim(), remember });
        }}>
          <label htmlFor="dashboard-key">Dashboard access key</label>
          <input id="dashboard-key" type="password" value={key} onChange={(event) => setKey(event.target.value)}
            autoComplete="current-password" placeholder="Paste access key" disabled={checking} required />
          <label className="remember">
            <input type="checkbox" checked={remember} onChange={(event) => setRemember(event.target.checked)} />
            Remember on this browser
          </label>
          {message && <p className="notice" role="alert">{message}</p>}
          <button className="primary" disabled={!key.trim() || checking}>{checking ? "Connecting…" : "Connect"}</button>
        </form>
      </section>
    </main>
  );
}

const measure = (value: number | null | undefined, unit: string) =>
  value == null || !Number.isFinite(value) ? "—" : `${Math.round(value)}${unit}`;

const memory = (mib: number | null) => mib == null ? "—" : (mib / 1024).toFixed(1);

function rate(bytes: number | null | undefined) {
  if (bytes == null) return "—";
  if (bytes >= 1024 ** 3) return `${(bytes / 1024 ** 3).toFixed(1)} GiB/s`;
  if (bytes >= 1024 ** 2) return `${(bytes / 1024 ** 2).toFixed(1)} MiB/s`;
  if (bytes >= 1024) return `${Math.round(bytes / 1024)} KiB/s`;
  return `${Math.round(bytes)} B/s`;
}

const Sparkline = memo(function Sparkline({ values }: { values?: number[] }) {
  if (!values?.length) return null;
  const series = values.length === 1 ? [values[0], values[0]] : values;
  const points = series.map((load, index) =>
    `${index * 200 / (series.length - 1)},${38 - Math.max(0, Math.min(100, load)) * 0.36}`
  ).join(" ");
  return (
    <svg className="spark" viewBox="0 0 200 40" preserveAspectRatio="none" role="img" aria-label="Recent GPU load">
      <path d={`M0 40 L${points} L200 40 Z`} fill="currentColor" opacity=".10" />
      <polyline points={points} stroke="currentColor" fill="none" strokeWidth="1.7" strokeLinejoin="round" vectorEffect="non-scaling-stroke" />
    </svg>
  );
});

function GpuRow({ gpu, samples }: { gpu: Gpu; samples?: number[] }) {
  const { memoryUsedMiB: used, memoryTotalMiB: total } = gpu;
  return (
    <section className="gpuRow">
      <h3><span>GPU {gpu.index}</span>{gpu.name}</h3>
      <div className="meters">
        <div>
          <div className="row"><span>Load</span><strong>{measure(gpu.utilizationPct, "%")}</strong></div>
          <div className="chart"><Sparkline values={samples} /></div>
        </div>
        <div>
          <div className="row"><span>VRAM</span><strong>{memory(used)} / {memory(total)} GiB</strong></div>
          <div className="bar">
            {used != null && total != null && total > 0 &&
              <i style={{ width: `${Math.min(100, used / total * 100)}%` }} />}
          </div>
        </div>
      </div>
      <div className="stats">
        <span>Temp <strong>{measure(gpu.temperatureC, " °C")}</strong></span>
        <span>Power <strong>{measure(gpu.powerDrawW, " W")}</strong></span>
        <span>Fan <strong>{measure(gpu.fanPct, "%")}</strong></span>
      </div>
    </section>
  );
}

function DeviceCard({ device, history }: { device: Device; history: History }) {
  const { node, online, gpu, system } = device;
  const ram = system?.memoryTotalBytes && system.memoryUsedBytes != null
    ? system.memoryUsedBytes / system.memoryTotalBytes * 100 : null;
  const issue = needsAttention(device);
  return (
    <article className="device">
      <header className="row">
        <div>
          <h2>{node.name}</h2>
          <span className="identity">{node.role === "coordinator" ? "Coordinator" : "Worker"} · {node.ip}</span>
        </div>
        <span className={`badge${issue ? " warning" : ""}`}>{!online ? "Offline" : issue ? "No GPU" : "Online"}</span>
      </header>
      {issue ? <p className="notice">{issueText(device)}</p> :
        gpu.map((card) => {
          const id = gpuId(device, card);
          return <GpuRow key={id} gpu={card} samples={history[id]} />;
        })}
      {online && system && <footer className="stats">
        <span>CPU <strong>{measure(system.cpuUtilizationPct, "%")}</strong></span>
        <span>RAM <strong>{measure(ram, "%")}</strong></span>
        <span title="Download">↓ <strong>{rate(system.networkRxBytesPerSec)}</strong></span>
        <span title="Upload">↑ <strong>{rate(system.networkTxBytesPerSec)}</strong></span>
      </footer>}
    </article>
  );
}

function Monitor({ reading, message, lock, retry }: {
  reading: Reading; message: string; lock: () => void; retry: () => void;
}) {
  const [query, setQuery] = useState("");
  const [issuesOnly, setIssuesOnly] = useState(false);
  const { snapshot, history } = reading;
  const { nodes } = snapshot;
  const summary = summarize(snapshot);
  const issues = nodes.filter(needsAttention).length;
  const devices = filterDevices(nodes, query, issuesOnly);
  const updated = new Date(snapshot.timestamp).toLocaleTimeString();

  return (
    <main className="shell">
      <header className="topbar row">
        <Brand />
        <div className="actions">
          <button onClick={lock} title="Forget the dashboard key on this browser">Lock</button>
          {summary.chat && <a className="primary" href={summary.chat} target="_blank" rel="noreferrer">Open chat ↗</a>}
        </div>
      </header>
      <div className="heading row">
        <h1>Device monitor</h1>
        <span className="updated">{message ? "Last sample" : "Updated"} {updated}</span>
      </div>
      {message && <div className="notice row" role="alert"><span>{message} Showing the last readings.</span><button onClick={retry}>Retry now</button></div>}
      <section className="summary" aria-label="Cluster summary">
        <div><span>PCs online</span><strong>{summary.online} <small>/ {nodes.length}</small></strong></div>
        <div><span>GPU load · {summary.gpuCount} GPU{summary.gpuCount !== 1 && "s"}</span><strong>{measure(summary.load, "%")}</strong></div>
        <div><span>VRAM used</span><strong>{memory(summary.used)} <small>/ {memory(summary.total)} GiB</small></strong></div>
        <div><span>Model</span><strong className="model" title={summary.model}>{summary.model}</strong>
          {summary.speed != null && <small>{summary.speed.toFixed(1)} tok/s</small>}</div>
      </section>
      <div className="toolbar row">
        <div className="filters" role="group" aria-label="Telemetry status">
          <button aria-pressed={!issuesOnly} onClick={() => setIssuesOnly(false)}>All devices ({nodes.length})</button>
          <button aria-pressed={issuesOnly} onClick={() => setIssuesOnly(true)}>Needs attention ({issues})</button>
        </div>
        <input type="search" placeholder="Find a PC, IP or GPU" aria-label="Find a PC, IP or GPU" value={query} onChange={(event) => setQuery(event.target.value)} />
      </div>
      <section className="deviceGrid" aria-label="Devices">
        {devices.map((device) => <DeviceCard key={device.node.ip} device={device} history={history} />)}
        {!devices.length && <div className="empty">
          <span>{query.trim() ? "No matching devices." : issuesOnly ? "All devices are reporting GPU metrics." : "No devices configured."}</span>
          {(query || issuesOnly) && <button onClick={() => { setQuery(""); setIssuesOnly(false); }}>Show all devices</button>}
        </div>}
      </section>
      <footer className="hint">Read-only telemetry · Online means the PC is reporting metrics. Check RPC availability in the Control Center.</footer>
    </main>
  );
}

export default function Dashboard() {
  // Undefined restores this browser's saved credentials once. Null means explicitly locked.
  const [credentials, setCredentials] = useState<Credentials | null>();
  const [reading, setReading] = useState<Reading | null>(null);
  const [message, setMessage] = useState("");
  const [attempt, setAttempt] = useState(0);

  function lock(reason = "") {
    saveKey(null);
    setCredentials(null);
    setReading(null);
    setMessage(reason);
  }

  useEffect(() => {
    if (credentials === null) return;
    const session = credentials ?? readKey();
    if (!session) return;
    const { key } = session;
    let stopped = false;
    let failures = 0;
    let timer: number | undefined;
    let pending: AbortController | null = null;
    let shouldSave = !!credentials;

    async function poll() {
      if (stopped || document.hidden || pending) return;
      window.clearTimeout(timer);
      const controller = new AbortController();
      pending = controller;
      const timeout = window.setTimeout(() => controller.abort(), 12_000);
      try {
        const response = await fetch("/api/v1/cluster", {
          headers: { "X-GPUmates-Key": key }, cache: "no-store", signal: controller.signal,
        });
        if (stopped) return;
        if (response.status === 401 || response.status === 403) {
          stopped = true;
          lock(response.status === 401 ? "Check your DashboardKey and try again." :
            "This PC is not allowed. Check dashboard access under Sharing on the coordinator.");
          return;
        }
        if (!response.ok) throw new Error("Dashboard unavailable");
        const next = readCluster(await response.json());
        if (stopped) return;
        if (shouldSave) { saveKey(session); shouldSave = false; }
        setReading((previous) => previous?.snapshot.timestamp === next.timestamp ? previous : {
          snapshot: next, history: addSample(previous?.history ?? {}, next, HISTORY_LIMIT),
        });
        failures = 0;
        setMessage("");
      } catch {
        if (!stopped) {
          failures++;
          setMessage("Dashboard unavailable. Retrying automatically.");
        }
      } finally {
        window.clearTimeout(timeout);
        pending = null;
        if (!stopped && !document.hidden) {
          timer = window.setTimeout(poll, POLL_MS * 2 ** Math.min(failures, 3));
        }
      }
    }

    const resume = () => { if (!document.hidden) void poll(); };
    resume();
    document.addEventListener("visibilitychange", resume);
    return () => {
      stopped = true;
      pending?.abort();
      window.clearTimeout(timer);
      document.removeEventListener("visibilitychange", resume);
    };
  }, [credentials, attempt]);

  if (!reading) return <AccessGate checking={!!credentials && !message} message={message}
    connect={(session) => { setMessage(""); setCredentials(session); }} />;
  return <Monitor reading={reading} message={message} lock={() => lock()} retry={() => setAttempt((n) => n + 1)} />;
}
