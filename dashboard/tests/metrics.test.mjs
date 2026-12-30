import assert from "node:assert/strict";
import test from "node:test";
import { addSample, filterDevices, issueText, readCluster, summarize } from "../ui/metrics.ts";

const pc = {
  node: { name: "Main", ip: "127.0.0.1", role: "coordinator" },
  online: true,
  gpu: [
    { name: "RTX A", index: 0, uuid: "first", utilizationPct: 0, memoryUsedMiB: 0, memoryTotalMiB: 1024 },
    { name: "RTX B", index: 1, uuid: "second", utilizationPct: 94, memoryUsedMiB: 1024, memoryTotalMiB: 2048 },
  ],
};
const empty = { node: { name: "Desk", ip: "127.0.0.2", role: "worker" }, online: true, gpu: [] };
const offline = { node: { name: "Studio", ip: "127.0.0.3", role: "worker" }, online: false, gpu: [], error: "unauthorized" };
const cluster = { nodes: [pc, empty, offline], timestamp: "2026-01-01T00:00:00.000Z", llama: { online: false } };

test("device search finds each GPU and filters telemetry problems", () => {
  assert.deepEqual(filterDevices(cluster.nodes, " RTX b ", false), [pc]);
  assert.deepEqual(filterDevices(cluster.nodes, "main", true), []);
  assert.deepEqual(filterDevices(cluster.nodes, "worker", true), [empty, offline]);
  assert.deepEqual(filterDevices(cluster.nodes, ".3", true), [offline]);
  assert.match(issueText(offline), /AgentKey/);
  assert.match(issueText(empty), /no GPUs/);
});

test("separate bounded GPU histories preserve zeros and forget removed or unavailable GPUs", () => {
  let history = {};
  for (let n = 0; n < 3; n++) history = addSample(history, cluster, 2);
  assert.deepEqual(history, { "127.0.0.1/first": [0, 0], "127.0.0.1/second": [94, 94] });
  const missing = { ...pc, gpu: [{ ...pc.gpu[1], utilizationPct: null }] };
  assert.deepEqual(addSample(history, { nodes: [missing] }, 2), {});
  assert.deepEqual(addSample(history, { nodes: [offline] }, 2), {});
});

test("summaries distinguish offline, zero load, and absent GPU measurements", () => {
  const result = summarize(readCluster(cluster));
  assert.equal(result.online, 2);
  assert.equal(result.gpuCount, 2);
  assert.equal(result.load, 47);
  assert.equal(result.used, 1024);
  assert.equal(result.total, 3072);
  assert.equal(result.model, "Router offline");
  assert.equal(summarize({ ...cluster, totals: { weightedGpuUtilizationPct: 0 } }).load, 0);
  assert.equal(summarize({ nodes: [offline] }).load, null);
  assert.equal(summarize({ nodes: [empty] }).used, null);
  assert.throws(() => readCluster({ ...cluster, nodes: [{...pc, gpu: null}] }));
});
