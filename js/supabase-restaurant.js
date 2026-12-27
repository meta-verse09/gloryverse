/**
 * Glory Verse — Supabase Restaurant (Guest Service, 5 Produk) Production Client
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
 * Menggunakan RPC production_shift existing tanpa perubahan (maks 2 bahan/produk, semua rasio <= 2):
 *   - restaurant_coffee:    coffee_beans 0.04 -> 1 coffee
 *   - restaurant_breakfast: bread 0.4, bacon 0.2 -> 1 breakfast (Vegetables 0.1 ref)
 *   - restaurant_snack:     bread 0.1, cheese 0.1 -> 1 snack
 *   - restaurant_lunch:     meat 0.2, vegetables 0.15 -> 1 lunch
 *   - restaurant_dinner:    meat 0.2, vegetables 0.15 -> 1 dinner
 */

import {
  SUPABASE_STATE_CONFIG,
  setCachedPlayerState,
} from "./player-state.js?v=2026-12-27-supabase-25";

export const RS_SUPABASE_CONFIG = Object.freeze({
  URL: SUPABASE_STATE_CONFIG.URL,
  PUBLISHABLE_KEY: SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY,
  EDGE_WORK_SHIFT_URL: SUPABASE_STATE_CONFIG.EDGE_URL,
});

export const RS_INPUT_RESOURCES = Object.freeze([
  "coffee_beans",
  "meat",
  "bread",
  "bacon",
  "vegetables",
  "cheese",
]);

export const RS_SUPABASE_IDS = Object.freeze({
  companyId: "comp_rs_test",
  capitalRegionId: "reg_id_capital",
  regularRegionId: "reg_id_bandung",
  products: Object.freeze({
    coffee: Object.freeze({
      key: "coffee",
      workplaceType: "restaurant_coffee",
      recipeId: "rec_restaurant_coffee",
      licenseId: "lic_comp_rs_test_coffee",
      outputResource: "coffee",
      label: "Coffee",
      defaultRatios: Object.freeze({ coffee_beans: 0.04 }),
      capitalWorkplaceId: "comp_rs_test_reg_id_capital_coffee_1",
      regularWorkplaceId: "comp_rs_test_reg_id_bandung_coffee_1",
    }),
    breakfast: Object.freeze({
      key: "breakfast",
      workplaceType: "restaurant_breakfast",
      recipeId: "rec_restaurant_breakfast",
      licenseId: "lic_comp_rs_test_breakfast",
      outputResource: "breakfast",
      label: "Breakfast",
      defaultRatios: Object.freeze({ bread: 0.4, bacon: 0.2 }),
      capitalWorkplaceId: "comp_rs_test_reg_id_capital_breakfast_1",
      regularWorkplaceId: "comp_rs_test_reg_id_bandung_breakfast_1",
    }),
    snack: Object.freeze({
      key: "snack",
      workplaceType: "restaurant_snack",
      recipeId: "rec_restaurant_snack",
      licenseId: "lic_comp_rs_test_snack",
      outputResource: "snack",
      label: "Snack",
      defaultRatios: Object.freeze({ bread: 0.1, cheese: 0.1 }),
      capitalWorkplaceId: "comp_rs_test_reg_id_capital_snack_1",
      regularWorkplaceId: "comp_rs_test_reg_id_bandung_snack_1",
    }),
    lunch: Object.freeze({
      key: "lunch",
      workplaceType: "restaurant_lunch",
      recipeId: "rec_restaurant_lunch",
      licenseId: "lic_comp_rs_test_lunch",
      outputResource: "lunch",
      label: "Lunch",
      defaultRatios: Object.freeze({ meat: 0.2, vegetables: 0.15 }),
      capitalWorkplaceId: "comp_rs_test_reg_id_capital_lunch_1",
      regularWorkplaceId: "comp_rs_test_reg_id_bandung_lunch_1",
    }),
    dinner: Object.freeze({
      key: "dinner",
      workplaceType: "restaurant_dinner",
      recipeId: "rec_restaurant_dinner",
      licenseId: "lic_comp_rs_test_dinner",
      outputResource: "dinner",
      label: "Dinner",
      defaultRatios: Object.freeze({ meat: 0.2, vegetables: 0.15 }),
      capitalWorkplaceId: "comp_rs_test_reg_id_capital_dinner_1",
      regularWorkplaceId: "comp_rs_test_reg_id_bandung_dinner_1",
    }),
  }),
});

