/**
 * Glory Verse — Supabase Wood Cutter Economy Client
 *
 * Hanya memakai URL publik dan publishable key Supabase (TIDAK ADA service_role key).
 * Pembacaan publik (region_resources, companies, production_licenses, company_inventory, workplaces)
 * lewat REST API dengan policy SELECT-only.
 * Pembacaan player_economy & eksekusi tombol Kerja selalu melewati Edge Function `smooth-service`
 * dengan Firebase ID token di header x-firebase-token (header Authorization memakai publishable key Supabase).
 */

import {
  SUPABASE_STATE_CONFIG,
  fetchPlayerStateFromSupabase,
  setCachedPlayerState,
} from "./player-state.js";
import {
  evaluateLazyRefill,
  getNextResourceRefillSlotUtc,
  triggerLazyRefillRpc,
} from "./resource-refill.js";

export const SUPABASE_CONFIG = Object.freeze({
  URL: SUPABASE_STATE_CONFIG.URL,
  PUBLISHABLE_KEY: SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY,
  EDGE_WORK_SHIFT_URL: SUPABASE_STATE_CONFIG.EDGE_URL,
});

export const WC_SUPABASE_IDS = Object.freeze({
  companyId: "comp_wc_test",
  capitalRegionId: "reg_id_capital",
  regularRegionId: "reg_id_bandung",
  capitalWorkplaceId: "comp_wc_test_reg_id_capital_wood_1",
  regularWorkplaceId: "comp_wc_test_reg_id_bandung_wood_1",
  licenseId: "lic_comp_wc_test_wood",
  resourceType: "wood",
});

function restHeaders() {
  return {
    apikey: SUPABASE_CONFIG.PUBLISHABLE_KEY,
    Accept: "application/json",
  };
}

