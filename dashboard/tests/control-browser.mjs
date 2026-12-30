// Optional UI smoke test. Uses Playwright with installed Edge and only local, simulated responses.
import { createRequire } from "node:module";
import { randomBytes, randomUUID } from "node:crypto";
import assert from "node:assert/strict";
import path from "node:path";
const { chromium } = createRequire(import.meta.url)("playwright");
const root = path.resolve(import.meta.dirname, "../../coordinator/static");
const gpu = [{ name: "NVIDIA GeForce RTX 5070 Ti", memoryTotalMiB: 16384, memoryUsedMiB: 2230 }];
const state = {
  sessionId: randomUUID(),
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
let token = randomBytes(32).toString("base64");
const launchUrl = () => url + "#token=" + encodeURIComponent(token);

async function main() {
  const browser = await chromium.launch({ channel: "msedge", headless: true });
  try {
    const errors = [];
    const apiCalls = new WeakMap();
    let failHealth = false;
    let shutdown = false;
    const handleRoute = async (route) => {
      const request = route.request();
      if (!request.url().startsWith(url)) return route.abort();
      const file = new URL(request.url()).pathname.slice(1);
      if (!file || /^assets\/[\w.-]+$/.test(file)) return route.fulfill({ path: path.join(root, file || "index.html") });
      const presented = request.headers()["x-gpumates-control-token"];
      if (file === "health") {
        assert.equal(presented, undefined);
        if (failHealth) return route.fulfill({ status: 503 });
        return route.fulfill({ json: { status: "ok", schemaVersion: 1, sessionId: state.sessionId } });
      }
      const tab = request.frame().page();
      apiCalls.set(tab, (apiCalls.get(tab) ?? 0) + 1);
      if (presented !== token) return route.fulfill({ status: 403, json: { error: "forbidden" } });
      if (file === "api/v1/status") return route.fulfill({ json: state });
      assert.equal(request.headers()["x-gpumates-control"], "1");
      const body = request.postDataJSON();
      const router = state.services.router;
      switch (file) {
        case "api/v1/shutdown": shutdown = true; break;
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
          state.sharing = { ...body, firewallUpdateRequired: false, identityReviewRequired: false };
          break;
        case "api/v1/secrets/save": assert.equal(new Set(Object.values(body)).size, 3); state.setup.complete = true; break;
        default: throw new Error(file);
      }
      return route.fulfill({ json: { ok: true } });
    };
    const openProfile = async () => {
      const context = await browser.newContext({ viewport: { width: 1366, height: 820 } });
      context.setDefaultTimeout(5000);
      context.on("weberror", (event) => errors.push(event.error().message));
      context.on("dialog", (dialog) => dialog.accept());
      await context.route("**/*", handleRoute);
      return context;
    };
    const profile = await openProfile();
    const openTab = async (address = url, context = profile) => {
      const tab = await context.newPage();
      await tab.goto(address);
      return tab;
    };
    const expectUnpaired = async (tab) => {
      await tab.getByRole("heading", { name: "Open GPUmates Coordinator" }).waitFor();
      await tab.getByRole("alert").filter({ hasText: "Start menu" }).waitFor();
      assert.ok(!apiCalls.has(tab), "Unpaired tab attempted to access the control API");
      await tab.close();
    };
    let page = await openTab(launchUrl());
    const screenshot = async (name) => {
      if (process.env.SCREENSHOT_DIR) await page.screenshot({ path: path.join(process.env.SCREENSHOT_DIR, name + ".png"), fullPage: true });
    };
    const button = (name) => page.getByRole("button", { name, exact: true });
    const click = (name) => button(name).click();
    const checkWidth = async () => assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
    await button("Select available").waitFor();
    assert.equal(page.url(), url);
    const storage = await page.evaluate(() => JSON.stringify([localStorage, sessionStorage]));
    assert.ok(!storage.includes(token));
    assert.deepEqual(await profile.cookies(), []);
    await page.reload();
    await button("Select available").waitFor();
    await page.close();
    page = await openTab();
    await button("Select available").waitFor();
    const unpaired = await openProfile();
    await expectUnpaired(await openTab(url, unpaired));
    const rejected = await openTab(url + "#token=invalid", unpaired);
    await rejected.getByRole("alert").waitFor();
    assert.equal(rejected.url(), url);
    await rejected.close();
    await expectUnpaired(await openTab(url, unpaired));
    await unpaired.close();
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
    await page.getByText("Network settings changed.", { exact: false }).waitFor({ state: "hidden" });
    assert.ok(await button("Apply sharing & firewall").isDisabled());
    assert.equal(state.sharing.firewallUpdateRequired, false);
    state.sharing.firewallUpdateRequired = true;
    state.sharing.identityReviewRequired = true;
    await click("Devices");
    await click("Refresh device status");
    await page.getByText("Automatic startup is paused.", { exact: false }).waitFor();
    await click("Review sharing");
    await page.getByText("Check the saved clients", { exact: false }).waitFor();
    await click("Apply sharing & firewall");
    await page.getByText("Check the saved clients", { exact: false }).waitFor({ state: "hidden" });
    assert.equal(state.sharing.identityReviewRequired, false);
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
    await page.close();

    // A transient health failure should keep the session available for retry.
    failHealth = true;
    page = await openTab();
    await button("Try again").waitFor();
    assert.ok(!apiCalls.has(page));
    failHealth = false;
    await click("Try again");
    await button("Devices").waitFor();
    await page.close();

    // A restarted controller must not receive the previous session's token.
    state.sessionId = randomUUID();
    token = randomBytes(32).toString("base64");
    await expectUnpaired(await openTab());

    // A delayed rejection in the old tab must not erase the new login.
    const oldTab = await openTab(launchUrl());
    await oldTab.getByRole("button", { name: "Devices", exact: true }).waitFor();
    state.sessionId = randomUUID();
    token = randomBytes(32).toString("base64");
    page = await openTab(launchUrl());
    await button("Devices").waitFor();
    await oldTab.getByRole("button", { name: "Refresh device status" }).click();
    await oldTab.getByRole("alert").waitFor();
    await oldTab.close();
    await page.reload();
    await button("Devices").waitFor();
    await page.close();

    // Rejecting a cached token must clear it even if the session ID matches.
    token = randomBytes(32).toString("base64");
    page = await openTab();
    await page.getByRole("alert").waitFor();
    assert.equal(apiCalls.get(page), 1);
    await page.close();
    await expectUnpaired(await openTab());

    page = await openTab(launchUrl());
    await click("Settings");
    await click("Shut down Control Center");
    await page.getByRole("heading", { name: "Control Center stopped" }).waitFor();
    assert.ok(shutdown);
    await page.close();
    await expectUnpaired(await openTab());

    // Browser policy may block persistent storage. The launcher must still work.
    const restricted = await openProfile();
    await restricted.addInitScript(() => {
      Object.defineProperty(window, "indexedDB", { get() { throw new DOMException("Blocked", "SecurityError"); } });
    });
    page = await openTab(launchUrl(), restricted);
    await button("Devices").waitFor();
    assert.equal(page.url(), url);
    await page.close();
    await expectUnpaired(await openTab(url, restricted));
    await restricted.close();
    assert.deepEqual(errors, []);
    console.log("Control Center UI, refresh, reopen and session isolation checks passed.");
  } finally { await browser.close(); }
}
main().catch((error) => { console.error(error); process.exitCode = 1; });
