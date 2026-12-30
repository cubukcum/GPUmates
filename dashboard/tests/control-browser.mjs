// Optional UI smoke test. Uses Playwright with installed Edge and only local, simulated responses.
import { createRequire } from "node:module";
import assert from "node:assert/strict";
import path from "node:path";
const { chromium } = createRequire(import.meta.url)("playwright");
const root = path.resolve(import.meta.dirname, "../../coordinator/static");
const gpu = [{ name: "NVIDIA GeForce RTX 5070 Ti", memoryTotalMiB: 16384, memoryUsedMiB: 2230 }];
const state = {
  coordinator: { name: "Studio", ip: "192.168.1.10", gpu },
  workers: [
    { name: "Render PC", ip: "192.168.1.11", rpcOnline: true, telemetryOnline: true, gpu, selected: true },
    { name: "Office", ip: "192.168.1.12", rpcOnline: false, telemetryOnline: true, gpu, selected: true },
    { name: "Workshop", ip: "192.168.1.13", rpcOnline: true, telemetryOnline: false, selected: false },
  ],
  services: {
    router: { running: false, mode: "local", workerIps: null, url: null },
    dashboard: { running: true, url: "http://192.168.1.10:18090" },
  },
  setup: { complete: true }, sharing: { enabled: false, chatClientIps: [], dashboardClientIps: ["192.168.1.11"] },
  settings: { autoStartDashboard: true, contextSize: 8192, autoStartRouter: false, routerPort: 18080, dashboardPort: 18090, controlPort: 18091, rpcPort: 50052 },
  models: [{ id: "studio-12b", path: "D:/Models/studio.gguf", sizeBytes: 12345678900, exists: true }],
};
const url = "http://127.0.0.1:18091/";
const token = "test-browser-token";

