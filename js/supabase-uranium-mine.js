/**
 * Glory Verse — Supabase Uranium Mine (Extraction / Uranium) Economy Client
 *
 * Hanya memakai URL publik dan publishable key Supabase (TIDAK ADA service_role key).
 * Aturan khusus: region uranium berganti tiap bulan secara acak, Capital tidak termasuk.
 * Rotasi otomatis belum aktif — saat ini hanya region non-capital Bandung (reg_id_bandung).
 * Pembacaan publik (region_resources, companies, production_licenses, company_inventory, workplaces)
 * lewat REST API dengan policy SELECT-only.
 * Pembacaan player_economy dilakukan lewat js/player-state.js (satu sumber bersama).
 * Eksekusi tombol Kerja melewati Edge Function `smooth-service` dengan:
 *   - apikey: publishable key Supabase
 *   - Authorization: Bearer <publishable key Supabase>
 *   - x-firebase-token: <Firebase ID token pemain>
 */

import {
  SUPABASE_STATE_CONFIG,
  setCachedPlayerState,
} from "./player-state.js?v=2026-12-27-supabase-18";
import {
  evaluateLazyRefill,
  getNextResourceRefillSlotUtc,
  triggerLazyRefillRpc,
} from "./resource-refill.js";

export const UM_SUPABASE_CONFIG = Object.freeze({
  URL: SUPABASE_STATE_CONFIG.URL,
  PUBLISHABLE_KEY: SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY,
  EDGE_WORK_SHIFT_URL: SUPABASE_STATE_CONFIG.EDGE_URL,
});

export const UM_SUPABASE_IDS = Object.freeze({
  companyId: "comp_um_test",
  regularRegionId: "reg_id_bandung",
  regularWorkplaceId: "comp_um_test_reg_id_bandung_uranium_1",
  licenseId: "lic_comp_um_test_uranium",
  resourceType: "uranium",
});

function restHeaders() {
  return {
    apikey: UM_SUPABASE_CONFIG.PUBLISHABLE_KEY,
    Accept: "application/json",
  };
}

async function fetchTable(path) {
  const res = await fetch(`${UM_SUPABASE_CONFIG.URL}/rest/v1/${path}`, {
    method: "GET",
    headers: restHeaders(),
  });
  if (!res.ok) {
    let detail = `${res.status} ${res.statusText}`;
    try {
      const errJson = await res.json();
      if (errJson?.message) detail = errJson.message;
    } catch {}
    throw new Error(`Gagal membaca Supabase ${path.split("?")[0]}: ${detail}`);
  }
  return res.json();
}

/**
 * Baca data publik Uranium Mine dari Supabase (anon SELECT).
 * Hanya membaca region non-capital Bandung (reg_id_bandung) — Capital tidak termasuk.
 */
export async function loadSupabasePublicUraniumMineState() {
  const readErrors = [];
  const safeFetch = async (label, path) => {
    try {
      return await fetchTable(path);
    } catch (err) {
      readErrors.push({ path: label, message: err instanceof Error ? err.message : String(err) });
      return [];
    }
  };

  // Picu lazy refill server-side (fail-soft bila migrasi SQL belum dijalankan)
  const refillInfo = await triggerLazyRefillRpc(UM_SUPABASE_CONFIG.URL, UM_SUPABASE_CONFIG.PUBLISHABLE_KEY, UM_SUPABASE_IDS.resourceType);
  const nextRefillUtc = refillInfo?.next_refill_utc || getNextResourceRefillSlotUtc().toISOString();

  const [resources, companies, licenses, inventories, workplaces] = await Promise.all([
    safeFetch(
      "region_resources",
      `region_resources?region_id=eq.${UM_SUPABASE_IDS.regularRegionId}&resource_type=eq.${UM_SUPABASE_IDS.resourceType}&select=*`
    ),
    safeFetch("companies", `companies?id=eq.${UM_SUPABASE_IDS.companyId}&select=*`),
    safeFetch(
      "production_licenses",
      `production_licenses?company_id=eq.${UM_SUPABASE_IDS.companyId}&resource_type=eq.${UM_SUPABASE_IDS.resourceType}&select=*`
    ),
    safeFetch(
      "company_inventory",
      `company_inventory?company_id=eq.${UM_SUPABASE_IDS.companyId}&resource_type=eq.${UM_SUPABASE_IDS.resourceType}&select=*`
    ),
    safeFetch(
      "workplaces",
      `workplaces?company_id=eq.${UM_SUPABASE_IDS.companyId}&region_id=eq.${UM_SUPABASE_IDS.regularRegionId}&resource_type=eq.${UM_SUPABASE_IDS.resourceType}&select=*`
    ),
  ]);

  const company = companies[0] || null;
  const license = licenses[0] || null;
  const inventory = inventories[0] || null;
  const regRes = resources.find((r) => r.region_id === UM_SUPABASE_IDS.regularRegionId) || null;
  const regRefill = regRes && regRes.last_refill_at ? evaluateLazyRefill(regRes) : null;
  const regWp = workplaces.find((r) => r.region_id === UM_SUPABASE_IDS.regularRegionId) || null;

  const seeded = !!(company && license && regRes && regWp);

  return {
    seeded,
    nextRefillUtc,
    readErrors,
    company: company
      ? {
          id: company.id,
          name: company.name,
          balanceGold: Number(company.balance_gold ?? 0),
          active: company.active === true,
        }
      : null,
    license: license
      ? {
          id: license.id,
          companyId: license.company_id,
          resourceType: license.resource_type,
          quotaTotal: Number(license.quota_total ?? 500),
          quotaRemaining: Number(license.quota_remaining ?? 0),
          active: license.active === true,
        }
      : null,
    inventory: inventory
      ? {
          companyId: inventory.company_id,
          resourceType: inventory.resource_type,
          quantity: Number(inventory.amount ?? 0),
        }
      : null,
    regions: {
      region: {
        region: { id: UM_SUPABASE_IDS.regularRegionId, name: "Bandung (Non-Capital)", isCapital: false },
        resource: regRes
          ? {
              id: `${regRes.region_id}_${regRes.resource_type}`,
              regionId: regRes.region_id,
              resourceType: regRes.resource_type,
              maxStock: Number(regRes.max_stock ?? 15),
              stockRemaining: regRefill ? regRefill.stockRemaining : Number(regRes.stock_remaining ?? 0),
              lastRefillAt: regRefill ? regRefill.lastRefillAt : (regRes.last_refill_at ?? null),
              nextRefillAt: nextRefillUtc,
              refillApplied: Boolean(regRefill?.refilled || (refillInfo?.refilled || []).some((x) => x.region_id === regRes.region_id)),
            }
          : null,
        workplace: regWp
          ? {
              id: regWp.id,
              companyId: regWp.company_id,
              regionId: regWp.region_id,
              resourceType: regWp.resource_type,
              baseOutput: Number(regWp.base_output ?? 10),
              hourlyWageGold: Number(regWp.wage_per_hour ?? 0),
              shiftHours: Number(regWp.shift_hours ?? 4),
              active: regWp.active === true,
            }
          : null,
        branch: regWp ? { active: regWp.active === true } : null,
      },
    },
  };
}

