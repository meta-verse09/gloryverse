/**
 * Glory Verse — Daily Region Weather Helper (Gathering Only, UTC)
 *
 * ATURAN TERKUNCI:
 * - Cuaca ditentukan per region per hari berdasarkan tanggal UTC server.
 * - Hanya mempengaruhi hasil Gathering (7 resource panen). Extraction & kategori
 *   lain TIDAK terpengaruh (pengali selalu 100%).
 * - Jenis cuaca & pengali:
 *     cerah       -> Cerah (110%)
 *     berawan     -> Berawan (100%)
 *     hujan       -> Hujan (85%)
 *     hujan_lebat -> Hujan Lebat (70%)
 *     kemarau     -> Kemarau (60%)
 * - Prakiraan besok: ~70% tepat, ~30% meleset 1 tingkat ke cuaca terdekat.
 *   Hasil shift SELALU memakai cuaca AKTUAL hari ini, bukan prakiraan.
 * - Sumber utama adalah RPC Supabase `get_region_weather`. Bila file SQL
 *   `supabase/region-weather.sql` belum dijalankan, helper menyediakan fallback
 *   hash deterministik lokal (tidak memakai Math.random) agar UI tetap stabil
 *   saat di-refresh.
 */

import { SUPABASE_STATE_CONFIG } from "./player-state.js";

export const WEATHER_CATALOG = Object.freeze([
  Object.freeze({ code: "cerah", label: "Cerah", multiplierPct: 110, multiplier: 1.1 }),
  Object.freeze({ code: "berawan", label: "Berawan", multiplierPct: 100, multiplier: 1.0 }),
  Object.freeze({ code: "hujan", label: "Hujan", multiplierPct: 85, multiplier: 0.85 }),
  Object.freeze({ code: "hujan_lebat", label: "Hujan Lebat", multiplierPct: 70, multiplier: 0.7 }),
  Object.freeze({ code: "kemarau", label: "Kemarau", multiplierPct: 60, multiplier: 0.6 }),
]);

export const GATHERING_WEATHER_RESOURCES = Object.freeze([
  "cereal",
  "coffee",
  "cotton",
  "herbs",
  "vegetables",
  "grapes",
  "wood",
]);

const WEATHER_MAP = Object.freeze(
  Object.fromEntries(WEATHER_CATALOG.map((w) => [w.code, w]))
);

// Ikon SVG kecil inline statis per jenis cuaca (tidak memakai gambar latar)
const WEATHER_SVG_PATHS = Object.freeze({
  cerah:
    '<svg class="gv-weather-svg" viewBox="0 0 24 24" width="14" height="14" aria-hidden="true">' +
    '<circle cx="12" cy="12" r="4.5" fill="#f59e0b" stroke="#b45309" stroke-width="1.5"/>' +
    '<path d="M12 2.5v2.5M12 19v2.5M4.5 12H2M22 12h-2.5M5.6 5.6l1.8 1.8M16.6 16.6l1.8 1.8M18.4 5.6l-1.8 1.8M7.4 16.6l-1.8 1.8" stroke="#d97706" stroke-width="1.7" stroke-linecap="round"/>' +
    "</svg>",
  berawan:
    '<svg class="gv-weather-svg" viewBox="0 0 24 24" width="14" height="14" aria-hidden="true">' +
    '<path d="M7 18h10.5a4 4 0 0 0 .5-7.97A5.5 5.5 0 0 0 7.4 8.5 3.8 3.8 0 0 0 7 18Z" fill="#cbd5e1" stroke="#475569" stroke-width="1.6" stroke-linejoin="round"/>' +
    "</svg>",
  hujan:
    '<svg class="gv-weather-svg" viewBox="0 0 24 24" width="14" height="14" aria-hidden="true">' +
    '<path d="M6.8 14.2h10.6a3.5 3.5 0 0 0 .4-6.97A5 5 0 0 0 8.2 6.1a3.4 3.4 0 0 0-1.4 8.1Z" fill="#93c5fd" stroke="#1d4ed8" stroke-width="1.5" stroke-linejoin="round"/>' +
    '<path d="M8.5 17.5l-1 2.8M12.5 17.5l-1 2.8M16.5 17.5l-1 2.8" stroke="#2563eb" stroke-width="1.8" stroke-linecap="round"/>' +
    "</svg>",
  hujan_lebat:
    '<svg class="gv-weather-svg" viewBox="0 0 24 24" width="14" height="14" aria-hidden="true">' +
    '<path d="M6.5 13.5h11a3.4 3.4 0 0 0 .4-6.77A4.9 4.9 0 0 0 8.1 5.6a3.3 3.3 0 0 0-1.6 7.9Z" fill="#64748b" stroke="#1e293b" stroke-width="1.5" stroke-linejoin="round"/>' +
    '<path d="M7.8 16l-1.6 4.2M11.6 16l-1.6 4.2" stroke="#1d4ed8" stroke-width="1.8" stroke-linecap="round"/>' +
    '<path d="M15.4 14.8l-1.3 3h2l-1.4 3.2" fill="none" stroke="#f59e0b" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"/>' +
    "</svg>",
  kemarau:
    '<svg class="gv-weather-svg" viewBox="0 0 24 24" width="14" height="14" aria-hidden="true">' +
    '<circle cx="12" cy="9.5" r="4" fill="#fb923c" stroke="#c2410c" stroke-width="1.5"/>' +
    '<path d="M12 2.5v2M5.5 9.5H3.5M20.5 9.5h-2M7.2 4.7l1.3 1.3M16.8 4.7l-1.3 1.3" stroke="#ea580c" stroke-width="1.6" stroke-linecap="round"/>' +
    '<path d="M4 17.5h16M5.5 20.5h4l1.5-2 2 2h5.5" fill="none" stroke="#9a3412" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/>' +
    "</svg>",
});