async function fetchTable(path) {
  const res = await fetch(`${SUPABASE_CONFIG.URL}/rest/v1/${path}`, {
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
 * Baca seluruh data publik tampilan Wood Cutter dari Supabase (anon SELECT).
 */
export async function loadSupabasePublicWoodState() {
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
  const refillInfo = await triggerLazyRefillRpc(SUPABASE_CONFIG.URL, SUPABASE_CONFIG.PUBLISHABLE_KEY, WC_SUPABASE_IDS.resourceType);
  const nextRefillUtc = refillInfo?.next_refill_utc || getNextResourceRefillSlotUtc().toISOString();

  const [resources, companies, licenses, inventories, workplaces] = await Promise.all([
    safeFetch("region_resources", `region_resources?resource_type=eq.${WC_SUPABASE_IDS.resourceType}&select=*`),
    safeFetch("companies", `companies?id=eq.${WC_SUPABASE_IDS.companyId}&select=*`),
    safeFetch("production_licenses", `production_licenses?company_id=eq.${WC_SUPABASE_IDS.companyId}&resource_type=eq.${WC_SUPABASE_IDS.resourceType}&select=*`),
    safeFetch("company_inventory", `company_inventory?company_id=eq.${WC_SUPABASE_IDS.companyId}&resource_type=eq.${WC_SUPABASE_IDS.resourceType}&select=*`),
    safeFetch("workplaces", `workplaces?company_id=eq.${WC_SUPABASE_IDS.companyId}&resource_type=eq.${WC_SUPABASE_IDS.resourceType}&select=*`),
  ]);

  const byRegion = (arr, regionId) => arr.find((r) => r.region_id === regionId) || null;
  const company = companies[0] || null;
  const license = licenses[0] || null;
  const inventory = inventories[0] || null;
  const capRes = byRegion(resources, WC_SUPABASE_IDS.capitalRegionId);
  const regRes = byRegion(resources, WC_SUPABASE_IDS.regularRegionId);
  const capRefill = capRes && capRes.last_refill_at ? evaluateLazyRefill(capRes) : null;
  const regRefill = regRes && regRes.last_refill_at ? evaluateLazyRefill(regRes) : null;
  const capWp = byRegion(workplaces, WC_SUPABASE_IDS.capitalRegionId);
  const regWp = byRegion(workplaces, WC_SUPABASE_IDS.regularRegionId);

  const seeded = !!(company && license && capRes && regRes && capWp && regWp);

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
      capital: {
        region: { id: WC_SUPABASE_IDS.capitalRegionId, name: "Jakarta (Capital)", isCapital: true },
        resource: capRes
          ? {
              id: `${capRes.region_id}_${capRes.resource_type}`,
              regionId: capRes.region_id,
              resourceType: capRes.resource_type,
              maxStock: Number(capRes.max_stock ?? 50),
              stockRemaining: capRefill ? capRefill.stockRemaining : Number(capRes.stock_remaining ?? 0),
              lastRefillAt: capRefill ? capRefill.lastRefillAt : (capRes.last_refill_at ?? null),
              nextRefillAt: nextRefillUtc,
              refillApplied: Boolean(capRefill?.refilled || (refillInfo?.refilled || []).some((x) => x.region_id === capRes.region_id)),
            }
          : null,
        workplace: capWp
          ? {
              id: capWp.id,
              companyId: capWp.company_id,
              regionId: capWp.region_id,
              resourceType: capWp.resource_type,
              baseOutput: Number(capWp.base_output ?? 10),
              hourlyWageGold: Number(capWp.wage_per_hour ?? 0),
              shiftHours: Number(capWp.shift_hours ?? 4),
              active: capWp.active === true,
            }
          : null,
        branch: capWp ? { active: capWp.active === true } : null,
      },
      region: {
        region: { id: WC_SUPABASE_IDS.regularRegionId, name: "Bandung (Region Biasa)", isCapital: false },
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

async function callWorkShiftEdge(firebaseUser, payload) {
  if (!firebaseUser) {
    throw new Error("Silakan login Google terlebih dahulu.");
  }
  const idToken = await firebaseUser.getIdToken();
  let res;
  try {
    res = await fetch(SUPABASE_CONFIG.EDGE_WORK_SHIFT_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        apikey: SUPABASE_CONFIG.PUBLISHABLE_KEY,
        Authorization: `Bearer ${SUPABASE_CONFIG.PUBLISHABLE_KEY}`,
        "x-firebase-token": idToken,
      },
      body: JSON.stringify(payload),
    });
  } catch (networkErr) {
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
  return data;
}

/**
 * Baca player_economy & shift UTC hari ini melalui Edge Function (dengan bootstrap 1x bila belum ada).
 */
export async function fetchSupabasePlayerEconomy(firebaseUser, initialProfile) {
  return fetchPlayerStateFromSupabase(firebaseUser, { initial: initialProfile });
}

/**
 * Jalankan transaksi Kerja atomik melalui Edge Function smooth-service (service_role di server Supabase).
 */
export async function executeSupabaseWorkShift(firebaseUser, workplaceId, initialProfile) {
  const initial = initialProfile
    ? {
        energy: Number(initialProfile.energy ?? 100),
        gold: Number(initialProfile.gold ?? 10),
        economic_score: Number(initialProfile.economic_score ?? 0),
        gathering_skill: Number(initialProfile.gathering_skill ?? 0),
      }
    : undefined;

  const data = await callWorkShiftEdge(firebaseUser, {
    action: "work",
    workplaceId,
    initial,
  });

  const r = data.result;
  const mapped = {
    shiftId: r.shift_id,
    shiftSlot: Number(r.slot),
    utcDate: r.utc_date,
    workplaceId: r.workplace_id,
    regionId: r.region_id,
    resourceType: r.resource_type,
    prodPct: Number(r.prod),
    normalOutput: Number(r.normal_output ?? r.formula_output),
    formulaOutput: Number(r.formula_output),
    weatherApplied: r.weather_applied === true,
    weatherCode: r.weather_code ?? null,
    weatherLabel: r.weather_label ?? null,
    weatherMultiplierPct: Number(r.weather_multiplier_pct ?? 100),
    forecastCode: r.forecast_code ?? null,
    forecastLabel: r.forecast_label ?? null,
    actualOutput: Number(r.hasil),
    wagePaidGold: Number(r.upah),
    stockBefore: Number(r.stok_sebelum),
    stockAfter: Number(r.stok_sesudah),
    quotaBefore: Number(r.kuota_sebelum),
    quotaAfter: Number(r.kuota_sesudah),
    companyBalanceAfter: Number(r.saldo_company_sesudah),
    inventoryAfter: Number(r.inventaris_sesudah),
    treesFelledVisual: Number(r.pohon_tumbang ?? Math.floor(Number(r.hasil))),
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