async function main() {
  const browser = await chromium.launch({ channel: "msedge", headless: true });
  try {
    const page = await browser.newPage({ viewport: { width: 1366, height: 820 } });
    page.setDefaultTimeout(5000);
    const errors = [];
    page.on("pageerror", (e) => errors.push(e.message));
    page.on("dialog", (dialog) => dialog.accept());
    const screenshot = async (name) => {
      if (process.env.SCREENSHOT_DIR) await page.screenshot({ path: path.join(process.env.SCREENSHOT_DIR, name + ".png"), fullPage: true });
    };
    await page.route("**/*", async (route) => {
      const request = route.request();
      if (!request.url().startsWith(url)) return route.abort();
      const file = new URL(request.url()).pathname.slice(1);
      if (!file || /^assets\/[\w.-]+$/.test(file)) return route.fulfill({ path: path.join(root, file || "index.html") });
      assert.equal(request.headers()["x-gpumates-control-token"], token);
      if (file === "api/v1/status") return route.fulfill({ json: state });
      assert.equal(request.headers()["x-gpumates-control"], "1");
      const body = request.postDataJSON();
      const router = state.services.router;
      switch (file) {
        case "api/v1/workers/add": state.workers.push({ ...body, selected: true, rpcOnline: false, telemetryOnline: false }); break;
        case "api/v1/workers/update": Object.assign(state.workers.find((w) => w.ip === body.originalIp), body); break;
        case "api/v1/workers/remove": state.workers = state.workers.filter((w) => w.ip !== body.ip); break;
        case "api/v1/settings/save":
          if (body.selectedWorkerIps) state.workers.forEach((w) => w.selected = body.selectedWorkerIps.includes(w.ip));
          else Object.assign(state.settings, body);
          break;
        case "api/v1/router/start":
          assert.ok(body.workerIps.every((ip) => state.workers.some((w) => w.ip === ip && w.rpcOnline)));
          state.workers.forEach((w) => w.selected = body.workerIps.includes(w.ip));
          Object.assign(router, { running: true, workerIps: body.workerIps, url: "http://127.0.0.1:18080" });
          break;
        case "api/v1/router/stop": Object.assign(router, { running: false, workerIps: null, url: null }); break;
        case "api/v1/sharing/apply":
          assert.deepEqual(Object.keys(body).sort(), ["chatClientIps", "dashboardClientIps", "enabled"]);
          state.sharing = { ...body, firewallUpdateRequired: false };
          break;
        case "api/v1/secrets/save": assert.equal(new Set(Object.values(body)).size, 3); state.setup.complete = true; break;
        default: throw new Error(file);
      }
      return route.fulfill({ json: { ok: true } });
    });
    const button = (name) => page.getByRole("button", { name, exact: true });
    const click = (name) => button(name).click();
    const checkWidth = async () => assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
    await page.goto(url + "#token=" + token);
    await button("Select available").waitFor();
    assert.equal(page.url(), url);
    await page.getByText("Local chat · Port 18080", { exact: true }).waitFor();
    assert.ok(await button("Start router").isDisabled());
    await screenshot("devices");
    await click("Troubleshoot Office");
    await page.getByText("GPU connection offline").waitFor();
    await screenshot("troubleshoot");
    await click("Check again");
    await click("Cancel");
    await click("Select available");
    await click("Refresh device status");
    await click("Save selection");
    await button("Save selection").waitFor({ state: "hidden" });
    assert.deepEqual(state.workers.map((w) => w.selected), [true, false, true]);
    await click("Start router");
    await button("Stop router").waitFor();
    assert.deepEqual(state.services.router.workerIps, ["192.168.1.11", "192.168.1.13"]);
    await click("Main PC only");
    await click("Restart router");
    await button("Restart router").waitFor({ state: "hidden" });
    assert.deepEqual(state.services.router.workerIps, []);
    await click("Stop router");
    await button("Start router").waitFor();
    await click("Add worker");
    const dialog = page.getByRole("dialog");
    await dialog.getByLabel("Worker name").fill("Lab 2");
    await dialog.getByLabel("Private IPv4 address").fill("10.0.0.08");
    await dialog.getByText("Add worker", { exact: true }).last().click();
    await dialog.getByRole("alert").waitFor();
    await dialog.getByLabel("Private IPv4 address").fill("10.0.0.8");
    await dialog.getByRole("button", { name: "Add worker" }).click();
    await click("Troubleshoot Lab 2");
    await dialog.getByLabel("Worker name").fill("Lab 3");
    await dialog.getByLabel("Private IPv4 address").fill("10.0.0.9");
    await click("Save changes");
    await click("Troubleshoot Lab 3");
    await click("Remove");
    await dialog.waitFor({ state: "hidden" });
    assert.equal(state.workers.length, 3);
    state.sharing.firewallUpdateRequired = true;
    await click("Refresh device status");
    await click("Review sharing");
    await page.getByRole("columnheader", { name: /Chat.*18080/ }).waitFor();
    await page.getByRole("columnheader", { name: /Dashboard.*18090/ }).waitFor();
    await click("Apply sharing & firewall");
    await page.getByText("The ports changed.", { exact: false }).waitFor({ state: "hidden" });
    assert.ok(await button("Apply sharing & firewall").isDisabled());
    assert.equal(state.sharing.firewallUpdateRequired, false);
    assert.deepEqual(state.sharing.dashboardClientIps, ["192.168.1.11"]);
    await page.getByLabel("Dashboard for 192.168.1.11").uncheck();
    await click("Apply sharing & firewall");
    await page.waitForFunction(() => document.querySelector(".access")?.closest("fieldset")?.disabled === false);
    assert.deepEqual(state.sharing.dashboardClientIps, []);
    await click("Settings");
    await page.getByText("Chat 18080 · Dashboard 18090 · Control Center 18091", { exact: true }).waitFor();
    await page.getByLabel("Context size (tokens)").fill("16384");
    await click("Save defaults");
    await button("Save defaults").waitFor({ state: "hidden" });
    assert.equal(state.settings.contextSize, 16384);
    await click("Dark mode");
    await click("Devices");
    await screenshot("dark");
    await click("Dark mode");
    for (const width of [980, 800, 721, 390, 320]) {
      await page.setViewportSize({ width, height: 800 });
      for (const section of ["Settings", "Sharing", "Models", "Devices"]) {
        await click(section);
        await checkWidth();
      }
      if (width === 390) await screenshot("mobile");
    }
    state.workers = [];
    state.models = [];
    state.setup.complete = false;
    state.services.dashboard.running = false;
    await click("Refresh device status");
    await click("Set up keys");
    await click("Generate keys");
    await click("Save keys");
    await button("Replace keys").waitFor();
    assert.ok(state.setup.complete);
    await page.goto(url + "?no-token");
    await page.getByRole("alert").waitFor();
    assert.deepEqual(errors, []);
    console.log("Control Center UI smoke checks passed.");
  } finally { await browser.close(); }
}
main().catch((error) => { console.error(error); process.exitCode = 1; });
