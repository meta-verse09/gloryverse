/**
 * Glory Verse — Supabase House Construction (Hand Working, 3 Produk x 5 Bahan) Client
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
 * Tiga produk terpisah di satu company (comp_hc_test), rasio = 1/10 dari documentation.html:
 *   - house_construction_small_house:    steel 4, wood 3, stone 10, house_window 0.2, sand 2 -> 1 small_house
 *   - house_construction_nice_apartment: steel 6, wood 5, stone 13, house_window 0.4, sand 3 -> 1 nice_apartment
 *   - house_construction_mansion:        steel 8, wood 7, stone 16, house_window 0.6, sand 4 -> 1 mansion
 */

import {
  SUPABASE_STATE_CONFIG,
  setCachedPlayerState,
} from "./player-state.js?v=2026-12-27-supabase-11";

export const HC_SUPABASE_CONFIG = Object.freeze({
  URL: SUPABASE_STATE_CONFIG.URL,
  PUBLISHABLE_KEY: SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY,
  EDGE_WORK_SHIFT_URL: SUPABASE_STATE_CONFIG.EDGE_URL,
});

export const HC_INPUT_RESOURCES = Object.freeze([
  "steel",
  "wood",
  "stone",
  "house_window",
  "sand",
]);

export const HC_SUPABASE_IDS = Object.freeze({
  companyId: "comp_hc_test",
  capitalRegionId: "reg_id_capital",
  regularRegionId: "reg_id_bandung",
  products: Object.freeze({
    smallHouse: Object.freeze({
      key: "smallHouse",
      workplaceType: "house_construction_small_house",
      recipeId: "rec_house_construction_small_house",
      licenseId: "lic_comp_hc_test_small_house",
      outputResource: "small_house",
      label: "Small House",
      defaultRatios: Object.freeze({ steel: 4, wood: 3, stone: 10, house_window: 0.2, sand: 2 }),
      capitalWorkplaceId: "comp_hc_test_reg_id_capital_hc_small_1",
      regularWorkplaceId: "comp_hc_test_reg_id_bandung_hc_small_1",
    }),
    niceApartment: Object.freeze({
      key: "niceApartment",
      workplaceType: "house_construction_nice_apartment",
      recipeId: "rec_house_construction_nice_apartment",
      licenseId: "lic_comp_hc_test_nice_apartment",
      outputResource: "nice_apartment",
      label: "Nice Apartment",
      defaultRatios: Object.freeze({ steel: 6, wood: 5, stone: 13, house_window: 0.4, sand: 3 }),
      capitalWorkplaceId: "comp_hc_test_reg_id_capital_hc_apt_1",
      regularWorkplaceId: "comp_hc_test_reg_id_bandung_hc_apt_1",
    }),
    mansion: Object.freeze({
      key: "mansion",
      workplaceType: "house_construction_mansion",
      recipeId: "rec_house_construction_mansion",
      licenseId: "lic_comp_hc_test_mansion",
      outputResource: "mansion",
      label: "Mansion",
      defaultRatios: Object.freeze({ steel: 8, wood: 7, stone: 16, house_window: 0.6, sand: 4 }),
      capitalWorkplaceId: "comp_hc_test_reg_id_capital_hc_mansion_1",
      regularWorkplaceId: "comp_hc_test_reg_id_bandung_hc_mansion_1",
    }),
  }),
});

function restHeaders() {
  return {
    apikey: HC_SUPABASE_CONFIG.PUBLISHABLE_KEY,
    Accept: "application/json",
  };
}

