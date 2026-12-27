/**
 * Glory Verse — Supabase Military Factory (Engineering, 7 Produk) Production Client
 *
 * Hanya memakai URL publik dan publishable key Supabase (TIDAK ADA service_role key).
 * Pembacaan publik lewat REST API dengan policy SELECT-only.
 * Eksekusi tombol Kerja selalu melewati Edge Function `smooth-service` (action: "produce").
 *
 * Menggunakan RPC production_shift existing tanpa perubahan (maks 2 bahan/produk, rasio > 2 dikecilkan 1/10):
 *   - military_chemical_bomb:     military_parts 2.0, processed_fuel 1.0 (10/10) -> 1 chemical_bomb
 *   - military_nuclear_bomb:      military_parts 1.0 (10/10), processed_fuel 3.5 (35/10) -> 1 nuclear_bomb
 *   - military_ballistic_missile: military_parts 1.0, processed_fuel 1.0 (10/10) -> 1 ballistic_missile
 *   - military_heavy_tank:        military_parts 0.5 (5/10), military_schematic 2.0 -> 1 heavy_tank
 *   - military_bomber_jet:        military_parts 0.8 (8/10), military_schematic 0.4 (4/10) -> 1 bomber_jet
 *   - military_vehicle_upgrade:   military_parts 0.2, military_schematic 0.5 -> 1 military_vehicle_upgrade
 *   - military_gas_mask:          military_parts 0.2, military_schematic 0.6 -> 1 gas_mask
 */

import {
  SUPABASE_STATE_CONFIG,
  setCachedPlayerState,
} from "./player-state.js?v=2026-12-27-supabase-33";

export const MILF_SUPABASE_CONFIG = Object.freeze({
  URL: SUPABASE_STATE_CONFIG.URL,
  PUBLISHABLE_KEY: SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY,
  EDGE_WORK_SHIFT_URL: SUPABASE_STATE_CONFIG.EDGE_URL,
});

export const MILF_INPUT_RESOURCES = Object.freeze([
  "military_parts",
  "processed_fuel",
  "chemical_compounds",
  "uranium",
  "military_schematic",
]);

export const MILF_SUPABASE_IDS = Object.freeze({
  companyId: "comp_milf_test",
  capitalRegionId: "reg_id_capital",
  regularRegionId: "reg_id_bandung",
  products: Object.freeze({
    chemicalBomb: Object.freeze({
      key: "chemicalBomb",
      workplaceType: "military_chemical_bomb",
      recipeId: "rec_military_chemical_bomb",
      licenseId: "lic_comp_milf_chemical_bomb",
      outputResource: "chemical_bomb",
      in1: "military_parts",
      in2: "processed_fuel",
      label: "Chemical Bomb",
      shortLabel: "Chem. Bomb",
      refNote: "Ref: Chem. Comp. 5.0, Elec 45.0, Water 10.0",
      defaultRatios: Object.freeze({ military_parts: 2.0, processed_fuel: 1.0 }),
    }),
    nuclearBomb: Object.freeze({
      key: "nuclearBomb",
      workplaceType: "military_nuclear_bomb",
      recipeId: "rec_military_nuclear_bomb",
      licenseId: "lic_comp_milf_nuclear_bomb",
      outputResource: "nuclear_bomb",
      in1: "military_parts",
      in2: "processed_fuel",
      label: "Nuclear Bomb",
      shortLabel: "Nuke Bomb",
      refNote: "Ref: Uranium 5.0, Elec 80.0, Water 15.0",
      defaultRatios: Object.freeze({ military_parts: 1.0, processed_fuel: 3.5 }),
    }),
    ballisticMissile: Object.freeze({
      key: "ballisticMissile",
      workplaceType: "military_ballistic_missile",
      recipeId: "rec_military_ballistic_missile",
      licenseId: "lic_comp_milf_ballistic_missile",
      outputResource: "ballistic_missile",
      in1: "military_parts",
      in2: "processed_fuel",
      label: "Ballistic Missile",
      shortLabel: "Missile",
      refNote: "Ref: Elec 20.0, Water 2.0",
      defaultRatios: Object.freeze({ military_parts: 1.0, processed_fuel: 1.0 }),
    }),
    heavyTank: Object.freeze({
      key: "heavyTank",
      workplaceType: "military_heavy_tank",
      recipeId: "rec_military_heavy_tank",
      licenseId: "lic_comp_milf_heavy_tank",
      outputResource: "heavy_tank",
      in1: "military_parts",
      in2: "military_schematic",
      label: "Heavy Tank",
      shortLabel: "Tank",
      refNote: "Ref: Elec 25.0, Water 5.0",
      defaultRatios: Object.freeze({ military_parts: 0.5, military_schematic: 2.0 }),
    }),
    bomberJet: Object.freeze({
      key: "bomberJet",
      workplaceType: "military_bomber_jet",
      recipeId: "rec_military_bomber_jet",
      licenseId: "lic_comp_milf_bomber_jet",
      outputResource: "bomber_jet",
      in1: "military_parts",
      in2: "military_schematic",
      label: "Bomber Jet",
      shortLabel: "Bomber",
      refNote: "Ref: Elec 40.0, Water 9.0",
      defaultRatios: Object.freeze({ military_parts: 0.8, military_schematic: 0.4 }),
    }),
    vehicleUpgrade: Object.freeze({
      key: "vehicleUpgrade",
      workplaceType: "military_vehicle_upgrade",
      recipeId: "rec_military_vehicle_upgrade",
      licenseId: "lic_comp_milf_vehicle_upgrade",
      outputResource: "military_vehicle_upgrade",
      in1: "military_parts",
      in2: "military_schematic",
      label: "Vehicle Upgrade",
      shortLabel: "Upgrade",
      refNote: "Ref: Uranium 0.05, Elec 10.0, Water 3.0",
      defaultRatios: Object.freeze({ military_parts: 0.2, military_schematic: 0.5 }),
    }),
    gasMask: Object.freeze({
      key: "gasMask",
      workplaceType: "military_gas_mask",
      recipeId: "rec_military_gas_mask",
      licenseId: "lic_comp_milf_gas_mask",
      outputResource: "gas_mask",
      in1: "military_parts",
      in2: "military_schematic",
      label: "Gas Mask",
      shortLabel: "Gas Mask",
      refNote: "Ref: Elec 5.0, Water 1.0",
      defaultRatios: Object.freeze({ military_parts: 0.2, military_schematic: 0.6 }),
    }),
  }),
});

