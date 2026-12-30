import { useCallback, useEffect, useRef, useState } from "react";
import type { Status } from "./cluster";
import { forgetSession, rememberSession, resumeSession } from "./session";

let token = new URLSearchParams(window.location.hash.slice(1)).get("token");
let sessionId: string | null = null;
if (window.location.hash) window.history.replaceState(null, "", window.location.pathname + window.location.search);
const sessionHint = "Use the Start menu or desktop shortcut on the main PC to connect this browser. Then you can refresh or reopen this page while the Control Center is running.";
class SessionRequired extends Error {}

async function endSession() {
  token = null;
  const id = sessionId;
  sessionId = null;
  await forgetSession(id);
}

type Result = Record<string, unknown>;
type Notice = { error?: boolean; text: string };
type Action = () => Promise<Result>;

async function request(path: string, body?: object, signal?: AbortSignal): Promise<Result> {
  if (!token) throw new SessionRequired(sessionHint);
  const headers = new Headers({ "X-GPUmates-Control-Token": token });
  if (body) {
    headers.set("Content-Type", "application/json");
    headers.set("X-GPUmates-Control", "1");
  }
  const response = await fetch("/api/v1/" + path, {
    method: body ? "POST" : "GET", headers, cache: "no-store", redirect: "error",
    body: body ? JSON.stringify(body) : undefined, signal,
  });
  if (response.status === 403 || response.status === 401) {
    await endSession();
    throw new SessionRequired(sessionHint);
  }
  const value = await response.json() as Result;
  if (!response.ok) throw new Error(String(value.message || value.error || "Request failed."));
  return value;
}

export const post = (path: string, body = {}) => request(path, body);
export const message = (error: unknown) => error instanceof Error ? error.message : "The Control Center did not respond.";

export function useControl() {
  const [status, setStatus] = useState<Status | null>(null);
  const [updated, setUpdated] = useState<Date>();
  const [problem, setProblem] = useState("");
  const [session, setSession] = useState<"active" | "unpaired" | "stopped">("active");
  const [pending, setPending] = useState("");
  const [checking, setChecking] = useState(false);
  const [notice, notify] = useState<Notice | null>(null);
  const reading = useRef<AbortController | null>(null);
  const writing = useRef(false);
  const stopped = useRef(false);

  const refresh = useCallback(async (manual = false) => {
    if (reading.current || writing.current || stopped.current) return;
    const controller = new AbortController();
    reading.current = controller;
    const timeout = setTimeout(() => controller.abort(), 12000);
    if (manual) setChecking(true);
    try {
      if (!token) {
        const saved = await resumeSession(controller.signal);
        if (reading.current !== controller) return;
        if (!saved) throw new SessionRequired(sessionHint);
        token = saved.token;
        sessionId = saved.id;
      }
      const data = await request("status", undefined, controller.signal);
      if (reading.current !== controller) return;
      const next = (data.status ?? data) as Status;
      if (!next.coordinator || !next.services?.router || !next.services.dashboard ||
          !next.setup || !next.sharing || !next.settings || !Array.isArray(next.workers) ||
          !Array.isArray(next.models)) throw new Error("The coordinator returned an unexpected status. Try again.");
      if (!sessionId && typeof data.sessionId === "string" && data.sessionId) {
        sessionId = data.sessionId;
        await rememberSession(sessionId, token);
        if (reading.current !== controller) return;
      }
      setStatus(next);
      setUpdated(new Date());
      setProblem("");
    } catch (error) {
      if (reading.current !== controller) return;
      if (error instanceof SessionRequired) {
        setStatus(null);
        setSession("unpaired");
      }
      setProblem(controller.signal.aborted ? "The status check timed out." : message(error));
    } finally {
      clearTimeout(timeout);
      if (reading.current === controller) {
        reading.current = null;
        setChecking(false);
      }
    }
  }, []);

  useEffect(() => {
    if (session !== "active") return;
    const check = () => {
      if (!document.hidden) void refresh();
    };
    const initial = setTimeout(check, 0);
    const timer = setInterval(check, 4000);
    document.addEventListener("visibilitychange", check);
    return () => {
      clearTimeout(initial);
      clearInterval(timer);
      document.removeEventListener("visibilitychange", check);
      reading.current?.abort();
      reading.current = null;
    };
  }, [refresh, session]);

  useEffect(() => {
    if (!notice || notice.error) return;
    const timer = setTimeout(() => notify(null), 5000);
    return () => clearTimeout(timer);
  }, [notice]);

  const run = useCallback(async (label: string, action: Action, success?: string, inlineError = false) => {
    if (writing.current || stopped.current) return;
    writing.current = true;
    // A slow poll from before a change must never overwrite its result.
    reading.current?.abort();
    reading.current = null;
    setChecking(false);
    setPending(label);
    notify(null);
    try {
      const result = await action();
      if (result.cancelled !== true) {
        const text = success ?? result.message;
        if (typeof text === "string" && text) notify({ text });
      }
      return result;
    } catch (error) {
      if (inlineError) throw error;
      notify({ error: true, text: message(error) });
    } finally {
      writing.current = false;
      // Also re-read after a partial failure, e.g. router started but dashboard failed.
      await refresh();
      setPending("");
    }
  }, [refresh]);

  const shutdown = async () => {
    if (!window.confirm("Shut down the Control Center? The router and dashboard will keep their current state.")) return;
    await run("Shutting down", async () => {
      const result = await post("shutdown");
      stopped.current = true;
      await endSession();
      setSession("stopped");
      setStatus(null);
      setProblem("Open GPUmates Coordinator from the Start menu or desktop to start it again.");
      return result;
    });
  };
  return { status, updated, problem, pending, checking, refresh, notice, notify, run, shutdown, session };
}

export type Control = ReturnType<typeof useControl> & { status: Status };
