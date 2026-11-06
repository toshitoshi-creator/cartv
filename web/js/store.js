// Small persistence layer: IndexedDB for large data (playlists), localStorage for prefs.
const DB_NAME = 'cartv';
const STORE = 'kv';
let dbPromise = null;

function openDB() {
  if (dbPromise) return dbPromise;
  dbPromise = new Promise((resolve) => {
    try {
      const req = indexedDB.open(DB_NAME, 1);
      req.onupgradeneeded = () => req.result.createObjectStore(STORE);
      req.onsuccess = () => resolve(req.result);
      req.onerror = () => resolve(null);
    } catch {
      resolve(null);
    }
  });
  return dbPromise;
}

const memory = new Map();

export async function idbGet(key) {
  const db = await openDB();
  if (!db) return memory.get(key);
  return new Promise((resolve) => {
    try {
      const req = db.transaction(STORE).objectStore(STORE).get(key);
      req.onsuccess = () => resolve(req.result);
      req.onerror = () => resolve(memory.get(key));
    } catch {
      resolve(memory.get(key));
    }
  });
}

export async function idbSet(key, value) {
  memory.set(key, value);
  const db = await openDB();
  if (!db) return;
  await new Promise((resolve) => {
    try {
      const tx = db.transaction(STORE, 'readwrite');
      tx.objectStore(STORE).put(value, key);
      tx.oncomplete = resolve;
      tx.onerror = resolve;
    } catch {
      resolve();
    }
  });
}

export async function idbClear() {
  memory.clear();
  const db = await openDB();
  if (!db) return;
  await new Promise((resolve) => {
    try {
      const tx = db.transaction(STORE, 'readwrite');
      tx.objectStore(STORE).clear();
      tx.oncomplete = resolve;
      tx.onerror = resolve;
    } catch {
      resolve();
    }
  });
}

export function prefGet(key, fallback) {
  try {
    const v = localStorage.getItem('cartv.' + key);
    return v === null ? fallback : JSON.parse(v);
  } catch {
    return fallback;
  }
}

export function prefSet(key, value) {
  try {
    localStorage.setItem('cartv.' + key, JSON.stringify(value));
  } catch {
    /* storage unavailable */
  }
}

export function prefClear() {
  try {
    Object.keys(localStorage).filter((k) => k.startsWith('cartv.')).forEach((k) => localStorage.removeItem(k));
  } catch {
    /* ignore */
  }
}
