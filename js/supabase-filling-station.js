/**
 * Glory Verse — Supabase Filling Station (Guest Service, 2 Produk) Production Client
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
 *   - filling_station_diesel:   processed_fuel 0.05 -> 1 diesel
 *   - filling_station_kerosene: processed_fuel 0.1  -> 1 kerosene
 * Electricity & Water di documentation.html hanya referensi.
 */

import {
  SUPABASE_STATE_CONFIG,
  setCachedPlayerState,
} from "./player-state.js?v=2026-12-27-supabase-22";

export const FS_SUPABASE_CONFIG = Object.freeze({
  URL: SUPABASE_STATE_CONFIG.URL,
  PUBLISHABLE_KEY: SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY,
  EDGE_WORK_SHIFT_URL: SUPABASE_STATE_CONFIG.EDGE_URL,
});

export const FS_INPUT_RESOURCES = Object.freeze(["processed_fuel"]);

export const FS_SUPABASE_IDS = Object.freeze({
  companyId: "comp_fs_test",
  capitalRegionId: "reg_id_capital",
  regularRegionId: "reg_id_bandung",
  products: Object.freeze({
    diesel: Object.freeze({
      key: "diesel",
      workplaceType: "filling_station_diesel",
      recipeId: "rec_filling_station_diesel",
      licenseId: "lic_comp_fs_test_diesel",
      outputResource: "diesel",
      label: "Diesel",
      defaultRatio: 0.05,
      capitalWorkplaceId: "comp_fs_test_reg_id_capital_diesel_1",
      regularWorkplaceId: "comp_fs_test_reg_id_bandung_diesel_1",
    }),
    kerosene: Object.freeze({
      key: "kerosene",
      workplaceType: "filling_station_kerosene",
      recipeId: "rec_filling_station_kerosene",
      licenseId: "lic_comp_fs_test_kerosene",
      outputResource: "kerosene",
      label: "Kerosene",
      defaultRatio: 0.1,
      capitalWorkplaceId: "comp_fs_test_reg_id_capital_kerosene_1",
      regularWorkplaceId: "comp_fs_test_reg_id_bandung_kerosene_1",
    }),
  }),
});

function restHeaders() {
  return {
    apikey: FS_SUPABASE_CONFIG.PUBLISHABLE_KEY,
    Accept: "application/json",
  };
}

