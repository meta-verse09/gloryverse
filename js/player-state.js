/**
 * Glory Verse — Shared Supabase Player Economy State Module
 *
 * Satu sumber kebenaran untuk Energy, Gold, dan jumlah shift UTC hari ini
 * di sidebar/topbar SELURUH halaman Glory Verse.
 *
 * - Memakai Edge Function `smooth-service` (action: "state").
 * - Header apikey & Authorization memakai publishable key Supabase (TIDAK ADA service_role key).
 * - Token login Firebase dikirim lewat header `x-firebase-token`.
 * - Request dideduplikasi per UID: setiap halaman cukup 1 panggilan `action: "state"`.
 */

export const SUPABASE_STATE_CONFIG = Object.freeze({
  URL: "https://gfhcqbosxtcuvxttmzsm.supabase.co",
  PUBLISHABLE_KEY: "sb_publishable_yFwUs9GLJb8PvnB5Qj8rAA_vLF32P6l",
  EDGE_URL: "https://gfhcqbosxtcuvxttmzsm.supabase.co/functions/v1/smooth-service",
});

let cachedState = null;
let cachedUid = null;
let inFlightPromise = null;
let inFlightUid = null;
let lastFailed = false;

function setTextById(id, val) {
  const el = document.getElementById(id);
  if (el) el.textContent = val;
}

export function extractBootstrapInitial(profile) {
  if (!profile || typeof profile !== "object") return undefined;
  return {
    energy: Number(profile.energy ?? 100),
    gold: Number(profile.gold ?? 10),
    economic_score: Number(profile.economic_score ?? 0),
    gathering_skill: Number(profile.gathering_skill ?? 0),
  };
}

export function stripFirestoreEconomyFields(profile) {
  if (!profile || typeof profile !== "object") return {};
  const {
    energy: _e,
    gold: _g,
    shifts_worked_today: _sw,
    economic_score: _eco,
    gathering_skill: _sk,
    org_bonus: _ob,
    ...rest
  } = profile;
  return rest;
}

export function getCachedPlayerState() {
  return cachedState;
}

export function isPlayerStateFailed() {
  return lastFailed;
}

export function setCachedPlayerState(state, uid = null) {
  if (!state) return;
  if (uid) cachedUid = uid;
  cachedState = {
    utcDate: state.utcDate || cachedState?.utcDate || "",
    player: {
      energy: Number(state.player?.energy ?? cachedState?.player?.energy ?? 0),
      gold: Number(state.player?.gold ?? cachedState?.player?.gold ?? 0),
      economic_score: Number(state.player?.economic_score ?? cachedState?.player?.economic_score ?? 0),
      gathering_skill: Number(state.player?.gathering_skill ?? cachedState?.player?.gathering_skill ?? 0),
      country_bonus: Number(state.player?.country_bonus ?? cachedState?.player?.country_bonus ?? 0),
      org_bonus: Number(state.player?.org_bonus ?? cachedState?.player?.org_bonus ?? 0),
    },
    shiftsToday: Array.isArray(state.shiftsToday) ? state.shiftsToday : (cachedState?.shiftsToday || []),
    shiftsWorkedToday: Number(
      state.shiftsWorkedToday ??
        (Array.isArray(state.shiftsToday) ? state.shiftsToday.length : (cachedState?.shiftsWorkedToday ?? 0))
    ),
  };
  lastFailed = false;
  window.dispatchEvent(new CustomEvent("gv:player-state-updated", { detail: { state: cachedState, failed: false } }));
}

export function clearCachedPlayerState() {
  cachedState = null;
  cachedUid = null;
  inFlightPromise = null;
  inFlightUid = null;
  lastFailed = false;
}

/**
 * Ambil state pemain dari Edge Function `smooth-service` (action: "state").
 * Request yang bersamaan atau sudah ada di cache untuk UID yang sama tidak dikirim ulang.
 */
