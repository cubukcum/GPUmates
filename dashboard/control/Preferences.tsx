import { useState, type FormEvent } from "react";
import { post, type Control } from "./api";
import { privateAddress, type Sharing as Access } from "./cluster";
import { Icon, State } from "./ui";

const keys = { agentKey: "Agent key", dashboardKey: "Dashboard key", llamaApiKey: "Llama API key" } as const;
const empty = { agentKey: "", dashboardKey: "", llamaApiKey: "" };

function AccessKeys({ control }: { control: Control }) {
  const { run, pending, status: { setup, services }, notify, problem } = control;
  const [draft, update] = useState(empty);
  const [visible, reveal] = useState(false);
  const [editing, edit] = useState(false);
  const running = services.dashboard.running || services.router.running;
  const generate = () => {
    const createKey = () => btoa(String.fromCharCode(...crypto.getRandomValues(new Uint8Array(32))));
    update({ agentKey: createKey(), dashboardKey: createKey(), llamaApiKey: createKey() });
  };
  const discard = () => { update(empty); reveal(false); edit(false); };
  const save = async (event: FormEvent) => {
    event.preventDefault();
    if (Object.values(draft).some((v) => v.trim().length < 24)) {
      return notify({ error: true, text: "Enter at least 24 characters for each key." });
    }
    if (setup.complete && !window.confirm("Replace all three keys? Workers and viewers will need the new keys.")) return;
    if (await run("Saving keys", () => post("secrets/save", draft))) discard();
  };
  return <section className="panel padded stack">
    <div className="row between"><h2>Access keys</h2><State tone={setup.complete ? "ok" : "warn"}>{setup.complete ? "Saved" : "Setup needed"}</State></div>
    {setup.complete && !editing ? <div className="row between">
      <p>{running ? "Stop the router and dashboard to replace keys." : "Replacing keys requires updating workers and viewers."}</p>
      <button type="button" disabled={running || Boolean(pending)} onClick={() => edit(true)}>Replace keys</button>
    </div> : <form className="stack" onSubmit={save}>
      <p>Generate three keys or enter your existing ones. Store them in a password manager before saving. Only the agent key goes on workers.</p>
      <fieldset disabled={Boolean(pending)} className="stack">
        <div className="row">
          <button type="button" onClick={generate}>Generate keys</button>
          <button type="button" disabled={Object.values(draft).some((v) => !v)} onClick={async () => {
            try {
              await navigator.clipboard.writeText(`GPUmates AgentKey: ${draft.agentKey}\nGPUmates DashboardKey: ${draft.dashboardKey}\nGPUmates LlamaApiKey: ${draft.llamaApiKey}`);
              notify({ text: "Keys copied. Save a secure copy before continuing." });
            } catch { notify({ error: true, text: "Clipboard unavailable. Choose Show keys and copy them manually." }); }
          }}><Icon name="copy" />Copy all</button>
          <label className="check"><input type="checkbox" checked={visible} onChange={(event) => reveal(event.target.checked)} />Show keys</label>
        </div>
        {(Object.keys(keys) as (keyof typeof keys)[]).map((field) => <label key={field}>
          {keys[field]}<input type={visible ? "text" : "password"} autoComplete="off" minLength={24} required
            value={draft[field]} onChange={(event) => update({ ...draft, [field]: event.target.value })} />
        </label>)}
        <div className="row">
          <button className="primary" disabled={running || Boolean(problem)}>Save keys</button>
          {editing && <button type="button" onClick={discard}>Cancel</button>}
        </div>
      </fieldset>
    </form>}
  </section>;
}

export function Settings({ control }: { control: Control }) {
  const { run, status: { settings }, pending, problem } = control;
  const [draft, update] = useState<null | { contextSize: string; tensorSplit: string; autoStartDashboard: boolean; autoStartRouter: boolean }>(null);
  const values = draft ?? {
    contextSize: String(settings.contextSize), tensorSplit: settings.tensorSplit ?? "",
    autoStartRouter: settings.autoStartRouter, autoStartDashboard: settings.autoStartDashboard,
  };
  const save = async (event: FormEvent) => {
    event.preventDefault();
    if (await run("Saving settings", () => post("settings/save", { ...values, contextSize: Number(values.contextSize) }))) update(null);
  };
  return <div className="narrow stack">
    <h1 className="pageTitle">Settings</h1>
    <AccessKeys control={control} />
    <form className="panel padded stack" onSubmit={save}>
      <h2>Startup defaults</h2>
      <fieldset className="stack" disabled={Boolean(pending)}>
        <p>Choose what starts when you open GPUmates Coordinator.</p>
        <div className="row">
          <label className="check"><input type="checkbox" checked={values.autoStartRouter}
            onChange={(event) => update({ ...values, autoStartRouter: event.target.checked })} />Model router</label>
          <label className="check"><input type="checkbox" checked={values.autoStartDashboard}
            onChange={(event) => update({ ...values, autoStartDashboard: event.target.checked })} />Dashboard</label>
        </div>
        <div className="fields">
          <label>Context size (tokens)<input required type="number" min="512" max="1048576" value={values.contextSize}
            onChange={(event) => update({ ...values, contextSize: event.target.value })} /></label>
          <label>Tensor split<input placeholder="Automatic" value={values.tensorSplit}
            onChange={(event) => update({ ...values, tensorSplit: event.target.value })} /></label>
        </div>
        <small>Leave tensor split blank for automatic allocation or enter proportions such as 1,1,2. Changes take effect on the next router start.</small>
        {draft && <div className="row"><button className="primary" disabled={Boolean(problem)}>Save defaults</button>
          <button type="button" onClick={() => update(null)}>Cancel</button></div>}
      </fieldset>
    </form>
    <section className="panel padded stack">
      <h2>Network ports</h2>
      <p>Chat {settings.routerPort} · Dashboard {settings.dashboardPort} · Control Center {settings.controlPort}</p>
      <small>Run GPUmates Setup to change these ports. Worker RPC uses port {settings.rpcPort}.</small>
    </section>
    <section className="panel padded row between">
      <div><h2>Control Center</h2><small>Shutting down leaves running services active.</small></div>
      <button className="danger" disabled={Boolean(pending || problem)} onClick={control.shutdown}>Shut down Control Center</button>
    </section>
  </div>;
}

