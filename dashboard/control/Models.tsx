import { useState, type FormEvent } from "react";
import { type Control, post } from "./api";
import { Icon, State } from "./ui";

function size(bytes?: number | null) {
  if (bytes == null || !Number.isFinite(bytes)) return "Size unavailable";
  return bytes >= 1024 ** 3 ? (bytes / 1024 ** 3).toFixed(1) + " GB" : Math.ceil(bytes / 1024 ** 2) + " MB";
}

export function Models({ control, start, canStart, stop }: {
  control: Control; start: () => void; stop: () => void; canStart: boolean;
}) {
  const { status, run, pending, notify, problem } = control;
  const { models, services: { router } } = status;
  const [draft, update] = useState<{ path: string; name: string; size?: number }>();
  const locked = Boolean(pending || problem);
  const pick = async () => {
    const picked = await run("Choosing a GGUF file on the main PC", () => post("models/pick"));
    if (!picked || picked.cancelled) return;
    if (typeof picked.path !== "string" || !picked.path) return notify({ error: true, text: "Choose a GGUF file on the main PC." });
    update({ path: picked.path, name: String(picked.suggestedName ?? ""), size: Number(picked.sizeBytes) });
  };
  const save = async (event: FormEvent) => {
    event.preventDefault();
    if (!draft) return;
    const model = draft.name.trim();
    if (!/^[A-Za-z0-9](?:[A-Za-z0-9._-]{0,62}[A-Za-z0-9])?$/.test(model)) {
      return notify({ error: true, text: "Use letters, numbers, dots, underscores or hyphens. Start and end with a letter or number." });
    }
    if (await run("Adding model", () => post("models/add", { model, path: draft.path }), model + " added to the library.")) update(undefined);
  };
  return <>
    <header className="pageTitle row between">
      <div><h1>Models</h1><p>{router.running ? "Stop the router to add or remove files from the library." : "Register GGUF files on the main PC. Load one model at a time."}</p></div>
      <div className="row">
        {router.running ? <button disabled={locked} onClick={stop}>Stop router</button> : <>
          {models.length > 0 && <button disabled={locked || !canStart || !!draft} onClick={start}>Start router</button>}
          <button className="primary" disabled={locked || !!draft} onClick={pick}><Icon name="plus" />Add GGUF model</button>
        </>}
      </div>
    </header>
    {draft && <form className="padded panel stack modelForm" onSubmit={save}>
      <div><strong>{size(draft.size)}</strong><code>{draft.path}</code></div>
      <label>Model name<input required maxLength={64} disabled={locked} value={draft.name}
        onChange={(event) => update({ ...draft, name: event.target.value })} /></label>
      <div className="row"><button className="primary" disabled={locked || router.running}>Add model</button>
        <button type="button" disabled={locked} onClick={() => update(undefined)}>Cancel</button></div>
    </form>}
    <section className="panel" aria-label="Model library">
      {!models.length && <div className="empty"><Icon name="models" size={32} /><h2>No models yet</h2><p>Choose Add GGUF model to get started.</p></div>}
      {models.map((item) => {
        const { id: model, path, exists } = item;
        const loaded = item.status === "loaded" || model === router.activeModel;
        const loading = item.status === "loading";
        return <div key={model} className="row model">
          <div className="grow"><strong>{model}</strong><code>{path}</code></div>
          <span className="sub">{size(item.sizeBytes)}</span>
          <State tone={!exists ? "bad" : loaded ? "ok" : ""}>
            {!exists ? "Missing" : loaded ? "Loaded" : loading ? "Loading" : item.status === "unknown" ? "Unknown" : "Available"}
          </State>
          {router.running ? <button disabled={locked || loading || !exists || models.some((m) => m.status === "loading")}
            onClick={() => void run(loaded ? "Unloading model" : "Loading model", () => post(loaded ? "models/unload" : "models/load", { model }))}>
            {loaded ? "Unload" : loading ? "Loading…" : "Load"}</button>
            : <button disabled={locked} className="danger" onClick={() => {
              if (window.confirm(`Remove ${model} from the library? The GGUF file will stay on disk.`)) {
                void run("Removing model", () => post("models/remove", { model }), model + " removed from the library.");
              }
            }}>Remove</button>}
        </div>;
      })}
    </section>
  </>;
}
