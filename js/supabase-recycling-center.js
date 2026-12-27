/**
 * Glory Verse — Supabase Recycling Center (Hand Working, 3 Produk Terpisah) Client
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
 * Tiga produk terpisah di satu company (comp_rc_test), rasio = 1/100 dari documentation.html:
 *   - recycling_center_steel:   0.5 metal_scraps -> 1 steel
 *   - recycling_center_fabrics: 0.7 cloth_scraps -> 1 fabrics
 *   - recycling_center_plastic: 1.0 plastic_scraps -> 1 plastic
 */

import {
  SUPABASE_STATE_CONFIG,
  setCachedPlayerState,
} from "./player-state.js?v=2026-12-27-supabase-10";

export const RC_SUPABASE_CONFIG = Object.freeze({
  URL: SUPABASE_STATE_CONFIG.URL,
  PUBLISHABLE_KEY: SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY,
  EDGE_WORK_SHIFT_URL: SUPABASE_STATE_CONFIG.EDGE_URL,
});

export const RC_SUPABASE_IDS = Object.freeze({
  companyId: "comp_rc_test",
  capitalRegionId: "reg_id_capital",
  regularRegionId: "reg_id_bandung",
  products: Object.freeze({
    steel: Object.freeze({
      key: "steel",
      workplaceType: "recycling_center_steel",
      recipeId: "rec_recycling_center_steel",
      licenseId: "lic_comp_rc_test_steel",
      inputResource: "metal_scraps",
      outputResource: "steel",
      label: "Steel",
      inputLabel: "Metal Scraps",
      defaultInputRatio: 0.5,
      capitalWorkplaceId: "comp_rc_test_reg_id_capital_rc_steel_1",
      regularWorkplaceId: "comp_rc_test_reg_id_bandung_rc_steel_1",
    }),
    fabrics: Object.freeze({
      key: "fabrics",
      workplaceType: "recycling_center_fabrics",
      recipeId: "rec_recycling_center_fabrics",
      licenseId: "lic_comp_rc_test_fabrics",
      inputResource: "cloth_scraps",
      outputResource: "fabrics",
      label: "Fabrics",
      inputLabel: "Cloth Scraps",
      defaultInputRatio: 0.7,
      capitalWorkplaceId: "comp_rc_test_reg_id_capital_rc_fabrics_1",
      regularWorkplaceId: "comp_rc_test_reg_id_bandung_rc_fabrics_1",
    }),
    plastic: Object.freeze({
      key: "plastic",
      workplaceType: "recycling_center_plastic",
      recipeId: "rec_recycling_center_plastic",
      licenseId: "lic_comp_rc_test_plastic",
      inputResource: "plastic_scraps",
      outputResource: "plastic",
      label: "Plastic",
      inputLabel: "Plastic Scraps",
      defaultInputRatio: 1,
      capitalWorkplaceId: "comp_rc_test_reg_id_capital_rc_plastic_1",
      regularWorkplaceId: "comp_rc_test_reg_id_bandung_rc_plastic_1",
    }),
  }),
});

function restHeaders() {
  return {
    apikey: RC_SUPABASE_CONFIG.PUBLISHABLE_KEY,
    Accept: "application/json",
  };
}

