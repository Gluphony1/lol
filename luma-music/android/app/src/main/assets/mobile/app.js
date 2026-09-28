const $ = (id) => document.getElementById(id);
const audio = $("audio");
audio.volume = 0.58;
const native = window.LumaDevice || null;
const state = {
  view: "online", shelf: "liked", online: [], device: [],
  current: null, queue: [], request: 0, playing: false,
  position: 0, duration: 0, shuffle: false, repeat: false,
  liked: readList("luma-android-liked"),
  recent: readList("luma-android-recent"),
  lyrics: [],
};

function readList(key) {
  try {
    const value = JSON.parse(localStorage.getItem(key) || "[]");
    return Array.isArray(value) ? value : [];
  } catch { return []; }
}
function saveLibrary() {
  localStorage.setItem("luma-android-liked", JSON.stringify(state.liked));
  localStorage.setItem("luma-android-recent", JSON.stringify(state.recent));
}
function time(seconds) {
  return Number.isFinite(seconds) && seconds >= 0
    ? `${Math.floor(seconds / 60)}:${String(Math.floor(seconds % 60)).padStart(2, "0")}`
    : "0:00";
}
function setMessage(value) { $("message").textContent = value; }
function isLocal(track) { return track?.source === "device" || track?.videoId?.startsWith("local:"); }
function isLiked(track) { return state.liked.some((item) => item.videoId === track.videoId); }
function topArtist() {
  const counts = new Map();
  state.recent.forEach((track) => {
    const artist = track?.artist && track.artist !== "<unknown>" ? track.artist : "";
    if (artist) counts.set(artist, (counts.get(artist) || 0) + 1);
  });
  return [...counts].sort((left, right) => right[1] - left[1])[0]?.[0] || "—";
}
function toggleLike(track) {
  state.liked = isLiked(track)
    ? state.liked.filter((item) => item.videoId !== track.videoId)
    : [track, ...state.liked].slice(0, 300);
  saveLibrary();
  renderTracks();
  renderPlayer();
}
function artElement(track, className) {
  const art = document.createElement("span");
  art.className = `art ${className}${isLocal(track) ? " local-art" : ""}`;
  if (!isLocal(track)) {
    const image = document.createElement("img");
    image.src = track.cover || `https://i.ytimg.com/vi/${encodeURIComponent(track.videoId)}/hqdefault.jpg`;
    image.alt = "";
    image.loading = "lazy";
    art.append(image);
  }
  return art;
}
function setArt(container, track) {
  container.replaceChildren();
  container.classList.toggle("local-art", isLocal(track));
  if (!isLocal(track)) {
    const image = document.createElement("img");
    image.src = track.cover || `https://i.ytimg.com/vi/${encodeURIComponent(track.videoId)}/hqdefault.jpg`;
    image.alt = "";
    container.append(image);
  }
}
function sourceItems() {
  if (state.view === "device") return state.device;
  if (state.view === "library") return state.shelf === "liked" ? state.liked : state.recent;
  return state.online;
}
function filteredItems() {
  const query = $("search-input").value.trim().toLocaleLowerCase();
  const source = sourceItems();
  if (!query || state.view === "online") return source;
  return source.filter((item) => `${item.title} ${item.artist} ${item.album || ""}`.toLocaleLowerCase().includes(query));
}
function renderTracks() {
  const list = $("tracks");
  list.replaceChildren();
  list.classList.toggle("album-grid", state.view === "online");
  const items = filteredItems();
  if (!items.length && !$("message").textContent) {
    setMessage(state.view === "device"
      ? "No hay archivos de audio en el teléfono. Añade canciones y toca actualizar."
      : state.view === "library" ? "Todavía no hay canciones aquí." : "Busca una canción o elige un estilo.");
  }
  items.forEach((track, index) => {
    const row = document.createElement("div");
    row.className = `track${state.current?.videoId === track.videoId ? " selected" : ""}`;
    row.style.setProperty("--i", index);
    row.append(artElement(track, "track-art"));
    if (state.view === "online") {
      const play = document.createElement("span");
      play.className = "track-play";
      play.textContent = state.current?.videoId === track.videoId && state.playing ? "Ⅱ" : "▶";
      row.append(play);
    }
    const copy = document.createElement("div");
    copy.className = "track-copy";
    const title = document.createElement("strong");
    title.textContent = track.title || "Sin título";
    const artist = document.createElement("small");
    artist.textContent = track.artist && track.artist !== "<unknown>" ? track.artist : "Artista desconocido";
    copy.append(title, artist);
    const duration = document.createElement("span");
    duration.className = "track-duration";
    duration.textContent = time(track.durationSeconds);
    const heart = document.createElement("button");
    heart.className = `track-like${isLiked(track) ? " liked" : ""}`;
    heart.textContent = isLiked(track) ? "♥" : "♡";
    heart.setAttribute("aria-label", isLiked(track) ? "Quitar de favoritas" : "Añadir a favoritas");
    heart.onclick = (event) => { event.stopPropagation(); toggleLike(track); };
    row.append(copy, duration, heart);
    row.onclick = () => playTrack(track, items);
    list.append(row);
  });
}
function setView(view) {
  state.view = view;
  $("connection-label").textContent = view === "device" ? "EN TU TELÉFONO" : view === "library" ? "TU MÚSICA" : "EN LÍNEA";
  $("search-input").value = "";
  document.querySelectorAll(".bottom-nav button").forEach((button) =>
    button.classList.toggle("active", button.dataset.view === view));
  $("quick-searches").hidden = view !== "online";
  $("library-tabs").hidden = view !== "library";
  $("refresh").hidden = view === "library";
  $("page-label").textContent = view === "online" ? "LUMA / MÚSICA" : view === "device" ? "SIN CONEXIÓN" : "TU COLECCIÓN";
  $("page-title").textContent = view === "online" ? "Pon algo bueno." : view === "device" ? "En el teléfono" : "Tu biblioteca";
  $("page-description").textContent = view === "online"
    ? "Tu música empieza aquí. Elige una canción y dale play."
    : view === "device" ? "Reproduce los archivos de audio guardados aquí." : "Tus favoritas y lo que has escuchado.";
  $("search-input").placeholder = view === "online" ? "Busca canciones o artistas" : "Buscar en esta sección";
  $("list-label").textContent = view === "device" ? "ARCHIVOS LOCALES" : view === "library" ? "GUARDADAS" : "DESCUBRIR";
  $("list-title").textContent = view === "device" ? "Tus canciones" : view === "library"
    ? state.shelf === "liked" ? "Favoritas" : "Recientes" : "Canciones para ti";
  setMessage("");
  renderTracks();
  if (view === "device" && native) {
    setMessage("Leyendo archivos de audio…");
    native.loadLibrary();
  }
}
async function searchOnline(query) {
  const request = ++state.request;
  setMessage("Buscando canciones…");
  try {
    const response = await fetch(`/search?q=${encodeURIComponent(query)}`);
    const payload = await response.json();
    if (request !== state.request) return;
    if (!response.ok) throw new Error(payload.error || "No se pudo buscar");
    state.online = Array.isArray(payload.tracks) ? payload.tracks : [];
    if (!state.current && state.online.length) {
      state.current = state.online[0];
      state.queue = [...state.online];
      state.duration = state.current.durationSeconds || 0;
      renderPlayer();
    }
    setMessage(state.online.length ? "" : "No se encontraron canciones. Prueba otro nombre.");
    renderTracks();
  } catch (error) {
    if (request !== state.request) return;
    setMessage(`No se pudo cargar música: ${error.message}`);
  }
}
function discover() {
  setView("online");
  const recentOnline = state.recent.find((track) => !isLocal(track));
  const seed = recentOnline?.artist || "Bad Bunny";
  $("list-title").textContent = recentOnline ? `Más de ${seed}` : "Para empezar";
  void searchOnline(seed);
}
function renderPlayer() {
  const track = state.current;
  $("mini-player").hidden = !track;
  $("now-card").hidden = !track;
  $("stat-liked").textContent = String(state.liked.length);
  $("stat-recent").textContent = String(state.recent.length);
  $("stat-artist").textContent = topArtist();
  if (!track) return;
  setArt($("mini-art"), track);
  setArt($("sheet-art"), track);
  setArt($("hero-art"), track);
  $("mini-title").textContent = $("sheet-title").textContent = track.title;
  $("mini-artist").textContent = $("sheet-artist").textContent = track.artist && track.artist !== "<unknown>" ? track.artist : "Artista desconocido";
  $("hero-title").textContent = track.title;
  $("hero-artist").textContent = track.artist && track.artist !== "<unknown>" ? track.artist : "Artista desconocido";
  $("sheet-album").textContent = isLocal(track) ? "ARCHIVO LOCAL" : track.album || "EN LÍNEA";
  $("sheet-source").textContent = isLocal(track) ? "EN EL TELÉFONO" : "EN LÍNEA";
  $("sheet-like").textContent = isLiked(track) ? "♥" : "♡";
  $("sheet-like").style.color = isLiked(track) ? "#f1785d" : "";
  $("hero-like").textContent = isLiked(track) ? "♥" : "♡";
  $("hero-like").classList.toggle("liked", isLiked(track));
  $("hero-like").setAttribute("aria-label", isLiked(track) ? "Quitar de favoritas" : "Añadir a favoritas");
  $("play").textContent = $("mini-play").textContent = state.playing ? "Ⅱ" : "▶";
  $("hero-play").querySelector("span").textContent = state.playing ? "Ⅱ" : "▶";
  $("hero-play").querySelector("b").textContent = state.playing ? "Pausar" : "Escuchar";
  $("play").setAttribute("aria-label", state.playing ? "Pausar" : "Reproducir");
  $("mini-play").setAttribute("aria-label", state.playing ? "Pausar" : "Reproducir");
  $("duration").textContent = time(state.duration || track.durationSeconds);
  $("elapsed").textContent = time(state.position);
  const percent = state.duration ? Math.min(100, state.position / state.duration * 100) : 0;
  $("seek").value = String(Math.round(percent));
  $("mini-progress").style.width = `calc((100% - 20px) * ${percent / 100})`;
  $("lyrics-toggle").hidden = isLocal(track);
}
async function playTrack(track, queue = sourceItems()) {
  state.current = track;
  state.queue = [...queue];
  state.position = 0;
  state.duration = track.durationSeconds || 0;
  state.playing = false;
  state.lyrics = [];
  $("lyrics-panel").hidden = true;
  state.recent = [track, ...state.recent.filter((item) => item.videoId !== track.videoId)].slice(0, 100);
  saveLibrary();
  renderPlayer();
  renderTracks();
  setMessage("");
  if (isLocal(track)) {
    audio.pause();
    audio.removeAttribute("src");
    audio.load();
    if (native) native.play(track.videoId);
    else setMessage("Los archivos del teléfono solo se reproducen en la app Android.");
  } else {
    if (native) native.stop();
    audio.src = `/stream?id=${encodeURIComponent(track.videoId)}`;
    try {
      await audio.play();
    } catch {
      setMessage("No se pudo reproducir esta canción. Prueba otra.");
    }
  }
  if ("mediaSession" in navigator && !isLocal(track)) {
    navigator.mediaSession.metadata = new MediaMetadata({
      title: track.title, artist: track.artist, album: track.album || "Luma",
      artwork: [{ src: track.cover, sizes: "512x512" }],
    });
  }
}
function togglePlayback() {
  if (!state.current) return;
  if (isLocal(state.current)) {
    if (native) state.playing ? native.pause() : native.resume();
  } else if (!audio.getAttribute("src")) {
    void playTrack(state.current, state.queue.length ? state.queue : sourceItems());
  } else if (audio.paused) {
    audio.play().catch(() => setMessage("No se pudo reanudar la canción."));
  } else audio.pause();
}
function stepTrack(direction = 1) {
  if (!state.current || !state.queue.length) return;
  const index = state.queue.findIndex((item) => item.videoId === state.current.videoId);
  const next = state.shuffle && direction > 0
    ? Math.floor(Math.random() * state.queue.length)
    : (index + direction + state.queue.length) % state.queue.length;
  void playTrack(state.queue[next], state.queue);
}
function updateLyricsPosition() {
  if ($("lyrics-panel").hidden || !state.lyrics.length) return;
  let active = -1;
  state.lyrics.forEach((line, index) => {
    if (typeof line.start === "number" && line.start <= state.position + .2) active = index;
  });
  [...$("lyrics-panel").children].forEach((element, index) => element.classList.toggle("active", index === active));
}
async function loadLyrics() {
  if (!state.current || isLocal(state.current)) return;
  const panel = $("lyrics-panel");
  if (!panel.hidden) { panel.hidden = true; return; }
  panel.hidden = false;
  panel.textContent = "Buscando letra…";
  const track = state.current;
  const query = new URLSearchParams({ id: track.videoId, title: track.title, artist: track.artist, duration: String(track.durationSeconds || 0) });
  try {
    const response = await fetch(`/lyrics?${query}`);
    const payload = await response.json();
    if (state.current?.videoId !== track.videoId) return;
    state.lyrics = Array.isArray(payload.lines) ? payload.lines : [];
    panel.replaceChildren();
    if (!state.lyrics.length) {
      panel.textContent = "No hay letra disponible para esta versión.";
      return;
    }
    state.lyrics.forEach((line) => {
      const paragraph = document.createElement("p");
      paragraph.textContent = line.text;
      if (typeof line.start === "number") paragraph.onclick = () => { audio.currentTime = line.start; };
      panel.append(paragraph);
    });
  } catch {
    panel.textContent = "No se pudo cargar la letra.";
  }
}

