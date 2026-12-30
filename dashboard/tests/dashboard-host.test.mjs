import assert from "node:assert/strict";
import { once } from "node:events";
import { spawn } from "node:child_process";
import { randomUUID } from "node:crypto";
import { copyFile, mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { setTimeout as wait } from "node:timers/promises";
import { fileURLToPath } from "node:url";

// An isolated copy of the actual host with no installed PC, network or GPU dependencies.
test("dashboard polls workers concurrently, caches and hot-reloads the validated config", {
  skip: process.platform !== "win32", timeout: 60_000,
}, async (t) => {
  const root = await mkdtemp(join(tmpdir(), "gpumates-monitor-"));
  const scripts = join(root, "scripts");
  const script = join(scripts, "Start-GPUmatesDashboard.ps1");
  const configPath = join(root, "nodes.json");
  const agentKey = randomUUID();
  const dashboardKey = randomUUID();
  const requests = [];
  const servers = [];
  let host;

  t.after(async () => {
    if (host && host.exitCode == null) {
      const exited = once(host, "exit");
      host.kill();
      await exited;
    }
    for (const server of servers) { server.closeAllConnections(); server.close(); }
    await rm(root, { recursive: true, force: true, maxRetries: 3 });
  });

  const serve = async (handler) => {
    const server = createServer(handler);
    servers.push(server);
    server.listen(0, "127.0.0.1");
    await once(server, "listening");
    return server.address().port;
  };
  const local = { host: "127.0.0.1", port: 9835, local: true, name: "PC1", role: "coordinator" };
  const config = {
    schemaVersion: 1, nodes: [local], dashboard: { allowedClientIps: ["127.0.0.1"] },
    llama: { enabled: false },
  };
  const save = () => writeFile(configPath, JSON.stringify(config));
  let inFlight = 0;
  let maxParallel = 0;
  for (let index = 2; index <= 4; index++) {
    const displayIp = "127.0.0." + index;
    const port = await serve(async (req, res) => {
      requests.push(req.headers);
      inFlight++;
      maxParallel = Math.max(maxParallel, inFlight);
      await wait(250);
      inFlight--;
      if (index === 4) { res.writeHead(401).end(); return; }
      res.writeHead(200, { "content-type": "application/json" }).end(JSON.stringify({
        schemaVersion: 1, node: { name: "Original name", ip: displayIp },
        online: true,
        gpu: index === 3 ? [] : [
          { name: "A", index: 0, memoryTotalMiB: 4096, utilizationPct: 50 },
          { name: "B", index: 1, memoryTotalMiB: 8192, utilizationPct: null },
        ],
      }));
    });
    config.nodes.push({ host: "127.0.0.1", displayIp, name: "PC" + index, role: "worker", port });
  }
  await save();
  await mkdir(scripts);
  await copyFile(new URL("../../scripts/Start-GPUmatesDashboard.ps1", import.meta.url), script);
  await copyFile(new URL("../../scripts/GPUmates.Network.psm1", import.meta.url), join(scripts, "GPUmates.Network.psm1"));
  const telemetry = await readFile(new URL("../../scripts/GPUmates.Telemetry.psm1", import.meta.url), "utf8");
  await writeFile(join(scripts, "GPUmates.Telemetry.psm1"), telemetry + `
function Get-GPUmatesTelemetrySnapshot {
    param($NodeName, $NodeIP, $Role, $SampleIntervalSeconds)
    return @{node=@{name=$NodeName; ip="$NodeIP"; role=$Role}; online=$true; gpu=@()}
}
Export-ModuleMember -Function Get-GPUmatesTelemetrySnapshot
`);

  const port = await serve();
  await new Promise((resolve) => servers.pop().close(resolve));
  const url = "http://127.0.0.1:" + port;
  const get = () => fetch(url + "/api/v1/cluster", {
    headers: { "X-GPUmates-Key": dashboardKey }, signal: AbortSignal.timeout(5_000),
  });
  host = spawn("powershell.exe", [
    "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", script, "-ListenIP", "127.0.0.1",
    "-NodeConfig", configPath, "-Port", String(port), "-CacheSeconds", "30",
    "-DashboardRoot", fileURLToPath(new URL("../static", import.meta.url)),
  ], { windowsHide: true, env: {
    ...process.env, GPUMATES_AGENT_KEY: agentKey, GPUMATES_DASHBOARD_KEY: dashboardKey,
  } });
  let logs = "";
  for (const stream of [host.stdout, host.stderr]) stream.on("data", (data) => { logs += data; });
  for (let retries = 0; retries < 150 && host.exitCode == null; retries++) {
    if (await fetch(url + "/health").then((r) => r.ok).catch(() => false)) break;
    await wait(200);
  }
  assert.equal(host.exitCode, null, logs);
  const first = await get();
  assert.equal(first.status, 200, logs);
  const sample = await first.json();
  assert.ok(maxParallel > 1, "at least two worker requests must overlap");
  assert.deepEqual(sample.nodes.map((device) => device.node.name), ["PC1", "PC2", "PC3", "PC4"]);
  assert.equal(sample.nodes[2].online, true, "an empty GPU array is valid telemetry");
  assert.equal(sample.nodes[3].error, "unauthorized");
  assert.equal(sample.totals.gpuCount, 2);
  assert.equal(sample.totals.weightedGpuUtilizationPct, 50, "unknown load is not zero");
  for (const headers of requests) {
    assert.equal(headers["x-gpumates-agent-key"], agentKey);
    assert.equal(headers["x-gpumates-key"], undefined);
  }
  assert.deepEqual(await (await get()).json(), sample);
  assert.equal(requests.length, 3, "second read should hit cache");
  config.nodes = [local, { ...config.nodes[1], name: "Renamed" }];
  await save();
  const updated = await (await get()).json();
  assert.deepEqual(updated.nodes.map((device) => device.node.name), ["PC1", "Renamed"]);
  config.dashboard.allowedClientIps = ["invalid"];
  await save();
  assert.equal((await get()).status, 503, "an invalid config must fail closed");
  config.dashboard.allowedClientIps = [];
  config.nodes = [local];
  await save();
  assert.equal((await (await get()).json()).nodes.length, 1, "recovers without restarting");
});