async function fetchTable(path) {
  const res = await fetch(`${FS_SUPABASE_CONFIG.URL}/rest/v1/${path}`, {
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

function mapLicense(lic) {
  if (!lic) return null;
  return {
    id: lic.id,
    companyId: lic.company_id,
    resourceType: lic.resource_type,
    quotaTotal: Number(lic.quota_total ?? 500),
    quotaRemaining: Number(lic.quota_remaining ?? 0),
    active: lic.active === true,
  };
}

/**
 * Baca data publik Filling Station dari Supabase (anon SELECT).
 * Membaca stok bahan (processed_fuel), inventaris 2 produk (diesel, kerosene),
 * 2 resep, 2 kuota licence, saldo company, dan 4 workplace.
 */
export async function loadSupabasePublicFillingStationState() {
  const readErrors = [];
  const safeFetch = async (label, path) => {
    try {
      return await fetchTable(path);
    } catch (err) {
      readErrors.push({ path: label, message: err instanceof Error ? err.message : String(err) });
      return [];
    }
  };

  const dCfg = FS_SUPABASE_IDS.products.diesel;
  const kCfg = FS_SUPABASE_IDS.products.kerosene;
  const wpTypes = [dCfg.workplaceType, kCfg.workplaceType].join(",");
  const outputs = [dCfg.outputResource, kCfg.outputResource].join(",");
  const allRes = [...FS_INPUT_RESOURCES, dCfg.outputResource, kCfg.outputResource].join(",");

  const [recipes, companies, licenses, inventories, workplaces] = await Promise.all([
    safeFetch("production_recipes", `production_recipes?workplace_type=in.(${wpTypes})&select=*`),
    safeFetch("companies", `companies?id=eq.${FS_SUPABASE_IDS.companyId}&select=*`),
    safeFetch(
      "production_licenses",
      `production_licenses?company_id=eq.${FS_SUPABASE_IDS.companyId}&resource_type=in.(${outputs})&select=*`
    ),
    safeFetch(
      "company_inventory",
      `company_inventory?company_id=eq.${FS_SUPABASE_IDS.companyId}&resource_type=in.(${allRes})&select=*`
    ),
    safeFetch(
      "workplaces",
      `workplaces?company_id=eq.${FS_SUPABASE_IDS.companyId}&resource_type=in.(${outputs})&select=*`
    ),
  ]);

  const company = companies[0] || null;
  const findInv = (resType) => {
    const row = inventories.find((r) => r.resource_type === resType);
    return row
      ? { companyId: row.company_id, resourceType: row.resource_type, quantity: Number(row.amount ?? 0) }
      : null;
  };
  const findWp = (resType, regionId) =>
    mapWorkplace(workplaces.find((w) => w.resource_type === resType && w.region_id === regionId) || null);

  const buildProduct = (cfg) => {
    const rec = recipes.find((r) => r.workplace_type === cfg.workplaceType && r.output_resource === cfg.outputResource) || null;
    const lic = mapLicense(licenses.find((l) => l.resource_type === cfg.outputResource));
    return {
      key: cfg.key,
      label: cfg.label,
      workplaceType: cfg.workplaceType,
      outputResource: cfg.outputResource,
      recipe: rec
        ? {
            id: rec.id,
            workplaceType: rec.workplace_type,
            inputResource: rec.input_resource,
            inputRatio: Number(rec.input_ratio ?? cfg.defaultRatio),
            outputResource: rec.output_resource,
            outputRatio: Number(rec.output_ratio ?? 1),
          }
        : null,
      license: lic,
      regions: {
        capital: {
          region: { id: FS_SUPABASE_IDS.capitalRegionId, name: "Jakarta (Capital)", isCapital: true },
          workplace: findWp(cfg.outputResource, FS_SUPABASE_IDS.capitalRegionId),
        },
        region: {
          region: { id: FS_SUPABASE_IDS.regularRegionId, name: "Bandung (Region Biasa)", isCapital: false },
          workplace: findWp(cfg.outputResource, FS_SUPABASE_IDS.regularRegionId),
        },
      },
    };
  };

  const diesel = buildProduct(dCfg);
  const kerosene = buildProduct(kCfg);

  const seeded = !!(
    company &&
    diesel.recipe && kerosene.recipe &&
    diesel.license && kerosene.license &&
    diesel.regions.capital.workplace &&
    kerosene.regions.capital.workplace
  );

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
    inventories: {
      processed_fuel: findInv("processed_fuel"),
      diesel: findInv("diesel"),
      kerosene: findInv("kerosene"),
    },
    products: {
      diesel,
      kerosene,
    },
  };
}

/**
 * Jalankan transaksi produksi atomik Filling Station melalui Edge Function smooth-service.
 * Memanggil RPC production_shift existing tanpa perubahan.
 */
export async function executeSupabaseFillingStationProductionShift(
  firebaseUser,
  workplaceId,
  workplaceType,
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
    res = await fetch(FS_SUPABASE_CONFIG.EDGE_WORK_SHIFT_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        apikey: FS_SUPABASE_CONFIG.PUBLISHABLE_KEY,
        Authorization: `Bearer ${FS_SUPABASE_CONFIG.PUBLISHABLE_KEY}`,
        "x-firebase-token": idToken,
      },
      body: JSON.stringify({
        action: "produce",
        workplaceId,
        workplaceType,
        workplace_type: workplaceType,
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
    inputResource: r.input_resource || "processed_fuel",
    inputUsed: Number(r.bahan_terpakai ?? 0),
    inputRemaining: Number(r.sisa_bahan ?? r.stok_sesudah ?? 0),
    outputResource: r.output_resource,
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