window.onLumaLibrary = (tracks) => {
  state.device = Array.isArray(tracks) ? tracks : [];
  if (state.view === "device") {
    setMessage(state.device.length ? `${state.device.length} canciones en el teléfono` : "");
    renderTracks();
  }
};
window.onLumaLibraryError = (error) => { if (state.view === "device") setMessage(error); };
window.onLumaPlayerError = (error) => { state.playing = false; renderPlayer(); setMessage(error); };
window.onLumaLocalState = (snapshot) => {
  if (!isLocal(state.current) || snapshot.id !== state.current.videoId) return;
  state.playing = Boolean(snapshot.playing);
  state.position = snapshot.position || 0;
  state.duration = snapshot.duration || state.current.durationSeconds || 0;
  renderPlayer();
};
window.onLumaLocalEnded = () => {
  if (state.repeat) native?.play(state.current.videoId);
  else stepTrack();
};

$("search-form").onsubmit = (event) => {
  event.preventDefault();
  const query = $("search-input").value.trim();
  if (!query) return;
  if (state.view === "online") {
    $("list-label").textContent = "RESULTADOS";
    $("list-title").textContent = query;
    void searchOnline(query);
  } else { setMessage(""); renderTracks(); }
  $("search-input").blur();
};
$("search-input").oninput = () => { if (state.view !== "online") { setMessage(""); renderTracks(); } };
document.querySelectorAll(".quick-searches button").forEach((button) => button.onclick = () => {
  const query = button.dataset.query;
  $("search-input").value = query;
  $("list-label").textContent = "RESULTADOS";
  $("list-title").textContent = query;
  void searchOnline(query);
});
document.querySelectorAll(".bottom-nav button").forEach((button) => button.onclick = () => {
  if (button.dataset.view === "online") discover();
  else setView(button.dataset.view);
});
document.querySelectorAll(".library-tabs button").forEach((button) => button.onclick = () => {
  state.shelf = button.dataset.shelf;
  document.querySelectorAll(".library-tabs button").forEach((tab) => tab.classList.toggle("active", tab === button));
  $("list-title").textContent = state.shelf === "liked" ? "Favoritas" : "Recientes";
  setMessage("");
  renderTracks();
});
$("refresh").onclick = () => {
  if (state.view === "device") native?.loadLibrary();
  else discover();
};
$("mini-open").onclick = () => { $("player-sheet").classList.add("open"); $("player-sheet").setAttribute("aria-hidden", "false"); };
$("sheet-close").onclick = () => { $("player-sheet").classList.remove("open"); $("player-sheet").setAttribute("aria-hidden", "true"); };
$("mini-play").onclick = togglePlayback;
$("hero-play").onclick = togglePlayback;
$("hero-like").onclick = () => state.current && toggleLike(state.current);
$("play").onclick = togglePlayback;
$("previous").onclick = () => stepTrack(-1);
$("next").onclick = () => stepTrack(1);
$("sheet-like").onclick = () => state.current && toggleLike(state.current);
$("shuffle").onclick = () => { state.shuffle = !state.shuffle; $("shuffle").classList.toggle("active", state.shuffle); };
$("repeat").onclick = () => { state.repeat = !state.repeat; $("repeat").classList.toggle("active", state.repeat); };
$("seek").onchange = () => {
  if (!state.current || !state.duration) return;
  const seconds = Math.floor(state.duration * Number($("seek").value) / 100);
  if (isLocal(state.current)) native?.seek(seconds);
  else audio.currentTime = seconds;
};
$("lyrics-toggle").onclick = loadLyrics;
audio.onplay = () => { if (!isLocal(state.current)) { state.playing = true; renderPlayer(); } };
audio.onpause = () => { if (!isLocal(state.current)) { state.playing = false; renderPlayer(); } };
audio.onloadedmetadata = () => { state.duration = audio.duration || state.duration; renderPlayer(); };
audio.ontimeupdate = () => {
  if (isLocal(state.current)) return;
  state.position = audio.currentTime;
  renderPlayer();
  updateLyricsPosition();
};
audio.onended = () => state.repeat ? (audio.currentTime = 0, audio.play()) : stepTrack();
audio.onerror = () => { if (!isLocal(state.current)) { state.playing = false; renderPlayer(); setMessage("La reproducción falló. Prueba otra canción."); } };
if ("mediaSession" in navigator) {
  navigator.mediaSession.setActionHandler("play", togglePlayback);
  navigator.mediaSession.setActionHandler("pause", togglePlayback);
  navigator.mediaSession.setActionHandler("previoustrack", () => stepTrack(-1));
  navigator.mediaSession.setActionHandler("nexttrack", () => stepTrack(1));
}
void fetch("/health").then((response) => $("connection").classList.toggle("offline", !response.ok)).catch(() => $("connection").classList.add("offline"));
discover();
