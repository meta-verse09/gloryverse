/**
 * Glory Verse — Supabase Milk and Coffee Shop (Guest Service, 3 Produk) Production Client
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
 *   - milk_coffee_shop_coffee:    coffee_beans 0.04 -> 1 coffee
 *   - milk_coffee_shop_milk_jug:  processed_milk 0.2 -> 1 milk_jug
 *   - milk_coffee_shop_mocaccino: chocolate 0.5, processed_milk 0.1 -> 1 mocaccino
 *     (Coffee Beans 0.04, Electricity 0.07, Water 0.07 hanya referensi.)
 */

import {
  SUPABASE_STATE_CONFIG,
  setCachedPlayerState,
} from "./player-state.js?v=2026-12-27-supabase-23";

export const MCS_SUPABASE_CONFIG = Object.freeze({
  URL: SUPABASE_STATE_CONFIG.URL,
  PUBLISHABLE_KEY: SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY,
  EDGE_WORK_SHIFT_URL: SUPABASE_STATE_CONFIG.EDGE_URL,
});

export const MCS_INPUT_RESOURCES = Object.freeze([
  "coffee_beans",
  "processed_milk",
  "chocolate",
]);

export const MCS_SUPABASE_IDS = Object.freeze({
  companyId: "comp_mcs_test",
  capitalRegionId: "reg_id_capital",
  regularRegionId: "reg_id_bandung",
  products: Object.freeze({
    coffee: Object.freeze({
      key: "coffee",
      workplaceType: "milk_coffee_shop_coffee",
      recipeId: "rec_milk_coffee_shop_coffee",
      licenseId: "lic_comp_mcs_test_coffee",
      outputResource: "coffee",
      label: "Coffee",
      defaultRatios: Object.freeze({ coffee_beans: 0.04 }),
      capitalWorkplaceId: "comp_mcs_test_reg_id_capital_coffee_1",
      regularWorkplaceId: "comp_mcs_test_reg_id_bandung_coffee_1",
    }),
    milkJug: Object.freeze({
      key: "milkJug",
      workplaceType: "milk_coffee_shop_milk_jug",
      recipeId: "rec_milk_coffee_shop_milk_jug",
      licenseId: "lic_comp_mcs_test_milk_jug",
      outputResource: "milk_jug",
      label: "Milk Jug",
      defaultRatios: Object.freeze({ processed_milk: 0.2 }),
      capitalWorkplaceId: "comp_mcs_test_reg_id_capital_milk_jug_1",
      regularWorkplaceId: "comp_mcs_test_reg_id_bandung_milk_jug_1",
    }),
    mocaccino: Object.freeze({
      key: "mocaccino",
      workplaceType: "milk_coffee_shop_mocaccino",
      recipeId: "rec_milk_coffee_shop_mocaccino",
      licenseId: "lic_comp_mcs_test_mocaccino",
      outputResource: "mocaccino",
      label: "Mocaccino",
      defaultRatios: Object.freeze({ chocolate: 0.5, processed_milk: 0.1 }),
      capitalWorkplaceId: "comp_mcs_test_reg_id_capital_mocaccino_1",
      regularWorkplaceId: "comp_mcs_test_reg_id_bandung_mocaccino_1",
    }),
  }),
});

function restHeaders() {
  return {
    apikey: MCS_SUPABASE_CONFIG.PUBLISHABLE_KEY,
    Accept: "application/json",
  };
}