async function fetchTable(path) {
  const res = await fetch(`${RC_SUPABASE_CONFIG.URL}/rest/v1/${path}`, {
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

function mapRecipe(rec, defaults) {
  if (!rec) return null;
  return {
    id: rec.id,
    workplaceType: rec.workplace_type,
    inputResource: rec.input_resource,
    inputRatio: Number(rec.input_ratio ?? defaults.inputRatio),
    input2Resource: rec.input2_resource || null,
    input2Ratio: rec.input2_ratio !== null && rec.input2_ratio !== undefined
      ? Number(rec.input2_ratio)
      : 0,
    outputResource: rec.output_resource,
    outputRatio: Number(rec.output_ratio ?? 1),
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
 * Baca data publik Recycling Center dari Supabase (anon SELECT).
 * Membaca stok metal_scraps, cloth_scraps, plastic_scraps,
 * inventaris steel, fabrics, plastic, 3 resep, 3 kuota licence, saldo company, dan 6 workplace.
 */
export async function loadSupabasePublicRecyclingCenterState() {
  const readErrors = [];
  const safeFetch = async (label, path) => {
    try {
      return await fetchTable(path);
    } catch (err) {
      readErrors.push({ path: label, message: err instanceof Error ? err.message : String(err) });
      return [];
    }
  };

  const sCfg = RC_SUPABASE_IDS.products.steel;
  const fCfg = RC_SUPABASE_IDS.products.fabrics;
  const pCfg = RC_SUPABASE_IDS.products.plastic;

  const wpTypes = [sCfg.workplaceType, fCfg.workplaceType, pCfg.workplaceType].join(",");
  const outputs = [sCfg.outputResource, fCfg.outputResource, pCfg.outputResource].join(",");
  const allRes = [
    sCfg.inputResource, fCfg.inputResource, pCfg.inputResource,
    sCfg.outputResource, fCfg.outputResource, pCfg.outputResource,
  ].join(",");

  const [recipes, companies, licenses, inventories, workplaces] = await Promise.all([
    safeFetch("production_recipes", `production_recipes?workplace_type=in.(${wpTypes})&select=*`),
    safeFetch("companies", `companies?id=eq.${RC_SUPABASE_IDS.companyId}&select=*`),
    safeFetch(
      "production_licenses",
      `production_licenses?company_id=eq.${RC_SUPABASE_IDS.companyId}&resource_type=in.(${outputs})&select=*`
    ),
    safeFetch(
      "company_inventory",
      `company_inventory?company_id=eq.${RC_SUPABASE_IDS.companyId}&resource_type=in.(${allRes})&select=*`
    ),
    safeFetch(
      "workplaces",
      `workplaces?company_id=eq.${RC_SUPABASE_IDS.companyId}&resource_type=in.(${outputs})&select=*`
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
    const recipe = mapRecipe(
      recipes.find((r) => r.workplace_type === cfg.workplaceType && r.output_resource === cfg.outputResource),
      { inputRatio: cfg.defaultInputRatio }
    );
    const license = mapLicense(licenses.find((l) => l.resource_type === cfg.outputResource));
    const capWp = findWp(cfg.outputResource, RC_SUPABASE_IDS.capitalRegionId);
    const regWp = findWp(cfg.outputResource, RC_SUPABASE_IDS.regularRegionId);
    return {
      key: cfg.key,
      label: cfg.label,
      inputLabel: cfg.inputLabel,
      inputResource: cfg.inputResource,
      workplaceType: cfg.workplaceType,
      outputResource: cfg.outputResource,
      recipe,
      license,
      regions: {
        capital: {
          region: { id: RC_SUPABASE_IDS.capitalRegionId, name: "Jakarta (Capital)", isCapital: true },
          workplace: capWp,
        },
        region: {
          region: { id: RC_SUPABASE_IDS.regularRegionId, name: "Bandung (Region Biasa)", isCapital: false },
          workplace: regWp,
        },
      },
    };
  };

  const steelProd = buildProduct(sCfg);
  const fabricsProd = buildProduct(fCfg);
  const plasticProd = buildProduct(pCfg);

  const seeded = !!(
    company &&
    steelProd.recipe && fabricsProd.recipe && plasticProd.recipe &&
    steelProd.license && fabricsProd.license && plasticProd.license &&
    steelProd.regions.capital.workplace &&
    fabricsProd.regions.capital.workplace &&
    plasticProd.regions.capital.workplace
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
      metal_scraps: findInv(sCfg.inputResource),
      cloth_scraps: findInv(fCfg.inputResource),
      plastic_scraps: findInv(pCfg.inputResource),
      steel: findInv(sCfg.outputResource),
      fabrics: findInv(fCfg.outputResource),
      plastic: findInv(pCfg.outputResource),
    },
    products: {
      steel: steelProd,
      fabrics: fabricsProd,
      plastic: plasticProd,
    },
  };
}

/**
 * Jalankan transaksi produksi atomik Recycling Center melalui Edge Function smooth-service.
 * Memanggil RPC production_shift dengan workplaceType sesuai produk:
 *   recycling_center_steel / recycling_center_fabrics / recycling_center_plastic.
 */
export async function executeSupabaseRecyclingCenterProductionShift(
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
    res = await fetch(RC_SUPABASE_CONFIG.EDGE_WORK_SHIFT_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        apikey: RC_SUPABASE_CONFIG.PUBLISHABLE_KEY,
        Authorization: `Bearer ${RC_SUPABASE_CONFIG.PUBLISHABLE_KEY}`,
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
    inputResource: r.input_resource,
    outputResource: r.output_resource,
    inputRatio: Number(r.input_ratio ?? 0),
    outputRatio: Number(r.output_ratio ?? 1),
    prodPct: Number(r.prod),
    formulaOutput: Number(r.formula_output),
    actualOutput: Number(r.hasil),
    inputUsed: Number(r.bahan_terpakai ?? 0),
    inputRemainingAfter: Number(r.sisa_bahan ?? r.stok_sesudah),
    wagePaidGold: Number(r.upah),
    stockBefore: Number(r.stok_sebelum),
    stockAfter: Number(r.stok_sesudah),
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
