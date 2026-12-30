import { test } from "node:test";
import assert from "node:assert/strict";
import { parseRegistration, privateAddress, selectionState, validateWorker, vramText } from "../control/cluster.ts";

const workers = [
  { name: "Studio", ip: "10.0.0.2", rpcOnline: true, telemetryOnline: false, selected: false },
  { name: "Lab", ip: "10.0.0.3", rpcOnline: false, telemetryOnline: true, selected: true },
];
const status = { coordinator: { name: "Main", ip: "10.0.0.1" }, workers };
test("Select available uses RPC, independently of telemetry", () => {
  const initial = selectionState(workers, null, null);
  assert.deepEqual(initial.available, ["10.0.0.2"]);
  assert.deepEqual(initial.blocked, [workers[1]]);
  assert.equal(initial.changed, false);
  const next = selectionState(workers, initial.available, ["10.0.0.3"]);
  assert.equal(next.changed, true);
  assert.equal(next.needsRestart, true);
  assert.equal(next.blocked.length, 0);
  assert.equal(selectionState(workers, initial.available, initial.available).needsRestart, false);
});
test("Main PC only stays empty on refresh and stale workers cannot be submitted", () => {
  assert.deepEqual(selectionState(workers, [], []).selected, []);
  assert.deepEqual(selectionState(workers, ["10.0.0.2", "10.0.0.99"], []).selected, ["10.0.0.2"]);
  assert.equal(selectionState([], null, null).needsRestart, false);
  assert.equal(selectionState([], null, ["10.0.0.37"]).needsRestart, true);
});
test("Worker Status clipboard format and duplicate checks", () => {
  const input = parseRegistration(" GPU PC 2 192.168.1.2\r\n");
  assert.deepEqual(input, { name: "GPU PC 2", ip: "192.168.1.2" });
  assert.equal(validateWorker(input, status), null);
  assert.equal(parseRegistration("just a name"), null);
  assert.match(validateWorker({ ...input, ip: status.coordinator.ip }, status), /address/);
  assert.match(validateWorker({ ...input, name: "stuDio" }, status), /name/);
  assert.equal(validateWorker(workers[0], status, workers[0].ip), null);
  assert.equal(validateWorker({ ...input, name: "İzmir" }, status), null);
});
test("Only canonical private addresses can be submitted", () => {
  for (const ip of ["192.168.1.55", "10.0.0.1", "172.16.0.1", "172.31.255.254"]) assert.ok(privateAddress(ip));
  for (const ip of ["", "127.0.0.1", "10.1", "10.0.0.010", "10.0.0.256", "172.32.0.1", "172.15.1.2", "192.168.1.1/24", "8.8.8.8"]) assert.ok(!privateAddress(ip));
});
test("Missing memory readings are never presented as free VRAM", () => {
  assert.equal(vramText({ memoryTotalMiB: 16384, memoryUsedMiB: null }), "16 GB total");
  assert.equal(vramText({ memoryTotalMiB: null, memoryUsedMiB: 0 }), "VRAM unavailable");
  assert.equal(vramText({ memoryTotalMiB: 16384, memoryUsedMiB: 2048 }), "14.0 of 16 GB free");
});