export function getWeatherMeta(code) {
  const clean = String(code || "").trim().toLowerCase();
  return WEATHER_MAP[clean] || WEATHER_MAP.berawan;
}

export function getWeatherSvg(code) {
  const clean = String(code || "").trim().toLowerCase();
  return WEATHER_SVG_PATHS[clean] || WEATHER_SVG_PATHS.berawan;
}

/**
 * Konversi nama region tampilan ke ID region standar Supabase.
 */
export function normalizeWeatherRegionId(regionName) {
  const raw = String(regionName || "").trim().toLowerCase();
  if (!raw) return "reg_id_capital";
  const cleaned = raw.replace(/\s*\([^)]*\)\s*/g, "").trim();
  if (cleaned === "capital" || cleaned === "reg_id_capital" || cleaned.startsWith("jakarta")) {
    return "reg_id_capital";
  }
  if (cleaned === "reg_id_bandung" || cleaned.startsWith("bandung")) {
    return "reg_id_bandung";
  }
  if (/^reg_[a-z0-9_-]+$/.test(cleaned)) {
    return cleaned;
  }
  const slug = cleaned.replace(/[^a-z0-9]+/g, "_").replace(/^_+|_+$/g, "");
  return slug ? `reg_id_${slug}` : "reg_id_capital";
}

function round2(n) {
  return Math.round(Number(n) * 100) / 100;
}

/**
 * Kalkulasi murni dampak cuaca pada hasil Gathering:
 * - Hasil setelah cuaca = normalOutput * (multiplierPct / 100)
 * - Hasil aktual tidak boleh melebihi sisa stok region
 * - Stok region berkurang sebesar hasil AKTUAL yang diterima player (bukan normal)
 */
export function applyWeatherMultiplier(normalOutput, weatherCodeOrPct, stockRemaining) {
  const normal = Math.max(0, Number(normalOutput) || 0);
  const stock = Math.max(0, Number(stockRemaining) || 0);
  const multPct =
    typeof weatherCodeOrPct === "number"
      ? weatherCodeOrPct
      : getWeatherMeta(weatherCodeOrPct).multiplierPct;
  const afterWeather = round2(normal * (multPct / 100));
  const actualOutput = round2(Math.min(afterWeather, stock));
  const stockAfter = round2(Math.max(0, stock - actualOutput));
  return {
    normalOutput: round2(normal),
    multiplierPct: multPct,
    afterWeather,
    actualOutput,
    stockBefore: round2(stock),
    stockAfter,
  };
}

// Hash deterministik murni untuk preview fallback sebelum SQL region-weather.sql dijalankan
function stableBucket(seed) {
  let h = 2166136261;
  for (let i = 0; i < seed.length; i++) {
    h ^= seed.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return (h >>> 0) % 100;
}

function formatUtcDate(d) {
  return d.toISOString().slice(0, 10);
}

function computeLocalDeterministicWeather(regionId, utcDateStr) {
  const wb = stableBucket(`gv_weather_v1|${regionId}|${utcDateStr}`);
  let idx = 4;
  if (wb < 25) idx = 0;
  else if (wb < 50) idx = 1;
  else if (wb < 72) idx = 2;
  else if (wb < 88) idx = 3;

  const fb = stableBucket(`gv_forecast_v1|${regionId}|${utcDateStr}`);
  let fIdx = idx;
  if (fb >= 70 && fb < 85) fIdx = idx <= 0 ? 1 : idx - 1;
  else if (fb >= 85) fIdx = idx >= 4 ? 3 : idx + 1;

  const actual = WEATHER_CATALOG[idx];
  const forecast = WEATHER_CATALOG[fIdx];
  return { actual, forecast };
}

function buildFallbackWeatherPayload(regionId, now = new Date()) {
  const today = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate()));
  const tomorrow = new Date(today.getTime() + 86400000);
  const tStr = formatUtcDate(today);
  const mStr = formatUtcDate(tomorrow);
  const tW = computeLocalDeterministicWeather(regionId, tStr);
  const mW = computeLocalDeterministicWeather(regionId, mStr);

  return {
    ok: true,
    source: "fallback-deterministic",
    region_id: regionId,
    utc_date: tStr,
    today: {
      utc_date: tStr,
      weather_code: tW.actual.code,
      label: tW.actual.label,
      multiplier_pct: tW.actual.multiplierPct,
      multiplier: tW.actual.multiplier,
      forecast_code: tW.forecast.code,
      forecast_label: tW.forecast.label,
    },
    tomorrow: {
      utc_date: mStr,
      forecast_code: mW.forecast.code,
      forecast_label: mW.forecast.label,
    },
  };
}

