/**
 * Glory Verse — Supabase Plastics Factory (Engineering / Plastic) Production Client
 *
 * Hanya memakai URL publik dan publishable key Supabase (TIDAK ADA service_role key).
 * Pembacaan publik (production_recipes, companies, production_licenses, company_inventory, workplaces)
 * lewat REST API dengan policy SELECT-only.
 * Pembacaan player_economy dilakukan lewat js/player-state.js (satu sumber bersama).
 * Eksekusi tombol Kerja selalu melewati Edge Function `smooth-service` (action: "produce") dengan:
 *   - apikey: publishable key Supabase
 *   - Authorization: Bearer <publishable key Supabase>
 *   - x-firebase-token: <Firebase ID token pemain>
 *
 * Menggunakan RPC production_shift existing tanpa perubahan:
 *   - workplace_type: plastics_factory -> chemical_compounds 1.1 -> 1 plastic (<= 2, tidak dikecilkan)
 *   - Electricity 2.0 & Water 0.5 di documentation.html hanya referensi.
 */

import {
  SUPABASE_STATE_CONFIG,
  setCachedPlayerState,
} from "./player-state.js?v=2026-12-27-supabase-29";

export const PF_SUPABASE_CONFIG = Object.freeze({
  URL: SUPABASE_STATE_CONFIG.URL,
  PUBLISHABLE_KEY: SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY,
  EDGE_WORK_SHIFT_URL: SUPABASE_STATE_CONFIG.EDGE_URL,
});

export const PF_INPUT_RESOURCES = Object.freeze(["chemical_compounds"]);

export const PF_SUPABASE_IDS = Object.freeze({
  companyId: "comp_pf_test",
  capitalRegionId: "reg_id_capital",
  regularRegionId: "reg_id_bandung",
  workplaceType: "plastics_factory",
  recipeId: "rec_plastics_factory_plastic",
  licenseId: "lic_comp_pf_test_plastic",
  outputResource: "plastic",
  capitalWorkplaceId: "comp_pf_test_reg_id_capital_plastic_1",
  regularWorkplaceId: "comp_pf_test_reg_id_bandung_plastic_1",
  defaultRatio: 1.1,
});

function restHeaders() {
  return {
    apikey: PF_SUPABASE_CONFIG.PUBLISHABLE_KEY,
    Accept: "application/json",
  };
}