export async function fetchPlayerStateFromSupabase(firebaseUser, options = {}) {
  if (!firebaseUser) {
    throw new Error("Silakan login Google terlebih dahulu.");
  }

  const uid = firebaseUser.uid || null;
  const force = options.force === true;

  if (!force && cachedState && cachedUid && uid && cachedUid === uid) {
    return cachedState;
  }

  if (!force && inFlightPromise && inFlightUid && uid && inFlightUid === uid) {
    return inFlightPromise;
  }

  const reqPromise = (async () => {
    const idToken = await firebaseUser.getIdToken();
    const initial = options.initial ? extractBootstrapInitial(options.initial) : undefined;
    const bodyPayload = initial ? { action: "state", initial } : { action: "state" };

    let res;
    try {
      res = await fetch(SUPABASE_STATE_CONFIG.EDGE_URL, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          apikey: SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY,
          Authorization: `Bearer ${SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY}`,
          "x-firebase-token": idToken,
        },
        body: JSON.stringify(bodyPayload),
      });
    } catch {
      throw new Error(
        "Edge Function smooth-service di Supabase belum bisa dihubungi (pastikan sudah di-deploy dan CORS aktif)."
      );
    }

    let data = null;
    try {
      data = await res.json();
    } catch {
      throw new Error(`Respons Edge Function tidak valid (HTTP ${res.status}).`);
    }

    if (!res.ok || !data || data.ok !== true) {
      throw new Error(data?.error || `Permintaan ditolak oleh Supabase (HTTP ${res.status}).`);
    }

    const shiftsToday = Array.isArray(data.shifts_today) ? data.shifts_today : [];
    const normalized = {
      utcDate: data.utc_date || "",
      player: {
        energy: Number(data.player?.energy ?? 0),
        gold: Number(data.player?.gold ?? 0),
        economic_score: Number(data.player?.economic_score ?? 0),
        gathering_skill: Number(data.player?.gathering_skill ?? 0),
        country_bonus: Number(data.player?.country_bonus ?? 0),
        org_bonus: Number(data.player?.org_bonus ?? 0),
      },
      shiftsToday,
      shiftsWorkedToday: shiftsToday.length,
    };

    cachedUid = uid;
    cachedState = normalized;
    lastFailed = false;
    window.dispatchEvent(new CustomEvent("gv:player-state-updated", { detail: { state: normalized, failed: false } }));
    return normalized;
  })();

  inFlightUid = uid;
  inFlightPromise = reqPromise;

  try {
    return await reqPromise;
  } catch (err) {
    if (cachedUid === uid) cachedState = null;
    lastFailed = true;
    window.dispatchEvent(new CustomEvent("gv:player-state-updated", { detail: { state: null, failed: true, error: err } }));
    throw err;
  } finally {
    if (inFlightPromise === reqPromise) {
      inFlightPromise = null;
      inFlightUid = null;
    }
  }
}

/**
 * Render Energy, Gold, dan status Shift di sidebar/topbar.
 * - state ada  -> tampilkan angka Supabase
 * - loading    -> tampilkan "..." / "Memuat Shift..."
 * - failed     -> tampilkan "-" / "Gagal Memuat Shift"
 */
export function renderSidebarPlayerState(state, failed = false) {
  const eb = document.getElementById("stat-energy-bar");
  const ss = document.getElementById("work-shift-status");
  const ssMain = document.getElementById("work-shift-status-main");

  if (state && state.player) {
    const energy = Number(state.player.energy ?? 0);
    const gold = Number(state.player.gold ?? 0);
    const sw = Number(
      state.shiftsWorkedToday ?? (Array.isArray(state.shiftsToday) ? state.shiftsToday.length : 0)
    );

    setTextById("stat-energy-val", energy + "%");
    if (eb) eb.style.width = Math.min(100, Math.max(0, energy)) + "%";
    setTextById("stat-gold", gold.toFixed(2));

    const shiftClass = sw >= 2 ? "label label-danger" : "label label-info";
    const shiftText = sw >= 2 ? "Shift Hari Ini Selesai (2/2)" : `Shift Sisa: ${2 - sw} Kali`;
    if (ss) {
      ss.className = shiftClass;
      ss.textContent = shiftText;
    }
    if (ssMain) {
      ssMain.className = shiftClass;
      ssMain.textContent = shiftText;
    }
    return;
  }

  setTextById("stat-energy-val", failed ? "-" : "...");
  if (eb) eb.style.width = "0%";
  setTextById("stat-gold", failed ? "-" : "...");

  if (ss) {
    ss.className = failed ? "label label-danger" : "label label-light";
    ss.textContent = failed ? "Gagal Memuat Shift" : "Memuat Shift...";
  }
  if (ssMain) {
    ssMain.className = failed ? "label label-danger" : "label label-light";
    ssMain.textContent = failed ? "Gagal Memuat Shift" : "Memuat Shift...";
  }
}

export function renderSidebarGuestState() {
  clearCachedPlayerState();
  setTextById("stat-energy-val", "-");
  const eb = document.getElementById("stat-energy-bar");
  if (eb) eb.style.width = "0%";
  setTextById("stat-gold", "0.00");

  const ss = document.getElementById("work-shift-status");
  if (ss) {
    ss.className = "label label-light";
    ss.textContent = "Silakan Login untuk Bekerja";
  }
  const ssMain = document.getElementById("work-shift-status-main");
  if (ssMain) {
    ssMain.className = "label label-light";
    ssMain.textContent = "Status Shift: Login untuk melihat";
  }
}

/**
 * Tampilkan placeholder loading segera, panggil smooth-service (action: "state") sekali,
 * lalu perbarui sidebar/topbar dari hasil Supabase (atau tampilkan error "-" / "Gagal Memuat Shift").
 */
export async function syncSidebarPlayerState(firebaseUser, options = {}) {
  if (!firebaseUser) {
    renderSidebarGuestState();
    return null;
  }
  renderSidebarPlayerState(null, false);
  try {
    const state = await fetchPlayerStateFromSupabase(firebaseUser, options);
    renderSidebarPlayerState(state, false);
    return state;
  } catch (err) {
    console.warn("Gagal memuat state pemain dari Supabase smooth-service:", err);
    renderSidebarPlayerState(null, true);
    if (options.swallowError === false) throw err;
    return null;
  }
}
