/**
 * Glory Verse — Periodic Lazy Resource Refill Helper (UTC)
 *
 * ATURAN TERKUNCI:
 * - Jadwal refill: tanggal 1 jam 00:00 UTC dan tanggal 15 jam 12:00 UTC setiap bulan.
 * - Sisa stok lama TIDAK ditambah: saat refill, stok langsung di-reset ke max_stock.
 * - Berlaku hanya untuk 13 resource Gathering (7) & Extraction (6).
 * - Semua perhitungan waktu menggunakan UTC (bukan waktu lokal browser).
 * - Idempotent: last_refill_at menyimpan timestamp jadwal refill (bukan now()),
 *   sehingga satu jadwal hanya diterapkan 1x per region per resource walau dicek
 *   berkali-kali atau melewati 2 jadwal sekaligus saat offline.
 */

export const REFILL_RESOURCE_TYPES = Object.freeze([
  "cereal",
  "coffee",
  "cotton",
  "herbs",
  "vegetables",
  "grapes",
  "wood",
  "coal",
  "iron",
  "oil",
  "sand",
  "stone",
  "uranium",
]);

const REFILL_RESOURCE_SET = new Set(REFILL_RESOURCE_TYPES);

const MONTH_SHORT_ID = Object.freeze([
  "Jan",
  "Feb",
  "Mar",
  "Apr",
  "Mei",
  "Jun",
  "Jul",
  "Agu",
  "Sep",
  "Okt",
  "Nov",
  "Des",
]);

function toUtcMs(input) {
  if (input instanceof Date) return input.getTime();
  if (typeof input === "number" && Number.isFinite(input)) return input;
  if (typeof input === "string" && input.trim()) {
    const parsed = Date.parse(input);
    if (Number.isFinite(parsed)) return parsed;
  }
  return Date.now();
}

/**
 * Mengembalikan jadwal refill UTC TERAKHIR yang sudah lewat/jatuh tempo (<= now).
 * - Jika now >= tgl 15 12:00 UTC bulan ini -> tgl 15 12:00 UTC bulan ini
 * - Selain itu                             -> tgl 1 00:00 UTC bulan ini
 */
export function getLatestResourceRefillSlotUtc(now = new Date()) {
  const d = new Date(toUtcMs(now));
  const y = d.getUTCFullYear();
  const m = d.getUTCMonth();
  const slot1 = Date.UTC(y, m, 1, 0, 0, 0, 0);
  const slot2 = Date.UTC(y, m, 15, 12, 0, 0, 0);
  return new Date(d.getTime() >= slot2 ? slot2 : slot1);
}

/**
 * Mengembalikan jadwal refill UTC BERIKUTNYA (> now).
 * - Jika now < tgl 15 12:00 UTC bulan ini -> tgl 15 12:00 UTC bulan ini
 * - Selain itu                            -> tgl 1 00:00 UTC bulan depan
 */
export function getNextResourceRefillSlotUtc(now = new Date()) {
  const d = new Date(toUtcMs(now));
  const y = d.getUTCFullYear();
  const m = d.getUTCMonth();
  const slot2 = Date.UTC(y, m, 15, 12, 0, 0, 0);
  const nextMonthSlot1 = Date.UTC(y, m + 1, 1, 0, 0, 0, 0);
  return new Date(d.getTime() < slot2 ? slot2 : nextMonthSlot1);
}

/**
 * Format label singkat UTC untuk UI, mis. "1 Jan 2027 00:00 UTC" atau "15 Jan 2027 12:00 UTC".
 */
export function formatUtcRefillLabel(input) {
  const d = new Date(toUtcMs(input));
  const day = d.getUTCDate();
  const mon = MONTH_SHORT_ID[d.getUTCMonth()] || "Jan";
  const year = d.getUTCFullYear();
  const hh = String(d.getUTCHours()).padStart(2, "0");
  const mm = String(d.getUTCMinutes()).padStart(2, "0");
  return `${day} ${mon} ${year} ${hh}:${mm} UTC`;
}

/**
 * Evaluasi lazy refill secara murni & idempotent untuk satu baris region_resources.
 * - Jika belum pernah di-refill (lastRefillAt kosong) atau lastRefillAt < dueSlot:
 *     reset stockRemaining = maxStock (BUKAN ditambah), lastRefillAt = dueSlot.
 * - Jika sudah sama/lebih baru dari dueSlot: tidak berubah.
 * - Hanya berlaku untuk resource di REFILL_RESOURCE_TYPES.
 */
export function evaluateLazyRefill(row, now = new Date()) {
  const nowMs = toUtcMs(now);
  const dueSlot = getLatestResourceRefillSlotUtc(nowMs);
  const nextSlot = getNextResourceRefillSlotUtc(nowMs);
  const maxStock = Number(row?.max_stock ?? row?.maxStock ?? 0);
  const currentStock = Number(row?.stock_remaining ?? row?.stockRemaining ?? 0);
  const resType = String(row?.resource_type ?? row?.resourceType ?? "").trim().toLowerCase();
  const rawLast = row?.last_refill_at ?? row?.lastRefillAt ?? null;
  const lastMs = rawLast ? Date.parse(rawLast) : NaN;

  if (!REFILL_RESOURCE_SET.has(resType)) {
    return {
      eligible: false,
      refilled: false,
      maxStock,
      stockRemaining: currentStock,
      lastRefillAt: Number.isFinite(lastMs) ? new Date(lastMs).toISOString() : null,
      nextRefillAt: nextSlot.toISOString(),
    };
  }

  const needsRefill = !Number.isFinite(lastMs) || lastMs < dueSlot.getTime();
  if (needsRefill) {
    return {
      eligible: true,
      refilled: true,
      maxStock,
      stockRemaining: maxStock,
      lastRefillAt: dueSlot.toISOString(),
      nextRefillAt: nextSlot.toISOString(),
    };
  }

  return {
    eligible: true,
    refilled: false,
    maxStock,
    stockRemaining: currentStock,
    lastRefillAt: new Date(lastMs).toISOString(),
    nextRefillAt: nextSlot.toISOString(),
  };
}

/**
 * Picu RPC lazy refill server-side di Supabase saat halaman membaca stok resource.
 * Aman bila file SQL supabase/resource-refill.sql belum dijalankan (fail-soft: return null).
 */
export async function triggerLazyRefillRpc(supabaseUrl, publishableKey, resourceType, regionId = null) {
  const cleanType = String(resourceType || "").trim().toLowerCase();
  if (!REFILL_RESOURCE_SET.has(cleanType)) return null;

  const payload = { p_resource_type: cleanType };
  if (regionId && /^[a-z0-9_-]{1,64}$/i.test(String(regionId).trim())) {
    payload.p_region_id = String(regionId).trim().toLowerCase();
  }

  try {
    const res = await fetch(`${supabaseUrl}/rest/v1/rpc/refill_region_resources`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        apikey: publishableKey,
        Accept: "application/json",
      },
      body: JSON.stringify(payload),
    });
    if (!res.ok) return null;
    const data = await res.json();
    return data && data.ok === true ? data : null;
  } catch {
    return null;
  }
}

/**
 * Pasang / perbarui teks jadwal refill berikutnya di elemen badge info shift.
 */
export function renderNextRefillBadge(elId = "bank-refill-next", now = new Date()) {
  if (typeof document === "undefined") return "";
  const label = formatUtcRefillLabel(getNextResourceRefillSlotUtc(now));
  const el = document.getElementById(elId);
  if (el) el.textContent = label;
  return label;
}