async function fetchTable(path) {
  const res = await fetch(`${HC_SUPABASE_CONFIG.URL}/rest/v1/${path}`, {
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

function mapRecipe(rec, defaultRatios) {
  if (!rec) return null;
  const inputs = [];
  const pushIn = (res, ratio) => {
    if (res && ratio !== null && ratio !== undefined && Number(ratio) > 0) {
      inputs.push({ resource: res, ratio: Number(ratio) });
    }
  };
  pushIn(rec.input_resource, rec.input_ratio);
  pushIn(rec.input2_resource, rec.input2_ratio);
  pushIn(rec.input3_resource, rec.input3_ratio);
  pushIn(rec.input4_resource, rec.input4_ratio);
  pushIn(rec.input5_resource, rec.input5_ratio);

  const ratios = { ...defaultRatios };
  inputs.forEach((it) => { ratios[it.resource] = it.ratio; });

  return {
    id: rec.id,
    workplaceType: rec.workplace_type,
    inputs,
    ratios,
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
 * Baca data publik House Construction dari Supabase (anon SELECT).
 * Membaca stok 5 bahan baku (steel, wood, stone, house_window, sand),
 * inventaris 3 produk (small_house, nice_apartment, mansion),
 * 3 resep, 3 kuota licence, saldo company, dan 6 workplace.
 */
export async function loadSupabasePublicHouseConstructionState() {
  const readErrors = [];
  const safeFetch = async (label, path) => {
    try {
      return await fetchTable(path);
    } catch (err) {
      readErrors.push({ path: label, message: err instanceof Error ? err.message : String(err) });
      return [];
    }
  };

  const shCfg = HC_SUPABASE_IDS.products.smallHouse;
  const naCfg = HC_SUPABASE_IDS.products.niceApartment;
  const mnCfg = HC_SUPABASE_IDS.products.mansion;

  const wpTypes = [shCfg.workplaceType, naCfg.workplaceType, mnCfg.workplaceType].join(",");
  const outputs = [shCfg.outputResource, naCfg.outputResource, mnCfg.outputResource].join(",");
  const allRes = [...HC_INPUT_RESOURCES, shCfg.outputResource, naCfg.outputResource, mnCfg.outputResource].join(",");

  const [recipes, companies, licenses, inventories, workplaces] = await Promise.all([
    safeFetch("production_recipes", `production_recipes?workplace_type=in.(${wpTypes})&select=*`),
    safeFetch("companies", `companies?id=eq.${HC_SUPABASE_IDS.companyId}&select=*`),
    safeFetch(
      "production_licenses",
      `production_licenses?company_id=eq.${HC_SUPABASE_IDS.companyId}&resource_type=in.(${outputs})&select=*`
    ),
    safeFetch(
      "company_inventory",
      `company_inventory?company_id=eq.${HC_SUPABASE_IDS.companyId}&resource_type=in.(${allRes})&select=*`
    ),
    safeFetch(
      "workplaces",
      `workplaces?company_id=eq.${HC_SUPABASE_IDS.companyId}&resource_type=in.(${outputs})&select=*`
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
      cfg.defaultRatios
    );
    const license = mapLicense(licenses.find((l) => l.resource_type === cfg.outputResource));
    const capWp = findWp(cfg.outputResource, HC_SUPABASE_IDS.capitalRegionId);
    const regWp = findWp(cfg.outputResource, HC_SUPABASE_IDS.regularRegionId);
    return {
      key: cfg.key,
      label: cfg.label,
      workplaceType: cfg.workplaceType,
      outputResource: cfg.outputResource,
      recipe,
      license,
      regions: {
        capital: {
          region: { id: HC_SUPABASE_IDS.capitalRegionId, name: "Jakarta (Capital)", isCapital: true },
          workplace: capWp,
        },
        region: {
          region: { id: HC_SUPABASE_IDS.regularRegionId, name: "Bandung (Region Biasa)", isCapital: false },
          workplace: regWp,
        },
      },
    };
  };

  const smallHouse = buildProduct(shCfg);
  const niceApartment = buildProduct(naCfg);
  const mansion = buildProduct(mnCfg);

  const seeded = !!(
    company &&
    smallHouse.recipe && niceApartment.recipe && mansion.recipe &&
    smallHouse.license && niceApartment.license && mansion.license &&
    smallHouse.regions.capital.workplace &&
    niceApartment.regions.capital.workplace &&
    mansion.regions.capital.workplace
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
      steel: findInv("steel"),
      wood: findInv("wood"),
      stone: findInv("stone"),
      house_window: findInv("house_window"),
      sand: findInv("sand"),
      small_house: findInv("small_house"),
      nice_apartment: findInv("nice_apartment"),
      mansion: findInv("mansion"),
    },
    products: {
      smallHouse,
      niceApartment,
      mansion,
    },
  };
}

/**
 * Jalankan transaksi produksi atomik House Construction melalui Edge Function smooth-service.
 * Memanggil RPC production_shift (multi-input s/d 5 bahan) sesuai workplaceType:
 *   house_construction_small_house / house_construction_nice_apartment / house_construction_mansion.
 */
export async function executeSupabaseHouseConstructionProductionShift(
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
    res = await fetch(HC_SUPABASE_CONFIG.EDGE_WORK_SHIFT_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        apikey: HC_SUPABASE_CONFIG.PUBLISHABLE_KEY,
        Authorization: `Bearer ${HC_SUPABASE_CONFIG.PUBLISHABLE_KEY}`,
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
  const inputsSummary = [];
  const pushRes = (resource, used, remaining) => {
    if (resource && remaining !== null && remaining !== undefined) {
      inputsSummary.push({ resource, used: Number(used ?? 0), remaining: Number(remaining) });
    }
  };
  pushRes(r.input_resource, r.bahan_terpakai, r.sisa_bahan ?? r.stok_sesudah);
  pushRes(r.input2_resource, r.bahan2_terpakai, r.sisa_bahan2);
  pushRes(r.input3_resource, r.bahan3_terpakai, r.sisa_bahan3);
  pushRes(r.input4_resource, r.bahan4_terpakai, r.sisa_bahan4);
  pushRes(r.input5_resource, r.bahan5_terpakai, r.sisa_bahan5);

  const mapped = {
    shiftId: r.shift_id,
    shiftSlot: Number(r.slot),
    utcDate: r.utc_date,
    workplaceId: r.workplace_id,
    workplaceType: r.workplace_type,
    regionId: r.region_id,
    outputResource: r.output_resource,
    outputRatio: Number(r.output_ratio ?? 1),
    prodPct: Number(r.prod),
    formulaOutput: Number(r.formula_output),
    actualOutput: Number(r.hasil),
    inputsSummary,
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
