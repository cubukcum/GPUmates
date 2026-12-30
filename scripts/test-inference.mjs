// Optional Windows smoke test using the upstream llama.cpp test model.
// All listeners, staged data and child processes belong to this test.
import assert from "node:assert/strict";
import {spawn, spawnSync} from "node:child_process";
import {createHash, randomUUID} from "node:crypto";
import {mkdtempSync, readFileSync, writeFileSync} from "node:fs";
import net from "node:net";
import {createRequire} from "node:module";
import path from "node:path";
import {setTimeout as delay} from "node:timers/promises";

const root = path.resolve(import.meta.dirname, "..");
const model = path.join(root, "results/stories15M.gguf");
assert.equal(createHash("sha256").update(readFileSync(model)).digest("hex"),
    "61b50d457809a5194818fd22e6724b456cd7bb9a6264c52c8110684c53f3704a");
const folder = mkdtempSync(path.join(root, "results/inference-"));
const host = "127.0.0.1";
const key = randomUUID();
const env = {...process.env, LOCALAPPDATA:folder, LLAMA_CACHE:folder, LLAMA_ARG_LOG_VERBOSITY:"4"};
// Avoid leaking pwsh 7 module definitions into a Windows PowerShell 5.1 child.
for(const name of Object.keys(env)) if(name.toLowerCase()==="psmodulepath") delete env[name];
const serverExe = path.join(root,"runtime/llama-server.exe");
const workerExe = path.join(root,"runtime/ggml-rpc-server.exe");
const ps = path.join(process.env.SystemRoot,"System32/WindowsPowerShell/v1.0/powershell.exe");
const children = [];
const ports = [];
function reachable(port) {
  return new Promise(resolve=>{
    const socket=net.connect({host,port},()=>{socket.destroy();resolve(true)});
    socket.on("error",()=>resolve(false));
  });
}
async function verifyBrowser(port) {
  const {chromium}=createRequire(import.meta.url)("playwright");
  const browser=await chromium.launch({channel:"msedge",headless:true});
  try {
    const origin="http://"+host+":"+port;
    const page=await browser.newPage({viewport:{width:1280,height:800}});
    const errors=[];
    page.on("pageerror",error=>errors.push(error.message));
    await page.route("**/*",route=>{
      if(new URL(route.request().url()).origin!==origin) return route.abort();
      return route.continue();
    });
    await page.goto(origin,{waitUntil:"domcontentloaded"});
    await page.locator("gpumates-gpu-bar").waitFor({state:"visible",timeout:10000});
    await page.getByRole("button",{name:"Enter API Key"}).click({timeout:10000});
    await page.locator("#api-key-input").fill(key);
    await page.locator("#api-key-input").press("Enter");
    await page.locator("#api-key-input").waitFor({state:"hidden",timeout:10000});
    await page.locator('textarea:visible,[contenteditable="true"]:visible').first().waitFor({timeout:10000});
    await page.screenshot({path:path.join(folder,"chat.png")});
    assert.deepEqual(errors,[]);
    console.log("[PASS] Edge authenticated, displayed the chat input and GPU bar with no JavaScript errors.");
  } finally {await browser.close()}
}
function launch(exe,args,extra) {
  const process = spawn(exe,args,{env:{...env,...extra},cwd:folder,windowsHide:true});
  const child = {process,output:""};
  children.push(child);
  for (const stream of [process.stdout,process.stderr]) stream.on("data",data=>{child.output += data});
  return child;
}
async function freePort() {
  const probe=net.createServer();
  await new Promise((resolve,reject)=>probe.on("error",reject).listen(0,host,resolve));
  const port=probe.address().port;
  await new Promise(resolve=>probe.close(resolve));
  ports.push(port);
  return port;
}
async function wait(child,check) {
  const until=Date.now()+40000;
  while(Date.now()<until) {
    if(child.process.exitCode!==null) throw new Error("Unexpected exit "+child.process.exitCode);
    if(await check()) return;
    await delay(200);
  }
  throw new Error("Timed out waiting for "+path.basename(child.process.spawnfile));
}
function stop(child) {
  if(child?.process.exitCode===null && !child.stopped) {
    // The PowerShell script may own the router and an inference child.
    const result=spawnSync(path.join(process.env.SystemRoot,"System32/taskkill.exe"),
      ["/PID",String(child.process.pid),"/T","/F"],{windowsHide:true,encoding:"utf8"});
    // A model child can finish exiting between taskkill's enumeration and
    // shutdown. Verify the listeners have actually closed in the final check.
    if(result.status!==0 && !child.process.killed) child.process.kill();
    child.stopped=true;
  }
}
const rpc = await freePort();
const endpoint = host+":"+rpc;
const preset=path.join(folder,"test.ini");
writeFileSync(preset,"version = 1\n[smoke]\nmodel = "+model.replaceAll("\\","/")+"\n");
async function runRouter(useWorker) {
  const port = await freePort();
  const file = path.join(folder,"router.json");
  writeFileSync(file,JSON.stringify({schemaVersion:1, workerIps:[], listenHost:host,port,contextSize:512,
    presetPath:preset,tensorSplit:"",dashboardBaseUrl:"http://127.0.0.1:8090"}));
  const args = ["-NoProfile","-NonInteractive","-ExecutionPolicy","Bypass","-File"];
  if(useWorker) args.push(path.join(root,"scripts/Start-ModelRouter.ps1"),"-WorkerIP",host,"-RpcPort",String(rpc),
      "-PresetPath",preset,"-ListenHost",host,"-Port",String(port),"-ContextSize","512","-TensorSplit","1,1",
      "-DashboardBaseUrl","http://127.0.0.1:8090");
  else args.push(path.join(root,"scripts/Start-ModelRouterFromControl.ps1"),"-RuntimeConfigPath",file);
  const router=launch(ps,args,useWorker ? {LLAMA_API_KEY:key} : {GPUMATES_LLAMA_API_KEY:key});
  async function request(route,body,auth=true,code=200) {
    const response=await fetch("http://"+host+":"+port+route,{method:body?"POST":"GET",
      headers:{...(auth?{Authorization:"Bearer "+key}:{}),...(body?{"Content-Type":"application/json"}:{})},
      body:body?JSON.stringify(body):undefined,signal:AbortSignal.timeout(45000)});
    const text=await response.text();
    assert.equal(response.status,code,route+" "+response.status+" "+text.slice(0,250));
    return text;
  }
  await wait(router,async()=>{try {await request("/health",null,false);return true}catch{return false}});
  const html=await request("/",null,false);
  assert.match(html,/gpumates-dashboard-url/);
  assert.ok(html.includes("http://127.0.0.1:8090"));
  const manifest=JSON.parse(readFileSync(path.join(root,"chat/static/gpumates-build.json"),"utf8"));
  for(const item of manifest.files.filter(x=>/\.(?:css|js)$/.test(x.path))) {
    const text=await request("/"+item.path,null,false);
    if(item.path==="sw.js"||item.path==="service-worker.js") assert.ok(!text.includes("__GPUMATES_INDEX_REVISION__"));
    else assert.equal(createHash("sha256").update(text).digest("hex"),item.sha256);
  }
  await request("/models",null,false,401);
  if(!useWorker && process.argv.includes("--browser")) await verifyBrowser(port);
  const models=JSON.parse(await request("/models"));
  assert.ok(JSON.stringify(models).includes("smoke"));
  await request("/models/load",{model:"smoke"});
  const result=JSON.parse(await request("/completion",{model:"smoke",prompt:"Once upon a time",n_predict:8,temperature:0}));
  assert.ok(result.tokens_predicted>0);
  await request("/models/unload",{model:"smoke"});
  await wait(router,async()=>/"value"\s*:\s*"unloaded"/.test(await request("/models")));
  if(useWorker) assert.ok(/RPC[0-9]+.*model buffer|layer \d+ (?:is )?assigned to device RPC[0-9]+/i.test(router.output),
      "Could not verify assignment of model layers to the worker.");
  console.log("[PASS]",useWorker?"GPU with loopback worker":"Main GPU only",
    "authenticated model API, public chat assets, load, "+result.tokens_predicted+" generated tokens and unload.");
  stop(router);
  await delay(400);
}
try {
  await runRouter(false);
  const worker=launch(workerExe,["-H",host,"-p",String(rpc),"-d","CUDA0"],{GPUMATES_RPC_COORDINATOR:host});
  await wait(worker,()=>reachable(rpc));
  // A different loopback peer must be disconnected before any RPC exchange.
  await new Promise((resolve,reject)=>{
    const socket=net.connect({host,port:rpc,localAddress:"127.0.0.2"});
    let connected=false;
    socket.setTimeout(4000,()=>{socket.destroy();reject(new Error("Unexpected peer was left connected"))});
    socket.on("connect",()=>{connected=true});
    socket.on("error",e=>{if(e.code!=="ECONNRESET")reject(e)});
    socket.on("close",()=>connected?resolve():reject(new Error("Worker was unavailable")));
  });
  const devices=spawnSync(serverExe,["--rpc",endpoint,"--list-devices"],{cwd:folder,env,windowsHide:true,timeout:20000,encoding:"utf8"});
  assert.equal(devices.status,0,devices.stderr);
  assert.match(devices.stdout+devices.stderr,/RPC0/);
  console.log("[PASS] Rejected a different source IP and enumerated the allowed coordinator's RPC GPU.");
  await runRouter(true);
} finally {
  for(const child of children.reverse()) {
    stop(child);
    const output=child.output.replaceAll(key,"[test key]");
    writeFileSync(path.join(folder,child.process.pid+".log"),output);
    if(!child.stopped && child.process.exitCode!==null && child.process.exitCode!==0) console.error(output.slice(-550));
  }
  for(const port of ports) {
    for(let n=0;n<10 && await reachable(port);n++) await delay(200);
    assert.equal(await reachable(port),false,"Test service still listening on "+port);
  }
  console.log("Test logs",folder);
}
