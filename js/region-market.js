/**
 * Glory Verse — Region Master & Pasar Region Client Helper
 *
 * - Pembacaan publik (regions, region_listings, region_transactions) lewat
 *   Supabase REST API (SELECT-only).
 * - Perubahan data (pasang dijual, ubah harga, batalkan listing, beli region)
 *   selalu melewati Edge Function `smooth-service` dengan Firebase ID token
 *   di header `x-firebase-token` (RPC dikunci khusus service_role).
 * - Semua operasi waktu memakai UTC.
 * - Ibu kota tidak pernah memiliki master, tidak dapat dijual, dan tidak dapat dibeli.
 */

import { SUPABASE_STATE_CONFIG } from "./player-state.js";

export const DEFAULT_REGION_IMAGES = Object.freeze({
  reg_id_capital: "/assets/region-jakarta.jpg",
  reg_id_bandung: "/assets/region-bandung.jpg",
  reg_ph_iloilo: "/assets/region-iloilo.jpg",
});

export const WAR_SAFE_SHIELD_URL = "/assets/war-safe-shield.jpg";

export function isWarSafeActive(warSafe, nowMs = Date.now()) {
  if (!warSafe || !warSafe.active_until) return false;
  const endMs = Date.parse(warSafe.active_until);
  return Number.isFinite(endMs) && endMs > nowMs;
}

export function formatWarSafeUtc(iso) {
  if (!iso) return "-";
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return "-";
  return d.toISOString().replace("T", " ").slice(0, 16) + " UTC";
}

export function getRegionImageUrl(region) {
  const raw = String(region?.image_url || "").trim();
  if (raw && (raw.startsWith("/assets/") || /^https?:\/\//i.test(raw))) {
    return raw;
  }
  const id = String(region?.region_id || "").trim().toLowerCase();
  return DEFAULT_REGION_IMAGES[id] || "/assets/region-bandung.jpg";
}

export function normalizeRegionIdForMaster(regionName) {
  const raw = String(regionName || "").trim().toLowerCase();
  if (!raw) return "reg_id_capital";
  const cleaned = raw.replace(/\s*\([^)]*\)\s*/g, "").trim();
  if (cleaned === "capital" || cleaned === "reg_id_capital" || cleaned.startsWith("jakarta")) {
    return "reg_id_capital";
  }
  if (cleaned === "reg_id_bandung" || cleaned.startsWith("bandung")) {
    return "reg_id_bandung";
  }
  if (cleaned === "reg_ph_iloilo" || cleaned.startsWith("iloilo")) {
    return "reg_ph_iloilo";
  }
  if (/^reg_[a-z0-9_-]+$/.test(cleaned)) {
    return cleaned;
  }
  const slug = cleaned.replace(/[^a-z0-9]+/g, "_").replace(/^_+|_+$/g, "");
  return slug ? `reg_id_${slug}` : "reg_id_capital";
}

function restHeaders() {
  return {
    apikey: SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY,
    Accept: "application/json",
  };
}

async function fetchPublicTable(path) {
  const res = await fetch(`${SUPABASE_STATE_CONFIG.URL}/rest/v1/${path}`, {
    method: "GET",
    headers: restHeaders(),
  });
  if (!res.ok) {
    let detail = `HTTP ${res.status} ${res.statusText}`;
    try {
      const errJson = await res.json();
      if (errJson?.message) detail = `${detail} — ${errJson.message}`;
    } catch {}
    throw new Error(`Gagal membaca ${path.split("?")[0]}: ${detail}`);
  }
  return res.json();
}

/**
 * Ambil seluruh data asli regions (region_masters), listings aktif, dan riwayat
 * transaksi langsung dari Supabase. Bila query gagal, lempar error asli supaya
 * mudah didiagnosis (tidak memakai data contoh/pratinjau).
 */
export async function fetchRegionMarketData() {
  const [regions, listings, transactions] = await Promise.all([
    fetchPublicTable("region_masters?select=*&order=is_capital.desc,region_name.asc"),
    fetchPublicTable("region_listings?select=*&order=updated_at.desc"),
    fetchPublicTable("region_transactions?select=*&order=created_at.desc&limit=50"),
  ]);
  return {
    source: "supabase",
    regions: Array.isArray(regions) ? regions : [],
    listings: Array.isArray(listings) ? listings : [],
    transactions: Array.isArray(transactions) ? transactions : [],
  };
}