export function Sharing({ control }: { control: Control }) {
  const { run, pending, problem, status: { coordinator, workers, sharing, setup, services, settings } } = control;
  const [draft, update] = useState<Access | null>(null);
  const [address, changeAddress] = useState("");
  const [added, setAdded] = useState<string[]>([]);
  const [error, setError] = useState("");
  const values = draft ?? sharing;
  const clients = [...new Set([...workers.map((w) => w.ip), ...sharing.chatClientIps, ...sharing.dashboardClientIps, ...added])];
  const toggle = (field: "chatClientIps" | "dashboardClientIps", ip: string) => {
    const list = values[field];
    update({ ...values, [field]: list.includes(ip) ? list.filter((v) => v !== ip) : [...list, ip] });
  };
  const add = (event: FormEvent) => {
    event.preventDefault();
    const ip = address.trim();
    if (!privateAddress(ip) || ip === coordinator.ip) return setError("Enter another PC’s private IPv4 address.");
    if (clients.includes(ip)) return setError("That address is already listed.");
    setAdded([...added, ip]); changeAddress(""); setError("");
  };
  const reset = () => { update(null); setAdded([]); changeAddress(""); setError(""); };
  const restart = services.router.running && sharing.enabled !== values.enabled;
  const apply = async () => {
    if (restart && !window.confirm("Changing chat mode restarts the router with its saved selection and interrupts inference. Continue?")) return;
    const { enabled, chatClientIps, dashboardClientIps } = values;
    if (await run("Applying sharing", () => post("sharing/apply", { enabled, chatClientIps, dashboardClientIps }))) reset();
  };
  return <div className="narrow stack">
    <div className="pageTitle"><h1>Sharing</h1><p>Choose which PCs can open chat or the read-only dashboard on your trusted LAN.</p></div>
    <section className="panel padded stack">
      <fieldset disabled={Boolean(pending)} className="stack">
        <label className="check"><input type="checkbox" checked={values.enabled} onChange={(event) => update({ ...values, enabled: event.target.checked })} />Enable LAN chat</label>
        <p>Dashboard access works independently. Each viewer also needs the matching key.</p>
        <table className="access" aria-label="LAN permissions">
          <thead><tr><th scope="col">Client</th><th scope="col">Chat<small>{settings.routerPort}</small></th><th scope="col">Dashboard<small>{settings.dashboardPort}</small></th></tr></thead>
          <tbody>{clients.map((ip) => <tr key={ip}>
            <th scope="row">{workers.find((w) => w.ip === ip)?.name ?? "Client PC"}<code>{ip}</code></th>
            <td><input aria-label={`Chat for ${ip}`} type="checkbox" disabled={!values.enabled} checked={values.chatClientIps.includes(ip)} onChange={() => toggle("chatClientIps", ip)} /></td>
            <td><input aria-label={`Dashboard for ${ip}`} type="checkbox" checked={values.dashboardClientIps.includes(ip)} onChange={() => toggle("dashboardClientIps", ip)} /></td>
          </tr>)}</tbody>
        </table>
        <form className="row addClient" onSubmit={add}>
          <input value={address} aria-label="Client IPv4" placeholder="Client IPv4 address" inputMode="decimal" onChange={(event) => changeAddress(event.target.value)} />
          <button><Icon name="plus" />Add client</button>
        </form>
        {error && <p role="alert" className="bad">{error}</p>}
        <small>Check the services to allow. Uncheck both to revoke access. Apply the full list and approve the Windows Firewall prompt.</small>
        {restart && <p className="callout">Changing chat mode restarts the router with the saved devices.</p>}
        {!setup.complete && <p className="callout">Save your access keys in Settings first.</p>}
        {sharing.firewallUpdateRequired && <p role="status" className="callout">{sharing.identityReviewRequired
          ? "Check the saved clients and enable LAN chat if needed. Apply these settings to resume automatic startup."
          : "Network settings changed. Apply sharing to update Windows Firewall for these clients."}</p>}
        <div className="row"><button className="primary" type="button" disabled={(!draft && !sharing.firewallUpdateRequired) || Boolean(problem) || !setup.complete} onClick={apply}>Apply sharing &amp; firewall</button>
          {(draft || added.length > 0) && <button type="button" onClick={reset}>Cancel</button>}</div>
      </fieldset>
    </section>
  </div>;
}
