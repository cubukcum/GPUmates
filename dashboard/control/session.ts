// The launcher authorizes one controller process. Keep its credential scoped
// to this browser profile and port, never in a cookie shared by loopback apps.
type SavedSession = {
  id: string;
  key: CryptoKey;
  iv: Uint8Array<ArrayBuffer>;
  encrypted: ArrayBuffer;
};

const encoder = new TextEncoder();

async function access<T>(mode: IDBTransactionMode, operation: (store: IDBObjectStore) => IDBRequest<T>) {
  const db = await new Promise<IDBDatabase>((resolve, reject) => {
    const open = indexedDB.open("gpumates-control", 1);
    open.onupgradeneeded = () => open.result.createObjectStore("sessions", { keyPath: "id" });
    open.onsuccess = () => resolve(open.result);
    open.onerror = () => reject(open.error);
    open.onblocked = () => reject(new Error("Browser storage is busy."));
  });
  try {
    return await new Promise<T>((resolve, reject) => {
      const transaction = db.transaction("sessions", mode);
      const request = operation(transaction.objectStore("sessions"));
      transaction.oncomplete = () => resolve(request.result);
      transaction.onabort = () => reject(transaction.error);
    });
  } finally {
    db.close();
  }
}

async function controllerId(signal: AbortSignal) {
  const response = await fetch("/health", { signal, cache: "no-store", redirect: "error" });
  const health = response.ok ? await response.json() as { status?: string; sessionId?: string } : null;
  if (health?.status !== "ok" || typeof health.sessionId !== "string" || !health.sessionId) {
    throw new Error("Could not verify the running Control Center. Try again.");
  }
  return health.sessionId;
}

export async function rememberSession(id: string, token: string) {
  try {
    const key = await crypto.subtle.generateKey({ name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"]);
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const algorithm = { name: "AES-GCM", iv, additionalData: encoder.encode(id) };
    const encrypted = await crypto.subtle.encrypt(algorithm, key, encoder.encode(token));
    await access("readwrite", (store) => {
      store.clear();
      return store.put({ id, key, iv, encrypted } satisfies SavedSession);
    });
  } catch {
    // A browser with site storage disabled can still use the launcher tab.
  }
}

export async function forgetSession(id: string | null) {
  // Only remove this session. Another tab may already have a new one.
  if (id) await access("readwrite", (store) => store.delete(id)).catch(() => {});
}

export async function resumeSession(signal: AbortSignal) {
  const [saved]: SavedSession[] = await access("readonly", (store) => store.getAll()).catch(() => []);
  if (!saved) return null;
  // A network error is temporary. Keep the record and let the user retry.
  const id = await controllerId(signal);
  if (id === saved.id) {
    try {
      const algorithm = { name: "AES-GCM", iv: saved.iv, additionalData: encoder.encode(id) };
      const bytes = await crypto.subtle.decrypt(algorithm, saved.key, saved.encrypted);
      return { id, token: new TextDecoder().decode(bytes) };
    } catch { /* Discard unreadable site data. */ }
  }
  await forgetSession(saved.id);
  return null;
}