/**
 * Ambil data War Safe publik dari public.region_war_safe.
 * Mengembalikan map { [region_id]: row }. Bila tabel belum dibuat di Supabase,
 * kembalikan { available: false, map: {}, error } tanpa mengganggu Pasar Region.
 */
export async function fetchWarSafeMap() {
  try {
    const rows = await fetchPublicTable("region_war_safe?select=*");
    const map = {};
    if (Array.isArray(rows)) {
      rows.forEach((row) => {
        if (row && row.region_id) map[row.region_id] = row;
      });
    }
    return { available: true, map, error: null };
  } catch (err) {
    return { available: false, map: {}, error: err?.message || String(err) };
  }
}

async function callRegionEdge(firebaseUser, payload) {
  if (!firebaseUser) {
    throw new Error("Silakan login Google terlebih dahulu.");
  }
  const idToken = await firebaseUser.getIdToken();
  const res = await fetch(SUPABASE_STATE_CONFIG.EDGE_URL, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      apikey: SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY,
      Authorization: `Bearer ${SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY}`,
      "x-firebase-token": idToken,
    },
    body: JSON.stringify(payload),
  });
  let data = null;
  try {
    data = await res.json();
  } catch {
    throw new Error(`Respons server tidak valid (HTTP ${res.status}).`);
  }
  if (!res.ok || !data || data.ok !== true) {
    throw new Error(data?.error || `Permintaan ditolak (HTTP ${res.status}).`);
  }
  return data.result;
}

export async function listRegionForSale(firebaseUser, regionId, priceGold) {
  const numPrice = Math.round(Number(priceGold) * 100) / 100;
  if (!Number.isFinite(numPrice) || numPrice <= 0) {
    throw new Error("Harga listing harus lebih dari 0 Gold.");
  }
  return callRegionEdge(firebaseUser, {
    action: "region_list",
    regionId,
    priceGold: numPrice,
  });
}

export async function cancelRegionListing(firebaseUser, regionId) {
  return callRegionEdge(firebaseUser, {
    action: "region_cancel",
    regionId,
  });
}

export async function buyRegionListing(firebaseUser, regionId, buyerProfile) {
  return callRegionEdge(firebaseUser, {
    action: "region_buy",
    regionId,
    buyerName: buyerProfile?.name || firebaseUser.displayName || "Player",
    buyerCountryCode: buyerProfile?.countryCode || "ID",
    buyerCountryName: buyerProfile?.countryName || "Indonesia",
  });
}

export async function activateRegionWarSafe(firebaseUser, regionId, durationDays) {
  const days = Number(durationDays);
  if (!Number.isInteger(days) || days < 1 || days > 15) {
    throw new Error("Durasi War Safe harus bilangan bulat 1 sampai 15 hari.");
  }
  return callRegionEdge(firebaseUser, {
    action: "region_war_safe",
    regionId,
    durationDays: days,
  });
}

/**
 * Simulator murni transaksi atomik beli region (sama persis dengan RPC SQL
 * `public.buy_region_listing`) untuk validasi aturan bisnis & pengujian.
 */
export function simulateAtomicRegionPurchase({ region, listing, seller, buyer, utcTime }) {
  const r2 = (n) => Math.round(Number(n) * 100) / 100;
  if (!region || !listing) {
    return { ok: false, error: "Listing region tidak tersedia." };
  }
  if (region.is_capital) {
    return { ok: false, error: "Ibu kota tidak dapat dibeli atau dijual." };
  }
  if (buyer.uid === listing.seller_firebase_uid || buyer.uid === region.master_firebase_uid) {
    return { ok: false, error: "Anda tidak boleh membeli region milik Anda sendiri." };
  }
  const price = r2(listing.price_gold);
  const buyerGold = r2(buyer.gold);
  const sellerGold = r2(seller.gold);
  if (buyerGold < price) {
    return {
      ok: false,
      error: `Saldo Gold tidak cukup (${buyerGold} tersedia, harga ${price}). Transaksi dibatalkan.`,
      unchanged: true,
      buyerGoldAfter: buyerGold,
      sellerGoldAfter: sellerGold,
      masterAfter: region.master_name,
      countryAfter: region.country_name,
      listingStillActive: true,
    };
  }
  const buyerAfter = r2(buyerGold - price);
  const sellerAfter = r2(sellerGold + price);
  return {
    ok: true,
    region: {
      ...region,
      master_firebase_uid: buyer.uid,
      master_name: buyer.name,
      master_country_code: buyer.country_code,
      master_country_name: buyer.country_name,
      country_code: buyer.country_code,
      country_name: buyer.country_name,
      master_source: "market_purchase",
    },
    buyerGoldAfter: buyerAfter,
    sellerGoldAfter: sellerAfter,
    sellerDelta: price,
    listingStillActive: false,
    transaction: {
      region_id: region.region_id,
      region_name: region.region_name,
      seller_name: listing.seller_name,
      buyer_name: buyer.name,
      price_gold: price,
      created_at: utcTime || new Date().toISOString(),
    },
  };
}

