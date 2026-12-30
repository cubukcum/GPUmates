export type Gpu = {
  name: string;
  memoryTotalMiB: number | null;
  memoryUsedMiB: number | null;
};
export type Device = { name: string; ip: string; gpu?: Gpu[] | null; telemetryError?: string | null };
export type Worker = Device & {
  rpcOnline: boolean;
  telemetryOnline: boolean;
  telemetryPort?: number;
  selected: boolean;
};
export type Model = {
  id: string;
  path: string;
  exists: boolean;
  sizeBytes?: number | null;
  status?: string | null;
};
export type Sharing = { enabled: boolean; chatClientIps: string[]; dashboardClientIps: string[]; firewallUpdateRequired?: boolean; identityReviewRequired?: boolean };
export type Settings = {
  routerPort: number;
  dashboardPort: number;
  controlPort: number;
  rpcPort: number;
  contextSize: number;
  tensorSplit: string | null;
  autoStartRouter: boolean;
  autoStartDashboard: boolean;
};
type Service = { running: boolean; state: string; url?: string | null; error?: string | null };
export type Status = {
  coordinator: Device;
  services: {
    router: Service & { activeModel?: string | null; mode: string; workerIps?: string[] | null };
    dashboard: Service;
  };
  setup: { complete: boolean; agentKeySaved: boolean; dashboardKeySaved: boolean; llamaApiKeySaved: boolean };
  workers: Worker[];
  models: Model[];
  sharing: Sharing;
  settings: Settings;
  lastError?: string | null;
};

export function privateAddress(ip: string) {
  const octets = ip.split(".");
  if (octets.length !== 4 || octets.some((v) => !/^(0|[1-9][0-9]{0,2})$/.test(v) || Number(v) > 255)) return false;
  const [a, b] = octets.map(Number);
  return a === 10 || (a === 172 && b >= 16 && b <= 31) || (a === 192 && b === 168);
}

export function parseRegistration(text: string) {
  const match = /^([\p{L}\p{N} ._-]{1,64})\s+(\d+\.\d+\.\d+\.\d+)$/u.exec(text.trim());
  return match ? { name: match[1].trim(), ip: match[2] } : null;
}

export function validateWorker(draft: Device, { workers, coordinator }: Status, originalIp?: string) {
  if (!/^[\p{L}\p{N} ._-]{1,64}$/u.test(draft.name.trim())) return "Use letters, numbers, spaces, dots, underscores or hyphens in the name.";
  if (!privateAddress(draft.ip)) return "Enter a private IPv4 address with four numbers and no leading zeros.";
  const others = [coordinator, ...workers.filter((w) => w.ip !== originalIp)];
  if (others.some((d) => d.ip === draft.ip)) return "This address already belongs to another device.";
  if (others.some((d) => d.name.toLowerCase() === draft.name.toLowerCase())) return "Choose a unique device name.";
  return null;
}

export function sameMembers(a: string[], b: string[]) {
  return a.length === b.length && a.every((ip) => b.includes(ip));
}

export function selectionState(workers: Worker[], draft: string[] | null, running: string[] | null | undefined) {
  const saved = workers.filter((w) => w.selected).map((w) => w.ip);
  // A refresh may drop a PC that was removed in another tab. Never start it by accident.
  const selected = workers.filter((w) => (draft ?? saved).includes(w.ip)).map((w) => w.ip);
  const available = workers.filter((w) => w.rpcOnline).map((w) => w.ip);
  const blocked = workers.filter((w) => selected.includes(w.ip) && !w.rpcOnline);
  return {
    selected, available, blocked,
    changed: !sameMembers(selected, saved),
    needsRestart: Array.isArray(running) && !sameMembers(selected, running),
  };
}

export function vramText(gpu: Gpu) {
  const { memoryTotalMiB: total, memoryUsedMiB: used } = gpu;
  if (!total || total <= 0) return "VRAM unavailable";
  const capacity = (total / 1024).toFixed(1).replace(/\.0$/, "");
  return used == null ? capacity + " GB total" : `${(Math.max(0, total - used) / 1024).toFixed(1)} of ${capacity} GB free`;
}