function restHeaders() {
  return {
    apikey: MILF_SUPABASE_CONFIG.PUBLISHABLE_KEY,
    Accept: "application/json",
  };
}

async function fetchTable(path) {
  const res = await fetch(`${MILF_SUPABASE_CONFIG.URL}/rest/v1/${path}`, {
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

export async function loadSupabasePublicMilitaryFactoryState() {
  const readErrors = [];
  const safeFetch = async (label, path) => {
    try {
      return await fetchTable(path);
    } catch (err) {
      readErrors.push({ path: label, message: err instanceof Error ? err.message : String(err) });
      return [];
    }
  };

  const cfgs = Object.values(MILF_SUPABASE_IDS.products);
  const wpTypes = cfgs.map((c) => c.workplaceType).join(",");
  const outputs = cfgs.map((c) => c.outputResource).join(",");
  const allRes = [...MILF_INPUT_RESOURCES, ...cfgs.map((c) => c.outputResource)].join(",");

  const [recipes, companies, licenses, inventories, workplaces] = await Promise.all([
    safeFetch("production_recipes", `production_recipes?workplace_type=in.(${wpTypes})&select=*`),
    safeFetch("companies", `companies?id=eq.${MILF_SUPABASE_IDS.companyId}&select=*`),
    safeFetch(
      "production_licenses",
      `production_licenses?company_id=eq.${MILF_SUPABASE_IDS.companyId}&resource_type=in.(${outputs})&select=*`
    ),
    safeFetch(
      "company_inventory",
      `company_inventory?company_id=eq.${MILF_SUPABASE_IDS.companyId}&resource_type=in.(${allRes})&select=*`
    ),
    safeFetch(
      "workplaces",
      `workplaces?company_id=eq.${MILF_SUPABASE_IDS.companyId}&resource_type=in.(${outputs})&select=*`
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
          region: { id: MILF_SUPABASE_IDS.capitalRegionId, name: "Jakarta (Capital)", isCapital: true },
          workplace: findWp(cfg.outputResource, MILF_SUPABASE_IDS.capitalRegionId),
        },
        region: {
          region: { id: MILF_SUPABASE_IDS.regularRegionId, name: "Bandung (Region Biasa)", isCapital: false },
          workplace: findWp(cfg.outputResource, MILF_SUPABASE_IDS.regularRegionId),
        },
      },
    };
  });

  const invMap = {};
  for (const res of [...MILF_INPUT_RESOURCES, ...cfgs.map((c) => c.outputResource)]) {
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

export async function executeSupabaseMilitaryFactoryProductionShift(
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
    res = await fetch(MILF_SUPABASE_CONFIG.EDGE_WORK_SHIFT_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        apikey: MILF_SUPABASE_CONFIG.PUBLISHABLE_KEY,
        Authorization: `Bearer ${MILF_SUPABASE_CONFIG.PUBLISHABLE_KEY}`,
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