function restHeaders() {
  return {
    apikey: RS_SUPABASE_CONFIG.PUBLISHABLE_KEY,
    Accept: "application/json",
  };
}

async function fetchTable(path) {
  const res = await fetch(`${RS_SUPABASE_CONFIG.URL}/rest/v1/${path}`, {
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

  const ratios = { ...defaultRatios };
  inputs.forEach((it) => { ratios[it.resource] = it.ratio; });

  return {
    id: rec.id,
    workplaceType: rec.workplace_type,
    inputResource: rec.input_resource,
    inputRatio: Number(rec.input_ratio ?? 0),
    input2Resource: rec.input2_resource || null,
    input2Ratio: rec.input2_ratio !== null && rec.input2_ratio !== undefined ? Number(rec.input2_ratio) : 0,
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
 * Baca data publik Restaurant dari Supabase (anon SELECT).
 * Membaca stok 6 bahan, inventaris 5 produk, 5 resep, 5 kuota licence,
 * saldo company, dan 10 workplace.
 */
export async function loadSupabasePublicRestaurantState() {
  const readErrors = [];
  const safeFetch = async (label, path) => {
    try {
      return await fetchTable(path);
    } catch (err) {
      readErrors.push({ path: label, message: err instanceof Error ? err.message : String(err) });
      return [];
    }
  };

  const cfgs = Object.values(RS_SUPABASE_IDS.products);
  const wpTypes = cfgs.map((c) => c.workplaceType).join(",");
  const outputs = cfgs.map((c) => c.outputResource).join(",");
  const allRes = [...RS_INPUT_RESOURCES, ...cfgs.map((c) => c.outputResource)].join(",");

  const [recipes, companies, licenses, inventories, workplaces] = await Promise.all([
    safeFetch("production_recipes", `production_recipes?workplace_type=in.(${wpTypes})&select=*`),
    safeFetch("companies", `companies?id=eq.${RS_SUPABASE_IDS.companyId}&select=*`),
    safeFetch(
      "production_licenses",
      `production_licenses?company_id=eq.${RS_SUPABASE_IDS.companyId}&resource_type=in.(${outputs})&select=*`
    ),
    safeFetch(
      "company_inventory",
      `company_inventory?company_id=eq.${RS_SUPABASE_IDS.companyId}&resource_type=in.(${allRes})&select=*`
    ),
    safeFetch(
      "workplaces",
      `workplaces?company_id=eq.${RS_SUPABASE_IDS.companyId}&resource_type=in.(${outputs})&select=*`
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

  const products = {};
  cfgs.forEach((cfg) => {
    const recipe = mapRecipe(
      recipes.find((r) => r.workplace_type === cfg.workplaceType && r.output_resource === cfg.outputResource),
      cfg.defaultRatios
    );
    const license = mapLicense(licenses.find((l) => l.resource_type === cfg.outputResource));
    products[cfg.key] = {
      key: cfg.key,
      label: cfg.label,
      workplaceType: cfg.workplaceType,
      outputResource: cfg.outputResource,
      recipe,
      license,
      regions: {
        capital: {
          region: { id: RS_SUPABASE_IDS.capitalRegionId, name: "Jakarta (Capital)", isCapital: true },
          workplace: findWp(cfg.outputResource, RS_SUPABASE_IDS.capitalRegionId),
        },
        region: {
          region: { id: RS_SUPABASE_IDS.regularRegionId, name: "Bandung (Region Biasa)", isCapital: false },
          workplace: findWp(cfg.outputResource, RS_SUPABASE_IDS.regularRegionId),
        },
      },
    };
  });

  const invMap = {};
  for (const res of [...RS_INPUT_RESOURCES, ...cfgs.map((c) => c.outputResource)]) {
    invMap[res] = findInv(res);
  }

  const seeded = !!(
    company &&
    cfgs.every((c) => products[c.key].recipe && products[c.key].license && products[c.key].regions.capital.workplace)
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
    inventories: invMap,
    products,
  };
}

/**
 * Jalankan transaksi produksi atomik Restaurant melalui Edge Function smooth-service.
 * Memanggil RPC production_shift existing tanpa perubahan (1 atau 2 bahan per produk).
 */
export async function executeSupabaseRestaurantProductionShift(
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
    res = await fetch(RS_SUPABASE_CONFIG.EDGE_WORK_SHIFT_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        apikey: RS_SUPABASE_CONFIG.PUBLISHABLE_KEY,
        Authorization: `Bearer ${RS_SUPABASE_CONFIG.PUBLISHABLE_KEY}`,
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