async function fetchTable(path) {
  const res = await fetch(`${MCS_SUPABASE_CONFIG.URL}/rest/v1/${path}`, {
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
 * Baca data publik Milk and Coffee Shop dari Supabase (anon SELECT).
 * Membaca stok 3 bahan (coffee_beans, processed_milk, chocolate),
 * inventaris 3 produk (coffee, milk_jug, mocaccino), 3 resep, 3 kuota licence,
 * saldo company, dan 6 workplace.
 */
export async function loadSupabasePublicMilkCoffeeShopState() {
  const readErrors = [];
  const safeFetch = async (label, path) => {
    try {
      return await fetchTable(path);
    } catch (err) {
      readErrors.push({ path: label, message: err instanceof Error ? err.message : String(err) });
      return [];
    }
  };

  const cfCfg = MCS_SUPABASE_IDS.products.coffee;
  const mjCfg = MCS_SUPABASE_IDS.products.milkJug;
  const mcCfg = MCS_SUPABASE_IDS.products.mocaccino;

  const wpTypes = [cfCfg.workplaceType, mjCfg.workplaceType, mcCfg.workplaceType].join(",");
  const outputs = [cfCfg.outputResource, mjCfg.outputResource, mcCfg.outputResource].join(",");
  const allRes = [...MCS_INPUT_RESOURCES, cfCfg.outputResource, mjCfg.outputResource, mcCfg.outputResource].join(",");

  const [recipes, companies, licenses, inventories, workplaces] = await Promise.all([
    safeFetch("production_recipes", `production_recipes?workplace_type=in.(${wpTypes})&select=*`),
    safeFetch("companies", `companies?id=eq.${MCS_SUPABASE_IDS.companyId}&select=*`),
    safeFetch(
      "production_licenses",
      `production_licenses?company_id=eq.${MCS_SUPABASE_IDS.companyId}&resource_type=in.(${outputs})&select=*`
    ),
    safeFetch(
      "company_inventory",
      `company_inventory?company_id=eq.${MCS_SUPABASE_IDS.companyId}&resource_type=in.(${allRes})&select=*`
    ),
    safeFetch(
      "workplaces",
      `workplaces?company_id=eq.${MCS_SUPABASE_IDS.companyId}&resource_type=in.(${outputs})&select=*`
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
    return {
      key: cfg.key,
      label: cfg.label,
      workplaceType: cfg.workplaceType,
      outputResource: cfg.outputResource,
      recipe,
      license,
      regions: {
        capital: {
          region: { id: MCS_SUPABASE_IDS.capitalRegionId, name: "Jakarta (Capital)", isCapital: true },
          workplace: findWp(cfg.outputResource, MCS_SUPABASE_IDS.capitalRegionId),
        },
        region: {
          region: { id: MCS_SUPABASE_IDS.regularRegionId, name: "Bandung (Region Biasa)", isCapital: false },
          workplace: findWp(cfg.outputResource, MCS_SUPABASE_IDS.regularRegionId),
        },
      },
    };
  };

  const coffee = buildProduct(cfCfg);
  const milkJug = buildProduct(mjCfg);
  const mocaccino = buildProduct(mcCfg);

  const seeded = !!(
    company &&
    coffee.recipe && milkJug.recipe && mocaccino.recipe &&
    coffee.license && milkJug.license && mocaccino.license &&
    coffee.regions.capital.workplace &&
    milkJug.regions.capital.workplace &&
    mocaccino.regions.capital.workplace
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
      coffee_beans: findInv("coffee_beans"),
      processed_milk: findInv("processed_milk"),
      chocolate: findInv("chocolate"),
      coffee: findInv("coffee"),
      milk_jug: findInv("milk_jug"),
      mocaccino: findInv("mocaccino"),
    },
    products: {
      coffee,
      milkJug,
      mocaccino,
    },
  };
}

/**
 * Jalankan transaksi produksi atomik Milk and Coffee Shop melalui Edge Function smooth-service.
 * Memanggil RPC production_shift existing tanpa perubahan (1 atau 2 bahan).
 */
export async function executeSupabaseMilkCoffeeShopProductionShift(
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
    res = await fetch(MCS_SUPABASE_CONFIG.EDGE_WORK_SHIFT_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        apikey: MCS_SUPABASE_CONFIG.PUBLISHABLE_KEY,
        Authorization: `Bearer ${MCS_SUPABASE_CONFIG.PUBLISHABLE_KEY}`,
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