async function fetchTable(path) {
  const res = await fetch(`${PF_SUPABASE_CONFIG.URL}/rest/v1/${path}`, {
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

function mapWorkplace(wp) {
  if (!wp) return null;
  return {
    id: wp.id,
    companyId: wp.company_id,
    regionId: wp.region_id,
    resourceType: wp.resource_type,
    baseOutput: Number(wp.base_output ?? 10),
    hourlyWageGold: Number(wp.wage_per_hour ?? 0),
    shiftHours: Number(wp.shift_hours ?? 4),
    active: wp.active === true,
  };
}

/**
 * Baca data publik Plastics Factory dari Supabase (anon SELECT).
 * Membaca stok bahan (chemical_compounds), inventaris produk (plastic), resep, kuota licence, saldo company, dan 2 workplace.
 */
export async function loadSupabasePublicPlasticsFactoryState() {
  const readErrors = [];
  const safeFetch = async (label, path) => {
    try {
      return await fetchTable(path);
    } catch (err) {
      readErrors.push({ path: label, message: err instanceof Error ? err.message : String(err) });
      return [];
    }
  };

  const allRes = [PF_INPUT_RESOURCES[0], PF_SUPABASE_IDS.outputResource].join(",");

  const [recipes, companies, licenses, inventories, workplaces] = await Promise.all([
    safeFetch("production_recipes", `production_recipes?workplace_type=eq.${PF_SUPABASE_IDS.workplaceType}&select=*`),
    safeFetch("companies", `companies?id=eq.${PF_SUPABASE_IDS.companyId}&select=*`),
    safeFetch(
      "production_licenses",
      `production_licenses?company_id=eq.${PF_SUPABASE_IDS.companyId}&resource_type=eq.${PF_SUPABASE_IDS.outputResource}&select=*`
    ),
    safeFetch(
      "company_inventory",
      `company_inventory?company_id=eq.${PF_SUPABASE_IDS.companyId}&resource_type=in.(${allRes})&select=*`
    ),
    safeFetch(
      "workplaces",
      `workplaces?company_id=eq.${PF_SUPABASE_IDS.companyId}&resource_type=eq.${PF_SUPABASE_IDS.outputResource}&select=*`
    ),
  ]);

  const company = companies[0] || null;
  const rec = recipes.find((r) => r.workplace_type === PF_SUPABASE_IDS.workplaceType && r.output_resource === PF_SUPABASE_IDS.outputResource) || null;
  const lic = licenses[0] || null;

  const findInv = (resType) => {
    const row = inventories.find((r) => r.resource_type === resType);
    return row
      ? { companyId: row.company_id, resourceType: row.resource_type, quantity: Number(row.amount ?? 0) }
      : null;
  };
  const findWp = (regionId) =>
    mapWorkplace(workplaces.find((w) => w.resource_type === PF_SUPABASE_IDS.outputResource && w.region_id === regionId) || null);

  const capWp = findWp(PF_SUPABASE_IDS.capitalRegionId);
  const regWp = findWp(PF_SUPABASE_IDS.regularRegionId);

  const seeded = !!(company && rec && lic && capWp);

  return {
    seeded,
    readErrors,
    company: company
      ? {
          id: company.id,
          name: company.name,
          balanceGold: Number(company.balance_gold ?? 0),
          active: company.active === true,
        }
      : null,
    recipe: rec
      ? {
          id: rec.id,
          workplaceType: rec.workplace_type,
          inputResource: rec.input_resource,
          inputRatio: Number(rec.input_ratio ?? PF_SUPABASE_IDS.defaultRatio),
          outputResource: rec.output_resource,
          outputRatio: Number(rec.output_ratio ?? 1),
        }
      : null,
    license: lic
      ? {
          id: lic.id,
          companyId: lic.company_id,
          resourceType: lic.resource_type,
          quotaTotal: Number(lic.quota_total ?? 500),
          quotaRemaining: Number(lic.quota_remaining ?? 0),
          active: lic.active === true,
        }
      : null,
    inventories: {
      chemical_compounds: findInv("chemical_compounds"),
      plastic: findInv("plastic"),
    },
    regions: {
      capital: {
        region: { id: PF_SUPABASE_IDS.capitalRegionId, name: "Jakarta (Capital)", isCapital: true },
        workplace: capWp,
      },
      region: {
        region: { id: PF_SUPABASE_IDS.regularRegionId, name: "Bandung (Region Biasa)", isCapital: false },
        workplace: regWp,
      },
    },
  };
}

/**
 * Jalankan transaksi produksi atomik Plastics Factory melalui Edge Function smooth-service.
 * Memanggil RPC production_shift existing tanpa perubahan (1 bahan: chemical_compounds -> plastic).
 */
export async function executeSupabasePlasticsFactoryProductionShift(
  firebaseUser,
  workplaceId,
  initialProfile
) {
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
    res = await fetch(PF_SUPABASE_CONFIG.EDGE_WORK_SHIFT_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        apikey: PF_SUPABASE_CONFIG.PUBLISHABLE_KEY,
        Authorization: `Bearer ${PF_SUPABASE_CONFIG.PUBLISHABLE_KEY}`,
        "x-firebase-token": idToken,
      },
      body: JSON.stringify({
        action: "produce",
        workplaceId,
        workplaceType: PF_SUPABASE_IDS.workplaceType,
        workplace_type: PF_SUPABASE_IDS.workplaceType,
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
    throw new Error(data?.error || `Permintaan produksi ditolak oleh Supabase (HTTP ${res.status}).`);
  }

  const r = data.result;
  const mapped = {
    shiftId: r.shift_id,
    shiftSlot: Number(r.slot),
    utcDate: r.utc_date,
    workplaceId: r.workplace_id,
    workplaceType: r.workplace_type,
    regionId: r.region_id,
    inputResource: r.input_resource || "chemical_compounds",
    inputUsed: Number(r.bahan_terpakai ?? 0),
    inputRemaining: Number(r.sisa_bahan ?? r.stok_sesudah ?? 0),
    outputResource: r.output_resource || "plastic",
    outputRatio: Number(r.output_ratio ?? 1),
    prodPct: Number(r.prod),
    formulaOutput: Number(r.formula_output),
    actualOutput: Number(r.hasil),
    wagePaidGold: Number(r.upah),
    quotaBefore: Number(r.kuota_sebelum),
    quotaAfter: Number(r.kuota_sesudah),
    companyBalanceAfter: Number(r.saldo_company_sesudah),
    outputInventoryAfter: Number(r.inventaris_sesudah),
    userAfter: {
      energy: Number(r.energy_sesudah),
      gold: Number(r.gold_sesudah),
      economic_score: Number(r.economic_score_sesudah),
      hand_working_skill: Number(r.hand_working_skill_sesudah ?? 0),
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
      },
      shiftsWorkedToday: mapped.shiftSlot,
    },
    firebaseUser.uid
  );

  return mapped;
}
