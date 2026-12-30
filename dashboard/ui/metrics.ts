export type Gpu = {
  index: number;
  name: string;
  uuid?: string;
  utilizationPct: number | null;
  memoryUsedMiB: number | null;
  memoryTotalMiB: number | null;
  temperatureC: number | null;
  powerDrawW: number | null;
  fanPct?: number | null;
};

type SystemMetrics = {
  cpuUtilizationPct?: number | null;
  memoryUsedBytes?: number | null;
  memoryTotalBytes?: number | null;
  networkRxBytesPerSec?: number | null;
  networkTxBytesPerSec?: number | null;
};

export type Device = {
  online: boolean;
  node: { name: string; ip: string; role: string };
  gpu: Gpu[];
  system?: SystemMetrics;
  error?: string;
};

export type Cluster = {
  timestamp: string;
  nodes: Device[];
  totals?: {
    weightedGpuUtilizationPct?: number | null;
    averageGpuUtilizationPct?: number | null;
  };
  llama?: {
    online?: boolean;
    publicUrl?: string;
    activeModel?: string;
    models?: { id: string; status: string }[];
    generationTokensPerSecond?: number;
  } | null;
};

export function readCluster(value: Cluster): Cluster {
  if (!Number.isFinite(Date.parse(value?.timestamp)) || !Array.isArray(value.nodes) ||
      !value.nodes.every((entry) =>
        typeof entry?.node?.ip === "string" && typeof entry.node.name === "string" &&
        typeof entry.online === "boolean" &&
        Array.isArray(entry.gpu) && entry.gpu.every((gpu) => typeof gpu?.name === "string"))) {
    throw new Error("Invalid dashboard response");
  }
  return value;
}

export const needsAttention = (device: Device) => !device.online || device.gpu.length === 0;

export function filterDevices(nodes: Device[], query: string, issuesOnly: boolean) {
  const term = query.trim().toLowerCase();
  return nodes.filter((device) => {
    if (issuesOnly && !needsAttention(device)) return false;
    const { node, gpu } = device;
    return !term || [node.name, node.ip, node.role, ...gpu.map((card) => card.name)]
      .some((field) => field?.toLowerCase().includes(term));
  });
}

export type History = Record<string, number[]>;
export const gpuId = (node: Device, gpu: Gpu) => `${node.node.ip}/${gpu.uuid || gpu.index}`;

// Keep only current GPUs. Missing samples break the series instead of looking like idle GPUs.
export function addSample(history: History, cluster: Cluster, limit: number) {
  const next: History = {};
  for (const node of cluster.nodes) {
    if (!node.online) continue;
    for (const gpu of node.gpu) {
      if (gpu.utilizationPct == null || !Number.isFinite(gpu.utilizationPct)) continue;
      const id = gpuId(node, gpu);
      next[id] = [...(history[id] ?? []), gpu.utilizationPct].slice(-limit);
    }
  }
  return next;
}

export function summarize({ nodes, totals, llama }: Cluster) {
  const online = nodes.filter((node) => node.online);
  const gpus = online.flatMap((node) => node.gpu);
  const loads = gpus.flatMap((gpu) => gpu.utilizationPct == null ? [] : [gpu.utilizationPct]);
  const load = totals?.weightedGpuUtilizationPct ?? totals?.averageGpuUtilizationPct ??
    (loads.length ? loads.reduce((sum, value) => sum + value, 0) / loads.length : null);
  const hasMemory = gpus.length > 0 && gpus.every((gpu) =>
    gpu.memoryUsedMiB != null && gpu.memoryTotalMiB != null && gpu.memoryTotalMiB > 0);
  const used = hasMemory ? gpus.reduce((sum, gpu) => sum + Number(gpu.memoryUsedMiB), 0) : null;
  const total = hasMemory ? gpus.reduce((sum, gpu) => sum + Number(gpu.memoryTotalMiB), 0) : null;
  const model = llama?.activeModel ?? llama?.models?.find((model) => model.status === "loaded")?.id;
  return {
    online: online.length,
    gpuCount: gpus.length,
    load, used, total,
    model: llama?.online ? model || "No model loaded" : "Router offline",
    speed: llama?.online ? llama.generationTokensPerSecond : null,
    chat: llama?.online ? llama.publicUrl : null,
  };
}

const issues: Record<string, string> = {
  unauthorized: "The worker rejected the AgentKey. Check that both PCs use the same key.",
  forbidden: "The worker refused this PC. Check the coordinator IP in the worker settings.",
  telemetry_unavailable: "GPU readings failed. Check the NVIDIA driver and run nvidia-smi on this PC.",
  timeout: "The worker took too long to respond. Check its connection and telemetry window.",
  unreachable: "Check that the worker is running and that its IP and telemetry firewall rule are correct.",
  invalid_response: "The worker returned unexpected data. Verify the worker IP and GPUmates version.",
  http_error: "The telemetry service returned an error. Check the worker window for details.",
};

export function issueText(device: Device) {
  if (device.online) return "The agent is online but reports no GPUs. Check the NVIDIA driver on this PC.";
  return issues[device.error ?? ""] ?? "No telemetry response. Check the GPUmates window on this PC.";
}
