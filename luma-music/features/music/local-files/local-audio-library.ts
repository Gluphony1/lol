export type LocalAudioRecord = {
  id: string;
  name: string;
  type: string;
  size: number;
  lastModified: number;
  relativePath: string;
  blob: Blob;
};

const DATABASE_NAME = "luma-local-audio-library";
const DATABASE_VERSION = 1;
const STORE_NAME = "tracks";
const AUDIO_EXTENSIONS = /\.(?:aac|aif|aiff|alac|flac|m4a|mp3|oga|ogg|opus|wav|weba|wma)$/i;

function stableFileId(file: File, relativePath: string) {
  const source = `${relativePath}\u0000${file.name}\u0000${file.size}\u0000${file.lastModified}`;
  let hash = 2166136261;
  for (let index = 0; index < source.length; index += 1) {
    hash ^= source.charCodeAt(index);
    hash = Math.imul(hash, 16777619);
  }
  return `local-${(hash >>> 0).toString(36)}`;
}

function openDatabase() {
  return new Promise<IDBDatabase>((resolve, reject) => {
    if (typeof indexedDB === "undefined") {
      reject(new Error("This browser does not support a persistent local music library."));
      return;
    }
    const request = indexedDB.open(DATABASE_NAME, DATABASE_VERSION);
    request.onupgradeneeded = () => {
      const database = request.result;
      if (!database.objectStoreNames.contains(STORE_NAME)) {
        const store = database.createObjectStore(STORE_NAME, { keyPath: "id" });
        store.createIndex("name", "name", { unique: false });
      }
    };
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error || new Error("Could not open the local music library."));
    request.onblocked = () => reject(new Error("Close other Luma tabs to update the local music library."));
  });
}

function isAudioFile(file: File) {
  return file.type.startsWith("audio/") || AUDIO_EXTENSIONS.test(file.name);
}

export async function saveLocalAudioFiles(files: File[]) {
  const database = await openDatabase();
  const records = files.filter(isAudioFile).map((file): LocalAudioRecord => {
    const relativePath = (file as File & { webkitRelativePath?: string }).webkitRelativePath || file.name;
    return {
      id: stableFileId(file, relativePath),
      name: file.name,
      type: file.type || "application/octet-stream",
      size: file.size,
      lastModified: file.lastModified,
      relativePath,
      blob: file.slice(0, file.size, file.type || "application/octet-stream"),
    };
  });

  await new Promise<void>((resolve, reject) => {
    const transaction = database.transaction(STORE_NAME, "readwrite");
    const store = transaction.objectStore(STORE_NAME);
    for (const record of records) store.put(record);
    transaction.oncomplete = () => resolve();
    transaction.onerror = () => reject(transaction.error || new Error("Could not save these audio files."));
    transaction.onabort = () => reject(transaction.error || new Error("The local music library could not be updated."));
  }).finally(() => database.close());

  return records.length;
}

export async function readLocalAudioFiles() {
  const database = await openDatabase();
  try {
    return await new Promise<LocalAudioRecord[]>((resolve, reject) => {
      const request = database.transaction(STORE_NAME, "readonly").objectStore(STORE_NAME).getAll();
      request.onsuccess = () => {
        const records = (request.result as LocalAudioRecord[]).filter((record) => record?.blob instanceof Blob);
        records.sort((first, second) => first.name.localeCompare(second.name, undefined, { sensitivity: "base" }));
        resolve(records);
      };
      request.onerror = () => reject(request.error || new Error("Could not read the local music library."));
    });
  } finally {
    database.close();
  }
}

export async function clearLocalAudioFiles() {
  const database = await openDatabase();
  try {
    await new Promise<void>((resolve, reject) => {
      const transaction = database.transaction(STORE_NAME, "readwrite");
      transaction.objectStore(STORE_NAME).clear();
      transaction.oncomplete = () => resolve();
      transaction.onerror = () => reject(transaction.error || new Error("Could not clear the local music library."));
      transaction.onabort = () => reject(transaction.error || new Error("Could not clear the local music library."));
    });
  } finally {
    database.close();
  }
}
