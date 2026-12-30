import React, { useState } from "react";
import { createRoot } from "react-dom/client";
import { useControl, post, type Control } from "./api";
import { sameMembers, selectionState } from "./cluster";
import { Devices } from "./Devices";
import { Settings, Sharing } from "./Preferences";
import { Models } from "./Models";
import { Brand, Icon, OpenLink, State } from "./ui";
import "./styles.css";

const pages = { devices: "Devices", models: "Models", sharing: "Sharing", settings: "Settings" } as const;
type Page = keyof typeof pages;

function Workspace({ control }: { control: Control }) {
  const { status, pending, run, problem, updated, checking, refresh, notify, notice } = control;
  const { services: { router, dashboard }, setup, models, workers, settings } = status;
  const [page, changePage] = useState<Page>("devices");
  const [draft, setDraft] = useState<string[] | null>(null);
  const select = (ips: string[] | null) => {
    const saved = workers.filter((w) => w.selected).map((w) => w.ip);
    setDraft(ips && !sameMembers(saved, ips) ? ips : null);
  };
  const [dark, setDark] = useState(() => {
    try { return localStorage.getItem("gpumates-theme") === "dark"; } catch { return false; }
  });
  const locked = Boolean(pending || problem);
  const selection = selectionState(workers, draft, router.running ? router.workerIps : null);
  const hasModels = models.some((model) => model.exists);
  const ready = setup.complete && hasModels && !selection.blocked.length && router.state !== "conflict";
  const canStartDashboard = setup.complete && dashboard.state !== "conflict";
  const running = router.running || dashboard.running;
  const allRunning = router.running && dashboard.running;
  const activeModel = router.activeModel || models.find((model) => model.status === "loaded")?.id;
  const startRouter = async () => {
    const result = await post("router/start", { workerIps: selection.selected });
    select(null);
    return result;
  };
  const start = () => void run("Starting router", startRouter);
  const stop = () => {
    if (window.confirm("Stop the model router? This interrupts inference and unloads the current model.")) {
      void run("Stopping router", () => post("router/stop"));
    }
  };
  const restart = () => {
    if (!window.confirm("Switch to the selected devices now? The router will stop, interrupt inference and unload the current model. Load the model again after restarting.")) return;
    void run("Restarting router", async () => {
      await post("router/stop");
      return startRouter();
    }, "Router restarted. Load a model in Models.");
  };
  const startAll = () => void run("Starting services", async () => {
    if (!router.running) await startRouter();
    if (!dashboard.running) await post("dashboard/start");
    return {};
  }, "Router and dashboard started.");
  const stopAll = () => {
    if (!window.confirm("Stop the router and dashboard? This interrupts inference and monitoring. Worker PCs will stay running.")) return;
    void run("Stopping services", async () => {
      if (router.running) await post("router/stop");
      if (dashboard.running) await post("dashboard/stop");
      return {};
    }, "Services stopped.");
  };
  const navigate = (next: Page) => {
    changePage(next);
    window.scrollTo(0, 0);
  };

  return <div className={dark ? "app dark" : "app"}>
    <header className="topbar">
      <div className="wrap row">
        <Brand />
        <nav aria-label="Control Center">
          {(Object.keys(pages) as Page[]).map((key) => <button key={key} aria-current={key === page ? "page" : undefined}
            onClick={() => navigate(key)}><Icon name={key} />{pages[key]}{key === "devices" && selection.changed && <span className="dot" title="Unsaved selection" />}</button>)}
        </nav>
        <div className="push row utilities">
          <small>{problem ? "Last seen" : "Checked"} {updated?.toLocaleTimeString()}</small>
          <button className="icon" title="Refresh device status" aria-label="Refresh device status" onClick={() => void refresh(true)} disabled={checking || Boolean(pending)}>
            <Icon name="refresh" /></button>
          <button className="icon" aria-label="Dark mode" aria-pressed={dark} onClick={() => {
            setDark(!dark);
            try { localStorage.setItem("gpumates-theme", dark ? "light" : "dark"); } catch { /* Theme still works in memory. */ }
          }}><Icon name={dark ? "sun" : "moon"} /></button>
        </div>
      </div>
    </header>

    <main className="wrap">
      {problem && <div role="alert" className="banner callout">Showing the last known state. {problem}</div>}
      {page !== "sharing" && status.sharing.firewallUpdateRequired && <div className="banner callout row between">
        <strong>{status.sharing.identityReviewRequired
          ? "Automatic startup is paused. Check your worker addresses, then review sharing."
          : "Network settings changed. Review sharing and update firewall access."}</strong>
        <button onClick={() => navigate("sharing")}>Review sharing<Icon name="arrow" /></button>
      </div>}
      {!problem && status.lastError && !notice?.error && !pending && <div className="banner callout">Last error · {status.lastError}</div>}
      {(page === "devices" || page === "models") && !setup.complete && <div className="banner callout row between">
        <strong>Save your three access keys before starting services.</strong>
        <button onClick={() => navigate("settings")}>Set up keys<Icon name="arrow" /></button>
      </div>}
      {page === "devices" && <>
        <Devices control={control} selection={selection} select={select} canStart={ready} restart={restart} />
        <section aria-labelledby="services">
          <div className="sectionTitle row between">
            <h2 id="services">Services</h2>
            <div className="row">
              {running && <button disabled={locked} onClick={stopAll}>Stop all</button>}
              {!allRunning && <button disabled={locked || (!router.running && !ready) || (!dashboard.running && !canStartDashboard)} onClick={startAll}><Icon name="play" size={15} />Start all</button>}
            </div>
          </div>
          <div className="services">
            <article className="panel service">
              <div className="symbol"><Icon name="layers" size={22} /></div>
              <div className="grow">
                <div className="row"><h3>Model router</h3><State tone={router.running ? "ok" : ""}>{router.running ? "Running" : "Stopped"}</State></div>
                {router.error ? <small className="bad">{router.error}</small> :
                  !hasModels ? <button className="text" onClick={() => navigate("models")}>Add a GGUF model to start<Icon name="arrow" size={13} /></button> :
                  <button className="text" onClick={() => navigate("models")}>{router.running ? activeModel || "Choose model" : `${models.length} model${models.length === 1 ? "" : "s"} in library`}<Icon name="arrow" size={13} /></button>}
                <small>{router.mode === "lan" ? "LAN chat" : "Local chat"} · {router.url || `Port ${settings.routerPort}`}</small>
              </div>
              <div className="actions">
                {router.running && <OpenLink href={router.url}>Open chat</OpenLink>}
                <button disabled={locked || (!router.running && !ready)} onClick={router.running ? stop : start}>{router.running ? "Stop router" : "Start router"}</button>
              </div>
            </article>
            <article className="panel service">
              <div className="symbol"><Icon name="chart" size={22} /></div>
              <div className="grow">
                <div className="row"><h3>Dashboard</h3><State tone={dashboard.running ? "ok" : ""}>{dashboard.running ? "Running" : "Stopped"}</State></div>
                {dashboard.error ? <small className="bad">{dashboard.error}</small> : <p>{dashboard.running ? "GPU usage and memory" : "Start to see GPU details"}</p>}
                <small>Read only · {dashboard.url || `Port ${settings.dashboardPort}`}</small>
              </div>
              <div className="actions">
                {dashboard.running && <OpenLink href={dashboard.url}>Open dashboard</OpenLink>}
                <button disabled={locked || (!dashboard.running && !canStartDashboard)} onClick={() => void run(dashboard.running ? "Stopping dashboard" : "Starting dashboard",
                  () => post(dashboard.running ? "dashboard/stop" : "dashboard/start"))}>{dashboard.running ? "Stop dashboard" : "Start dashboard"}</button>
              </div>
            </article>
          </div>
        </section>
      </>}
      <div hidden={page !== "models"}>
        {page === "models" && !router.running && selection.blocked.length > 0 && <div className="banner callout row between">A selected worker is offline.<button onClick={() => navigate("devices")}>Review devices</button></div>}
        <Models control={control} canStart={ready} start={start} stop={stop} />
      </div>
      <div hidden={page !== "sharing"}><Sharing control={control} /></div>
      <div hidden={page !== "settings"}><Settings control={control} /></div>
      <footer className="foot row between"><span><Icon name="lock" size={14} />Local Control Center</span><span>{status.coordinator.name} · {status.coordinator.ip}</span></footer>
    </main>
    {(pending || checking || notice) && <div className={`toast row ${notice?.error ? "failure" : ""}`} role={notice?.error ? "alert" : "status"}>
      {pending || checking ? <><span className="spin" />{pending || "Checking devices"}…</> : <>
        <Icon name={notice?.error ? "alert" : "check"} /><span>{notice?.text}</span>
        <button className="icon" aria-label="Dismiss message" onClick={() => notify(null)}><Icon name="close" /></button>
      </>}
    </div>}
  </div>;
}

function ControlCenter() {
  const control = useControl();
  if (!control.status) return <main className="offline">
    <div className="panel padded stack">
      <Brand />
      {control.problem ? <>
        <h1>{control.session === "unpaired" ? "Open GPUmates Coordinator" :
          control.session === "stopped" ? "Control Center stopped" : "Control Center offline"}</h1>
        <p role="alert">{control.problem}</p>
        {control.session === "active" && <button className="primary" disabled={control.checking} onClick={() => void control.refresh(true)}>{control.checking ? "Checking…" : "Try again"}</button>}
      </> : <p role="status">Checking devices…</p>}
    </div>
  </main>;
  return <Workspace control={{ ...control, status: control.status }} />;
}

createRoot(document.getElementById("root")!).render(<React.StrictMode><ControlCenter /></React.StrictMode>);
