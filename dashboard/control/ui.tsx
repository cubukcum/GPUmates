import { useEffect, useRef, type ReactNode } from "react";

const paths = {
  layers: "M12 3 2 8l10 5 10-5-10-5ZM2 12l10 5 10-5M2 16l10 5 10-5",
  devices: "M20 14V5a1 1 0 0 0-1-1H3a1 1 0 0 0-1 1v12h11M9 17v4m-4 0h8M16 10h6v11h-6z",
  models: "m12 2 9 5v10l-9 5-9-5V7zM3 7l9 5 9-5M12 12v10M7.5 4.5l9 5",
  sharing: "M8 12a3 3 0 1 0-6 0 3 3 0 0 0 6 0ZM22 5a3 3 0 1 0-6 0 3 3 0 0 0 6 0ZM22 19a3 3 0 1 0-6 0 3 3 0 0 0 6 0ZM8 11l8-5M8 13l8 5",
  settings: "M3 7h3m6 0h9M3 17h9m6 0h3M12 7a3 3 0 1 1-6 0 3 3 0 1 1 6 0ZM18 17a3 3 0 1 1-6 0 3 3 0 1 1 6 0Z",
  refresh: "M20 10a8 8 0 0 0-14-4L3 9m0-6v6h6m-5 5a8 8 0 0 0 14 4l3-3m0 6v-6h-6",
  moon: "M20.5 14.3A9 9 0 0 1 9.7 3.5a9 9 0 1 0 10.8 10.8Z",
  sun: "M17 12a5 5 0 1 1-10 0 5 5 0 0 1 10 0ZM12 2v2m0 16v2M2 12h2m16 0h2M5 5l1 1m12 12 1 1M5 19l1-1M18 6l1-1",
  plus: "M5 12h14M12 5v14",
  monitor: "M3 4h18v13H3zM12 17v4M8 21h8",
  server: "M3 4h18v6H3zM3 14h18v6H3zM7 7h1m-1 10h1",
  chart: "M3 3v18h18M8 16v-5m5 5V6m5 10V9",
  link: "M13 4h7v7m0-7L10 14M9 5H4v15h15v-5",
  close: "m6 6 12 12M6 18 18 6",
  alert: "M12 8v5m0 3v.1M22 12a10 10 0 1 0-20 0 10 10 0 0 0 20 0Z",
  check: "m4 12 5 5L20 6",
  play: "m7 4 12 8-12 8z",
  stop: "M5 5h14v14H5z",
  arrow: "m9 5 7 7-7 7",
  copy: "M8 8h12v13H8zM4 16V3h11",
  lock: "M5 10h14v11H5zM8 10V7a4 4 0 0 1 8 0v3m-4 4v3",
};
export function Icon({ name, size = 17 }: { name: keyof typeof paths; size?: number }) {
  return <svg width={size} height={size} viewBox="0 0 24 24" stroke="currentColor" fill="none"
    strokeLinecap="round" strokeLinejoin="round" strokeWidth="1.9" aria-hidden="true"><path d={paths[name]} /></svg>;
}

export function Brand() {
  return <div className="brand"><span><Icon name="layers" size={24} /></span>GPUmates</div>;
}

export function State({ tone = "", children }: { tone?: "ok" | "warn" | "bad" | ""; children: ReactNode }) {
  return <span className={`state ${tone}`}>{children}</span>;
}

export function OpenLink({ href, children }: { href?: string | null; children: ReactNode }) {
  if (!href || !/^https?:\/\//i.test(href)) return null;
  return <a className="button quiet" href={href} target="_blank" rel="noreferrer" title={href}>{children}<Icon name="link" size={15} /></a>;
}

export function Dialog({ title, onClose, busy, children }: {
  title: string; onClose: () => void; busy: boolean; children: ReactNode;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  useEffect(() => {
    const dialog = ref.current!;
    dialog.showModal();
    return () => dialog.close();
  }, []);
  return <dialog ref={ref} aria-labelledby="dialog-title" onCancel={(event) => {
    event.preventDefault();
    if (!busy) onClose();
  }}>
    <header className="row between"><h2 id="dialog-title">{title}</h2>
      <button type="button" className="icon" disabled={busy} onClick={onClose} aria-label="Close"><Icon name="close" /></button>
    </header>
    {children}
  </dialog>;
}