function extractRegionNameFromWorkPage() {
  const catEl = document.getElementById("work-region-name");
  if (catEl && catEl.textContent && catEl.textContent.trim()) {
    return catEl.textContent.trim();
  }
  const el = document.getElementById("bank-page-title");
  if (!el || !el.textContent) return "Jakarta";
  const parts = el.textContent.split(" - ");
  return parts.length >= 2 ? parts[parts.length - 1].trim() : "Jakarta";
}

/**
 * Inisialisasi otomatis tampilan info Region Master di dekat negara penguasa
 * pada 45 halaman Work dan 6 halaman kategori Work. Ibu kota tidak menampilkan master.
 */
export function initWorkPageRegionMaster() {
  if (typeof document === "undefined") return;
  let lastId = null;

  const ensureSpan = () => {
    let wrap = document.getElementById("gv-work-region-master");
    if (wrap) return wrap;

    const rulingEl = document.getElementById("bank-ruling-country") || document.getElementById("bank-ruling-name");
    if (rulingEl) {
      const parent = rulingEl.closest(".bank-sub-row") || rulingEl.closest(".bank-subtitle") || rulingEl.parentElement;
      if (!parent) return null;
      const dot = document.createElement("span");
      dot.id = "gv-work-region-master-dot";
      dot.style.color = "#94a3b8";
      dot.style.margin = "0 4px";
      dot.textContent = "•";
      wrap = document.createElement("span");
      wrap.id = "gv-work-region-master";
      wrap.style.whiteSpace = "nowrap";
      const anchor = rulingEl.parentElement && rulingEl.parentElement !== parent ? rulingEl.parentElement : rulingEl;
      if (anchor.nextSibling) {
        parent.insertBefore(wrap, anchor.nextSibling);
        parent.insertBefore(dot, wrap);
      } else {
        parent.appendChild(dot);
        parent.appendChild(wrap);
      }
      return wrap;
    }

    const catCountryEl = document.getElementById("work-country-name");
    if (catCountryEl && catCountryEl.parentElement) {
      const parent = catCountryEl.parentElement;
      const dot = document.createElement("span");
      dot.id = "gv-work-region-master-dot";
      dot.style.color = "#94a3b8";
      dot.style.margin = "0 6px";
      dot.style.fontWeight = "400";
      dot.textContent = "•";
      wrap = document.createElement("span");
      wrap.id = "gv-work-region-master";
      wrap.style.fontSize = "12.5px";
      wrap.style.fontWeight = "600";
      wrap.style.color = "#475569";
      wrap.style.whiteSpace = "nowrap";
      parent.appendChild(dot);
      parent.appendChild(wrap);
      return wrap;
    }
    return null;
  };

  const renderForRegion = (regionData, regionId) => {
    const wrap = ensureSpan();
    const dot = document.getElementById("gv-work-region-master-dot");
    if (!wrap) return;

    const isCapital = regionData ? regionData.is_capital === true : regionId === "reg_id_capital";
    if (isCapital) {
      wrap.style.display = "none";
      if (dot) dot.style.display = "none";
      return;
    }

    wrap.style.display = "";
    if (dot) dot.style.display = "";
    wrap.textContent = "";
    const label = document.createTextNode("Region Master: ");
    const bold = document.createElement("b");
    bold.style.color = "#1e3a8a";
    bold.textContent = regionData?.master_name ? regionData.master_name : "Belum ada master";
    wrap.appendChild(label);
    wrap.appendChild(bold);
    if (regionData && regionData.country_name) {
      const rcEl =
        document.getElementById("bank-ruling-country") ||
        document.getElementById("bank-ruling-name") ||
        document.getElementById("work-country-name");
      if (rcEl) rcEl.textContent = regionData.country_name;
      const rfEl = document.getElementById("bank-ruling-flag");
      if (rfEl && regionData.country_code) {
        const cc = String(regionData.country_code).trim().toLowerCase().slice(0, 2);
        if (/^[a-z]{2}$/.test(cc)) {
          rfEl.src = `https://flagcdn.com/w40/${cc}.png`;
        }
      }
    }
  };

  let expireTimer = null;

  const ensureWarSafeBadge = (masterWrap) => {
    let badge = document.getElementById("gv-work-war-safe-badge");
    if (badge) return badge;
    if (!masterWrap || !masterWrap.parentElement) return null;
    badge = document.createElement("span");
    badge.id = "gv-work-war-safe-badge";
    badge.style.display = "none";
    badge.style.alignItems = "center";
    badge.style.gap = "5px";
    badge.style.marginLeft = "8px";
    badge.style.padding = "2px 8px 2px 3px";
    badge.style.borderRadius = "6px";
    badge.style.background = "linear-gradient(180deg, #eff6ff, #ecfdf5)";
    badge.style.border = "1px solid #38bdf8";
    badge.style.color = "#0c4a6e";
    badge.style.fontSize = "11px";
    badge.style.fontWeight = "700";
    badge.style.whiteSpace = "nowrap";
    badge.style.verticalAlign = "middle";

    const shieldImg = document.createElement("img");
    shieldImg.src = WAR_SAFE_SHIELD_URL;
    shieldImg.alt = "Perisai War Safe";
    shieldImg.referrerPolicy = "no-referrer";
    shieldImg.width = 18;
    shieldImg.height = 18;
    shieldImg.style.width = "18px";
    shieldImg.style.height = "18px";
    shieldImg.style.borderRadius = "4px";
    shieldImg.style.objectFit = "cover";
    shieldImg.style.border = "1px solid #d4a838";
    shieldImg.style.flexShrink = "0";

    const textSpan = document.createElement("span");
    textSpan.id = "gv-work-war-safe-text";

    badge.append(shieldImg, textSpan);
    if (masterWrap.nextSibling) {
      masterWrap.parentElement.insertBefore(badge, masterWrap.nextSibling);
    } else {
      masterWrap.parentElement.appendChild(badge);
    }
    return badge;
  };

  const renderWarSafeForRegion = (masterWrap, isCapital, warSafeRow) => {
    if (expireTimer) {
      clearTimeout(expireTimer);
      expireTimer = null;
    }
    const badge = ensureWarSafeBadge(masterWrap);
    if (!badge) return;
    if (isCapital || !isWarSafeActive(warSafeRow)) {
      badge.style.display = "none";
      return;
    }
    const textSpan = document.getElementById("gv-work-war-safe-text");
    if (textSpan) {
      textSpan.textContent = "War Safe sampai " + formatWarSafeUtc(warSafeRow.active_until);
    }
    badge.style.display = "inline-flex";

    const remainingMs = Date.parse(warSafeRow.active_until) - Date.now();
    if (Number.isFinite(remainingMs) && remainingMs > 0) {
      expireTimer = setTimeout(() => {
        if (!isWarSafeActive(warSafeRow)) {
          badge.style.display = "none";
        }
      }, Math.min(remainingMs + 250, 2147483000));
    }
  };

  const refresh = async (force = false) => {
    const regionId = normalizeRegionIdForMaster(extractRegionNameFromWorkPage());
    if (!force && regionId === lastId) return;
    lastId = regionId;

    let row = null;
    let warSafeRow = null;
    try {
      const [rows, wsRows] = await Promise.all([
        fetchPublicTable(`region_masters?region_id=eq.${encodeURIComponent(regionId)}&select=*&limit=1`),
        fetchPublicTable(`region_war_safe?region_id=eq.${encodeURIComponent(regionId)}&select=*&limit=1`).catch(() => []),
      ]);
      if (Array.isArray(rows) && rows[0]) row = rows[0];
      if (Array.isArray(wsRows) && wsRows[0]) warSafeRow = wsRows[0];
    } catch (err) {
      console.warn("Gagal membaca region_masters dari Supabase:", err);
      row = null;
    }

    if (normalizeRegionIdForMaster(extractRegionNameFromWorkPage()) === regionId) {
      renderForRegion(row, regionId);
      const isCapital = row ? row.is_capital === true : regionId === "reg_id_capital";
      renderWarSafeForRegion(ensureSpan(), isCapital, warSafeRow);
    }
  };

  refresh(true);

  const watchEl = document.getElementById("bank-page-title") || document.getElementById("work-region-name");
  if (watchEl && typeof MutationObserver !== "undefined") {
    const obs = new MutationObserver(() => refresh(false));
    obs.observe(watchEl, { childList: true, characterData: true, subtree: true });
  }
}