/**
 * Ambil cuaca hari ini & prakiraan besok dari RPC Supabase `get_region_weather`.
 * Fail-soft ke hash deterministik bila file SQL region-weather.sql belum dijalankan.
 */
export async function fetchRegionWeather(regionId, options = {}) {
  const cleanId = normalizeWeatherRegionId(regionId);
  const supabaseUrl = options.supabaseUrl || SUPABASE_STATE_CONFIG.URL;
  const publishableKey = options.publishableKey || SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY;

  try {
    const res = await fetch(`${supabaseUrl}/rest/v1/rpc/get_region_weather`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        apikey: publishableKey,
        Accept: "application/json",
      },
      body: JSON.stringify({ p_region_id: cleanId }),
    });
    if (res.ok) {
      const data = await res.json();
      if (data && data.ok === true && data.today && data.tomorrow) {
        return { ...data, source: "supabase" };
      }
    }
  } catch {
    // Fallback deterministik di bawah agar UI tidak rusak sebelum SQL dijalankan
  }

  return buildFallbackWeatherPayload(cleanId);
}

function setStaticIcon(elId, weatherCode) {
  const el = document.getElementById(elId);
  if (!el) return;
  const safeCode = WEATHER_MAP[String(weatherCode || "").trim().toLowerCase()]
    ? String(weatherCode).trim().toLowerCase()
    : "berawan";
  // Hanya memakai konstanta SVG statis internal (WEATHER_SVG_PATHS), bukan input user
  el.innerHTML = WEATHER_SVG_PATHS[safeCode];
}

function applyWeatherPayloadToDom(payload) {
  if (!payload || !payload.today || !payload.tomorrow) return;
  const todayMeta = getWeatherMeta(payload.today.weather_code);
  const foreMeta = getWeatherMeta(payload.tomorrow.forecast_code);

  const badgeToday = document.getElementById("bank-weather-badge");
  const textToday = document.getElementById("bank-weather-text");
  setStaticIcon("bank-weather-icon", todayMeta.code);
  if (textToday) {
    textToday.textContent = `Cuaca hari ini: ${todayMeta.label} (${todayMeta.multiplierPct}%)`;
  }
  if (badgeToday) {
    badgeToday.dataset.weatherCode = todayMeta.code;
    badgeToday.title = `Cuaca aktual UTC ${payload.today.utc_date} — Pengali panen Gathering ${todayMeta.multiplierPct}%`;
  }

  const badgeFore = document.getElementById("bank-forecast-badge");
  const textFore = document.getElementById("bank-forecast-text");
  setStaticIcon("bank-forecast-icon", foreMeta.code);
  if (textFore) {
    textFore.textContent = `Besok: ${foreMeta.label}`;
  }
  if (badgeFore) {
    badgeFore.dataset.weatherCode = foreMeta.code;
    badgeFore.title = `Prakiraan cuaca UTC ${payload.tomorrow.utc_date} (~70% tepat, bisa meleset 1 tingkat)`;
  }

  window.dispatchEvent(new CustomEvent("gv:region-weather-updated", { detail: payload }));
}

function extractRegionFromTitle() {
  const el = document.getElementById("bank-page-title");
  if (!el || !el.textContent) return "Jakarta";
  const parts = el.textContent.split(" - ");
  return parts.length >= 2 ? parts[parts.length - 1].trim() : "Jakarta";
}

/**
 * Inisialisasi otomatis badge cuaca & prakiraan di halaman Gathering.
 * Mendeteksi perubahan region pada judul halaman (`#bank-page-title`) dan
 * selalu menampilkan cuaca sesuai region aktif player.
 */
export function initGatheringWeatherBadges() {
  if (typeof document === "undefined") return;
  let lastRegionId = null;

  const refreshForCurrentRegion = async (force = false) => {
    const regionId = normalizeWeatherRegionId(extractRegionFromTitle());
    if (!force && regionId === lastRegionId) return;
    lastRegionId = regionId;
    const payload = await fetchRegionWeather(regionId);
    // Pastikan region belum berubah selama await berlangsung
    if (normalizeWeatherRegionId(extractRegionFromTitle()) === regionId) {
      applyWeatherPayloadToDom(payload);
    }
  };

  refreshForCurrentRegion(true);

  const titleEl = document.getElementById("bank-page-title");
  if (titleEl && typeof MutationObserver !== "undefined") {
    const obs = new MutationObserver(() => {
      refreshForCurrentRegion(false);
    });
    obs.observe(titleEl, { childList: true, characterData: true, subtree: true });
  }

  // Segarkan otomatis jika hari UTC berganti saat halaman terbuka lama
  setInterval(() => refreshForCurrentRegion(true), 5 * 60 * 1000);
}