/**
 * Jalankan transaksi Kerja atomik untuk Uranium Mine melalui Edge Function smooth-service
 * (memanggil RPC generik public.work_shift tanpa perubahan).
 */
export async function executeSupabaseUraniumMineWorkShift(firebaseUser, workplaceId, initialProfile) {
  if (!firebaseUser) {
    throw new Error("Silakan login Google terlebih dahulu.");
  }

  const initial = initialProfile
    ? {
        energy: Number(initialProfile.energy ?? 100),
        gold: Number(initialProfile.gold ?? 10),
        economic_score: Number(initialProfile.economic_score ?? 0),
        gathering_skill: Number(initialProfile.gathering_skill ?? 0),
      }
    : undefined;

  const idToken = await firebaseUser.getIdToken();
  let res;
  try {
    res = await fetch(UM_SUPABASE_CONFIG.EDGE_WORK_SHIFT_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        apikey: UM_SUPABASE_CONFIG.PUBLISHABLE_KEY,
        Authorization: `Bearer ${UM_SUPABASE_CONFIG.PUBLISHABLE_KEY}`,
        "x-firebase-token": idToken,
      },
      body: JSON.stringify({
        action: "work",
        workplaceId,
        resourceType: UM_SUPABASE_IDS.resourceType,
        resource_type: UM_SUPABASE_IDS.resourceType,
        initial,
      }),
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

  const r = data.result;
  const mapped = {
    shiftId: r.shift_id,
    shiftSlot: Number(r.slot),
    utcDate: r.utc_date,
    workplaceId: r.workplace_id,
    regionId: r.region_id,
    resourceType: r.resource_type,
    prodPct: Number(r.prod),
    formulaOutput: Number(r.formula_output),
    actualOutput: Number(r.hasil),
    wagePaidGold: Number(r.upah),
    stockBefore: Number(r.stok_sebelum),
    stockAfter: Number(r.stok_sesudah),
    quotaBefore: Number(r.kuota_sebelum),
    quotaAfter: Number(r.kuota_sesudah),
    companyBalanceAfter: Number(r.saldo_company_sesudah),
    inventoryAfter: Number(r.inventaris_sesudah),
    userAfter: {
      energy: Number(r.energy_sesudah),
      gold: Number(r.gold_sesudah),
      economic_score: Number(r.economic_score_sesudah),
      gathering_skill: Number(r.gathering_skill_sesudah),
      shifts_worked_today: Number(r.slot),
      last_shift_utc_date: r.utc_date,
      last_shift_id: r.shift_id,
    },
  };

  setCachedPlayerState(
    {
      utcDate: mapped.utcDate,
      player: {
        energy: mapped.userAfter.energy,
        gold: mapped.userAfter.gold,
        economic_score: mapped.userAfter.economic_score,
        gathering_skill: mapped.userAfter.gathering_skill,
      },
      shiftsWorkedToday: mapped.shiftSlot,
    },
    firebaseUser.uid
  );

  return mapped;
}
