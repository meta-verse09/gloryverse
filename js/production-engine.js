/**
 * Glory Verse — General Resource Production Engine (Starter Tier Client-SDK + Rules)
 *
 * TODO: MIGRATION_TO_ADMIN_SDK
 * Arsitektur saat ini adalah tahap Google-hosted Starter Tier (client SDK + Firestore transaction + strict firestore.rules).
 * Ketika Glory Verse dipindahkan ke project Firebase milik sendiri (dengan billing & IAM aktif),
 * pindahkan fungsi executeWorkShift(), seedTestData(), dan resetDailyRegionStocks() ke backend server (server.js)
 * menggunakan Firebase Admin SDK. Rumus dan struktur koleksi Firestore di bawah ini TIDAK PERLU diubah.
 */

import {
  doc,
  getDoc,
  getDocFromServer,
  setDoc,
  updateDoc,
  runTransaction,
  serverTimestamp
} from "https://www.gstatic.com/firebasejs/10.13.2/firebase-firestore.js";

// ============================================================
// LOCKED ECONOMY CONSTANTS (JANGAN DIUBAH)
// ============================================================
export const PRODUCTION_CONSTANTS = Object.freeze({
  SHIFT_HOURS: 4,
  MAX_REGULAR_SHIFTS_PER_UTC_DAY: 2,
  MIN_ENERGY_TO_WORK: 40,
  ENERGY_COST_PER_SHIFT: 20,
  MAX_SKILL: 100,
  COMPANY_CREATE_DIAMOND: 30,
  BRANCH_LICENSE_DIAMOND: 3,
  EXTRA_WORKPLACE_DIAMOND: 3,
  PRODUCTION_LICENSE_DIAMOND: 1,
  PRODUCTION_LICENSE_QUOTA: 500,
  GATHERING_BASE_OUTPUT: 10
});

// Resource registry — reusable untuk Coffee, Grapes, Cotton, Cereal, Vegetables, Herbs, dll.
export const RESOURCE_REGISTRY = Object.freeze({
  wood:       { resourceType: "wood",       label: "Wood",       category: "gathering", skillKey: "gathering_skill", baseOutput: 10 },
  coffee:     { resourceType: "coffee",     label: "Coffee",     category: "gathering", skillKey: "gathering_skill", baseOutput: 10 },
  grapes:     { resourceType: "grapes",     label: "Grapes",     category: "gathering", skillKey: "gathering_skill", baseOutput: 10 },
  cotton:     { resourceType: "cotton",     label: "Cotton",     category: "gathering", skillKey: "gathering_skill", baseOutput: 10 },
  vegetables: { resourceType: "vegetables", label: "Vegetables", category: "gathering", skillKey: "gathering_skill", baseOutput: 10 },
  cereal:     { resourceType: "cereal",     label: "Cereal",     category: "gathering", skillKey: "gathering_skill", baseOutput: 10 },
  herbs:      { resourceType: "herbs",      label: "Herbs",      category: "gathering", skillKey: "gathering_skill", baseOutput: 10 }
});

// Test seed identifiers (1 test country, 2 regions, 1 Wood Cutter company)
export const SEED_IDS = Object.freeze({
  countryId: "id_test",
  capitalRegionId: "reg_id_capital",
  regularRegionId: "reg_id_bandung",
  capitalResourceId: "reg_id_capital_wood",
  regularResourceId: "reg_id_bandung_wood",
  companyId: "comp_wc_test",
  capitalBranchId: "comp_wc_test_reg_id_capital",
  regularBranchId: "comp_wc_test_reg_id_bandung",
  capitalWorkplaceId: "comp_wc_test_reg_id_capital_wood_1",
  regularWorkplaceId: "comp_wc_test_reg_id_bandung_wood_1",
  licenseId: "lic_comp_wc_test_wood",
  inventoryId: "comp_wc_test_wood"
});

export function round2(val) {
  return Math.round((Number(val) + Number.EPSILON) * 100) / 100;
}

export function fmtId(val) {
  return Number(val || 0).toFixed(2).replace(".", ",");
}

export function getUtcDateString(date = new Date()) {
  return date.toISOString().slice(0, 10);
}

/**
 * Structured Firestore error wrapper conforming to FirestoreErrorInfo.
 */
export const OperationType = Object.freeze({
  CREATE: "create",
  UPDATE: "update",
  DELETE: "delete",
  LIST: "list",
  GET: "get",
  WRITE: "write"
});

export function handleFirestoreError(auth, error, operationType, path) {
  const user = auth?.currentUser || null;
  const errInfo = {
    error: error instanceof Error ? error.message : String(error),
    authInfo: {
      userId: user?.uid || null,
      email: user?.email || null,
      emailVerified: user?.emailVerified ?? null,
      isAnonymous: user?.isAnonymous ?? null,
      tenantId: user?.tenantId || null,
      providerInfo: user?.providerData?.map((p) => ({
        providerId: p.providerId,
        email: p.email
      })) || []
    },
    operationType,
    path: path || null
  };
  console.error("Firestore Error:", JSON.stringify(errInfo));
  throw new Error(JSON.stringify(errInfo));
}

export async function testFirestoreConnection(db) {
  try {
    await getDocFromServer(doc(db, "test", "connection"));
    return true;
  } catch (err) {
    if (err instanceof Error && err.message.includes("the client is offline")) {
      console.error("Please check your Firebase configuration.");
    }
    return false;
  }
}

/**
 * ============================================================
 * LOCKED GENERAL PRODUCTION CALCULATION ENGINE
 * Exact formula:
 *   PROD = (Energy * 0.45) + (EconomicScore * 0.30) + (Skill * 0.25) + BonusNegara + BonusOrganisasi
 *   HasilRumus = HasilDasar * (PROD / 100) * (StokResourceRegion / 100)
 *   HasilAktual = min(HasilRumus, SisaKuotaLicence, SisaStokRegion)
 *   UpahDiterima = UpahPerJam * 4 * PROD / 100
 * ============================================================
 */
export function calculateProduction({
  energy = 0,
  economicScore = 0,
  skill = 0,
  countryBonus = 0,
  orgBonus = 0,
  baseOutput = PRODUCTION_CONSTANTS.GATHERING_BASE_OUTPUT,
  regionStock = 0,
  licenseQuota = 0,
  hourlyWageGold = 0
}) {
  const e = Number(energy || 0);
  const eco = Number(economicScore || 0);
  const sk = Number(skill || 0);
  const cb = Number(countryBonus || 0);
  const ob = Number(orgBonus || 0);
  const base = Number(baseOutput || 10);
  const stock = Math.max(0, Number(regionStock || 0));
  const quota = Math.max(0, Number(licenseQuota || 0));
  const wage = Math.max(0, Number(hourlyWageGold || 0));

  const prodRaw = (e * 0.45) + (eco * 0.30) + (sk * 0.25) + cb + ob;
  const prodPct = round2(Math.max(0, prodRaw));
  const formulaOutputRaw = base * (prodPct / 100) * (stock / 100);
  const formulaOutput = round2(Math.max(0, formulaOutputRaw));
  const actualOutput = round2(Math.max(0, Math.min(formulaOutput, stock, quota)));
  const stockAfter = round2(Math.max(0, stock - actualOutput));
  const quotaAfter = round2(Math.max(0, quota - actualOutput));
  const wagePaidGold = round2(Math.max(0, wage * PRODUCTION_CONSTANTS.SHIFT_HOURS * (prodPct / 100)));

  return {
    prodPct,
    formulaOutput,
    actualOutput,
    stockBefore: round2(stock),
    stockAfter,
    quotaBefore: round2(quota),
    quotaAfter,
    wagePaidGold,
    treesFelledVisual: Math.floor(actualOutput)
  };
}

/**
 * Check if seed data exists and return complete state for a resource type (e.g. 'wood').
 */
export async function loadProductionState(db, auth, resourceType = "wood") {
  const cfg = RESOURCE_REGISTRY[resourceType];
  if (!cfg) throw new Error(`Resource tidak dikenal: ${resourceType}`);

  const readErrors = [];
  const readDoc = async (coll, id) => {
    const path = `${coll}/${id}`;
    try {
      return await getDoc(doc(db, coll, id));
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      readErrors.push({ path, message: msg });
      console.error("Firestore Read Error:", JSON.stringify({
        path,
        error: msg,
        uid: auth?.currentUser?.uid || null,
        email: auth?.currentUser?.email || null
      }));
      return null;
    }
  };

  const [countrySnap, capRegSnap, regRegSnap, capResSnap, regResSnap, capWpSnap, regWpSnap, licSnap] = await Promise.all([
    readDoc("countries", SEED_IDS.countryId),
    readDoc("regions", SEED_IDS.capitalRegionId),
    readDoc("regions", SEED_IDS.regularRegionId),
    readDoc("regionResources", `${SEED_IDS.capitalRegionId}_${resourceType}`),
    readDoc("regionResources", `${SEED_IDS.regularRegionId}_${resourceType}`),
    readDoc("workplaces", `${SEED_IDS.companyId}_${SEED_IDS.capitalRegionId}_${resourceType}_1`),
    readDoc("workplaces", `${SEED_IDS.companyId}_${SEED_IDS.regularRegionId}_${resourceType}_1`),
    readDoc("productionLicenses", `lic_${SEED_IDS.companyId}_${resourceType}`)
  ]);

  const exists = (s) => !!(s && s.exists());
  const data = (s) => (exists(s) ? s.data() : null);

  const seeded = exists(countrySnap) && exists(capResSnap) && exists(regResSnap) && exists(licSnap) && exists(capWpSnap) && exists(regWpSnap);

  let company = null;
  let inventory = null;
  let myShiftsToday = [];
  let capitalBranch = null;
  let regularBranch = null;

  if (seeded) {
    const [cbSnap, rbSnap] = await Promise.all([
      readDoc("companyBranches", SEED_IDS.capitalBranchId),
      readDoc("companyBranches", SEED_IDS.regularBranchId)
    ]);
    capitalBranch = data(cbSnap);
    regularBranch = data(rbSnap);
  }

  const utcDate = getUtcDateString();
  if (auth?.currentUser && seeded) {
    const uid = auth.currentUser.uid;
    const [compSnap, invSnap, shift1Snap, shift2Snap] = await Promise.all([
      readDoc("companies", SEED_IDS.companyId),
      readDoc("companyInventory", `${SEED_IDS.companyId}_${resourceType}`),
      readDoc("workShifts", `shift_${uid}_${utcDate}_1`),
      readDoc("workShifts", `shift_${uid}_${utcDate}_2`)
    ]);
    company = data(compSnap);
    inventory = data(invSnap);
    if (exists(shift1Snap)) myShiftsToday.push(shift1Snap.data());
    if (exists(shift2Snap)) myShiftsToday.push(shift2Snap.data());
  }

  return {
    seeded,
    readErrors,
    utcDate,
    country: data(countrySnap),
    license: data(licSnap),
    company,
    inventory,
    myShiftsToday,
    regions: {
      capital: {
        region: data(capRegSnap),
        resource: data(capResSnap),
        workplace: data(capWpSnap),
        branch: capitalBranch
      },
      region: {
        region: data(regRegSnap),
        resource: data(regResSnap),
        workplace: data(regWpSnap),
        branch: regularBranch
      }
    }
  };
}

/**
 * One-time idempotent test seed (ADMIN ONLY per firestore.rules).
 * Seeds:
 *  - 1 test country (id_test)
 *  - Capital region with Wood 50
 *  - Regular region with Wood 15
 *  - 1 Wood Cutter company with 500 Gold wage treasury & 100 Diamond
 *  - Active Capital branch + workplace
 *  - Active Regular branch + workplace
 *  - Shared Wood production license (quota 500)
 *  - Company inventory (Wood 0)
 *
 * TODO: MIGRATION_TO_ADMIN_SDK — Move seed execution to server CLI/admin route.
 */
export async function seedWoodCutterTestData(db, auth) {
  const user = auth?.currentUser;
  if (!user) throw new Error("Silakan login terlebih dahulu sebagai admin untuk menyiapkan data percobaan.");

  const utcDate = getUtcDateString();
  const nowIso = new Date().toISOString();

  try {
    await setDoc(doc(db, "countries", SEED_IDS.countryId), {
      id: SEED_IDS.countryId,
      name: "Nusantara (Test)",
      country_code: "ID",
      capitalRegionId: SEED_IDS.capitalRegionId,
      countryBonus: 0,
      isTestCountry: true,
      work_bonus: 0,
      jobs: 2,
      citizens: 1,
      updated_at: nowIso
    }, { merge: true });

    await setDoc(doc(db, "regions", SEED_IDS.capitalRegionId), {
      id: SEED_IDS.capitalRegionId,
      countryId: SEED_IDS.countryId,
      name: "Jakarta (Capital)",
      regionType: "capital",
      isCapital: true,
      active: true,
      createdAt: serverTimestamp()
    }, { merge: true });

    await setDoc(doc(db, "regions", SEED_IDS.regularRegionId), {
      id: SEED_IDS.regularRegionId,
      countryId: SEED_IDS.countryId,
      name: "Bandung (Region Biasa)",
      regionType: "regular",
      isCapital: false,
      active: true,
      createdAt: serverTimestamp()
    }, { merge: true });

    await setDoc(doc(db, "regionResources", SEED_IDS.capitalResourceId), {
      id: SEED_IDS.capitalResourceId,
      countryId: SEED_IDS.countryId,
      regionId: SEED_IDS.capitalRegionId,
      resourceType: "wood",
      maxStock: 50,
      stockRemaining: 50,
      lastResetUtcDate: utcDate,
      lastShiftId: "",
      updatedAt: serverTimestamp()
    }, { merge: true });

    await setDoc(doc(db, "regionResources", SEED_IDS.regularResourceId), {
      id: SEED_IDS.regularResourceId,
      countryId: SEED_IDS.countryId,
      regionId: SEED_IDS.regularRegionId,
      resourceType: "wood",
      maxStock: 15,
      stockRemaining: 15,
      lastResetUtcDate: utcDate,
      lastShiftId: "",
      updatedAt: serverTimestamp()
    }, { merge: true });

    await setDoc(doc(db, "companies", SEED_IDS.companyId), {
      id: SEED_IDS.companyId,
      owner_uid: user.uid,
      name: "Nusantara Timber Co.",
      countryId: SEED_IDS.countryId,
      homeRegionId: SEED_IDS.capitalRegionId,
      category: "gathering",
      resourceType: "wood",
      balanceGold: 500,
      diamondBalance: 100,
      hourlyWageGold: 2.5,
      active: true,
      lastShiftId: "",
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp()
    }, { merge: true });

    await setDoc(doc(db, "companyBranches", SEED_IDS.capitalBranchId), {
      id: SEED_IDS.capitalBranchId,
      companyId: SEED_IDS.companyId,
      countryId: SEED_IDS.countryId,
      regionId: SEED_IDS.capitalRegionId,
      isCapital: true,
      branchLicensePaid: 0,
      active: true,
      createdAt: serverTimestamp()
    }, { merge: true });

    await setDoc(doc(db, "companyBranches", SEED_IDS.regularBranchId), {
      id: SEED_IDS.regularBranchId,
      companyId: SEED_IDS.companyId,
      countryId: SEED_IDS.countryId,
      regionId: SEED_IDS.regularRegionId,
      isCapital: false,
      branchLicensePaid: PRODUCTION_CONSTANTS.BRANCH_LICENSE_DIAMOND,
      active: true,
      createdAt: serverTimestamp()
    }, { merge: true });

    await setDoc(doc(db, "productionLicenses", SEED_IDS.licenseId), {
      id: SEED_IDS.licenseId,
      companyId: SEED_IDS.companyId,
      resourceType: "wood",
      quotaTotal: PRODUCTION_CONSTANTS.PRODUCTION_LICENSE_QUOTA,
      quotaRemaining: PRODUCTION_CONSTANTS.PRODUCTION_LICENSE_QUOTA,
      priceDiamond: PRODUCTION_CONSTANTS.PRODUCTION_LICENSE_DIAMOND,
      active: true,
      lastShiftId: "",
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp()
    }, { merge: true });

    await setDoc(doc(db, "workplaces", SEED_IDS.capitalWorkplaceId), {
      id: SEED_IDS.capitalWorkplaceId,
      companyId: SEED_IDS.companyId,
      branchId: SEED_IDS.capitalBranchId,
      countryId: SEED_IDS.countryId,
      regionId: SEED_IDS.capitalRegionId,
      regionResourceId: SEED_IDS.capitalResourceId,
      licenseId: SEED_IDS.licenseId,
      category: "gathering",
      resourceType: "wood",
      skillKey: "gathering_skill",
      baseOutput: PRODUCTION_CONSTANTS.GATHERING_BASE_OUTPUT,
      hourlyWageGold: 2.5,
      shiftHours: PRODUCTION_CONSTANTS.SHIFT_HOURS,
      maxWorkersPerDay: 20,
      active: true,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp()
    }, { merge: true });

    await setDoc(doc(db, "workplaces", SEED_IDS.regularWorkplaceId), {
      id: SEED_IDS.regularWorkplaceId,
      companyId: SEED_IDS.companyId,
      branchId: SEED_IDS.regularBranchId,
      countryId: SEED_IDS.countryId,
      regionId: SEED_IDS.regularRegionId,
      regionResourceId: SEED_IDS.regularResourceId,
      licenseId: SEED_IDS.licenseId,
      category: "gathering",
      resourceType: "wood",
      skillKey: "gathering_skill",
      baseOutput: PRODUCTION_CONSTANTS.GATHERING_BASE_OUTPUT,
      hourlyWageGold: 2.5,
      shiftHours: PRODUCTION_CONSTANTS.SHIFT_HOURS,
      maxWorkersPerDay: 20,
      active: true,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp()
    }, { merge: true });

    await setDoc(doc(db, "companyInventory", SEED_IDS.inventoryId), {
      id: SEED_IDS.inventoryId,
      companyId: SEED_IDS.companyId,
      resourceType: "wood",
      quantity: 0,
      lastShiftId: "",
      updatedAt: serverTimestamp()
    }, { merge: true });

    return { ok: true, utcDate };
  } catch (err) {
    handleFirestoreError(auth, err, OperationType.WRITE, "seed/wood_cutter");
  }
}

/**
 * Owner can update hourly wage for their company & both active workplaces.
 */
export async function updateWorkplaceHourlyWage(db, auth, companyId, workplaceIds, newWageGold) {
  const wage = round2(Number(newWageGold));
  if (isNaN(wage) || wage < 0 || wage > 10000) {
    throw new Error("Upah per jam tidak valid (0 - 10.000 Gold).");
  }
  try {
    await updateDoc(doc(db, "companies", companyId), {
      hourlyWageGold: wage,
      updatedAt: serverTimestamp()
    });
    for (const wpId of workplaceIds) {
      await updateDoc(doc(db, "workplaces", wpId), {
        hourlyWageGold: wage,
        updatedAt: serverTimestamp()
      });
    }
    return wage;
  } catch (err) {
    handleFirestoreError(auth, err, OperationType.UPDATE, `companies/${companyId}`);
  }
}

/**
 * Travel player to a region so they satisfy "only work in active workplace in current region".
 */
export async function travelPlayerToRegion(db, auth, regionId, regionName) {
  const user = auth?.currentUser;
  if (!user) throw new Error("Silakan login terlebih dahulu.");
  try {
    await updateDoc(doc(db, "users", user.uid), {
      current_region_id: regionId,
      region_name: regionName,
      updated_at: new Date().toISOString()
    });
  } catch (err) {
    handleFirestoreError(auth, err, OperationType.UPDATE, `users/${user.uid}`);
  }
}

/**
 * Atomic Work Shift Transaction (Starter Tier: Firestore runTransaction + strict firestore.rules)
 *
 * Notice: Frontend passes ONLY workplaceId + explicit slot (1 or 2).
 * All Energy, EconomicScore, Skill, Bonus, Stock, Quota, Wage, and Output are read from Firestore
 * inside the transaction and independently recomputed + enforced by firestore.rules!
 *
 * TODO: MIGRATION_TO_ADMIN_SDK — Replace client runTransaction with POST /api/work/shift
 * executed server-side via firebase-admin runTransaction. Keep exact same schema & formulas.
 */
export async function executeWorkShift(db, auth, { workplaceId, requestedSlot = null }) {
  const user = auth?.currentUser;
  if (!user) {
    throw new Error("Silakan login terlebih dahulu untuk bekerja.");
  }
  if (!workplaceId) {
    throw new Error("Workplace tidak valid.");
  }

  const utcDate = getUtcDateString();
  const userRef = doc(db, "users", user.uid);
  const wpRef = doc(db, "workplaces", workplaceId);

  let txDebug = null;
  const ALLOWED_USER_KEYS = [
    "id", "username", "email", "country_code", "country_name",
    "region", "region_name", "level", "xp", "energy", "health",
    "gold", "euro", "svct", "currency", "diamond", "income", "alerts", "messages",
    "work_bonus", "shifts_worked_today", "economic_score", "org_bonus",
    "gathering_skill", "hand_working_skill", "guest_servicing_skill",
    "engineering_skill", "writing_aesthetics_skill", "writing_skill", "extraction_skill",
    "citizenship_code", "citizenship_country_id", "citizenship_changed_at",
    "current_region_id", "last_shift_utc_date", "last_shift_id", "last_shift_at",
    "created_at", "updated_at"
  ];
  const ALLOWED_COMPANY_KEYS = [
    "id", "owner_uid", "name", "countryId", "homeRegionId", "category", "resourceType",
    "balanceGold", "diamondBalance", "hourlyWageGold", "active", "lastShiftId",
    "createdAt", "updatedAt"
  ];
  const ALLOWED_INV_KEYS = ["id", "companyId", "resourceType", "quantity", "lastShiftId", "updatedAt"];
  const findExtraKeys = (obj, allowed) => Object.keys(obj || {}).filter((k) => !allowed.includes(k));
  const findNullKeys = (obj) => Object.keys(obj || {}).filter((k) => obj[k] === null);
  const maskUidSuffix = (uid) => (uid && uid.length > 6 ? `***${uid.slice(-6)}` : "***");

  try {
    const result = await runTransaction(db, async (tx) => {
      // 1) Read authentic server-side documents inside transaction
      const wpSnap = await tx.get(wpRef);
      if (!wpSnap.exists()) throw new Error("Workplace tidak ditemukan.");
      const wp = wpSnap.data();

      if (wp.active !== true) throw new Error("Workplace sedang tidak aktif.");

      const countryRef = doc(db, "countries", wp.countryId);
      const branchRef = doc(db, "companyBranches", wp.branchId);
      const compRef = doc(db, "companies", wp.companyId);
      const rrRef = doc(db, "regionResources", wp.regionResourceId);
      const licRef = doc(db, "productionLicenses", wp.licenseId);
      const invId = `${wp.companyId}_${wp.resourceType}`;
      const invRef = doc(db, "companyInventory", invId);

      const [userSnap, countrySnap, branchSnap, compSnap, rrSnap, licSnap, invSnap] = await Promise.all([
        tx.get(userRef),
        tx.get(countryRef),
        tx.get(branchRef),
        tx.get(compRef),
        tx.get(rrRef),
        tx.get(licRef),
        tx.get(invRef)
      ]);

      if (!userSnap.exists()) throw new Error("Profil pemain belum ditemukan di database.");
      if (!countrySnap.exists()) throw new Error("Data negara tidak ditemukan.");
      if (!branchSnap.exists() || branchSnap.data().active !== true) {
        throw new Error("Branch perusahaan tidak aktif atau belum memiliki Branch Licence di region ini.");
      }
      if (!compSnap.exists() || compSnap.data().active !== true) {
        throw new Error("Perusahaan sedang tidak aktif.");
      }
      if (!rrSnap.exists()) throw new Error("Persediaan resource region tidak ditemukan.");
      if (!licSnap.exists() || licSnap.data().active !== true) {
        throw new Error("Licence produksi perusahaan tidak aktif.");
      }

      const u = userSnap.data();
      const country = countrySnap.data();
      const comp = compSnap.data();
      const rr = rrSnap.data();
      const lic = licSnap.data();
      const inv = invSnap.exists() ? invSnap.data() : { id: invId, companyId: wp.companyId, resourceType: wp.resourceType, quantity: 0 };

      // 2) Region presence validation
      if (u.current_region_id && u.current_region_id !== wp.regionId) {
        throw new Error("Anda hanya bisa bekerja pada workplace aktif di region tempat Anda berada saat ini.");
      }

      // 3) Determine unique deterministic shift ID (max 2 regular shifts per UTC server day)
      const isSameUtcDay = u.last_shift_utc_date === utcDate;
      const usedToday = isSameUtcDay ? Number(u.shifts_worked_today || 0) : 0;
      const slot = requestedSlot || (usedToday + 1);
      if (slot < 1 || slot > PRODUCTION_CONSTANTS.MAX_REGULAR_SHIFTS_PER_UTC_DAY) {
        throw new Error("Batas shift hari ini sudah tercapai (maksimal 2 shift reguler per hari server UTC).");
      }

      const shiftId = `shift_${user.uid}_${utcDate}_${slot}`;
      const shiftIdMasked = `shift_${maskUidSuffix(user.uid)}_${utcDate}_${slot}`;
      const shiftRef = doc(db, "workShifts", shiftId);
      const existingShift = await tx.get(shiftRef);
      if (existingShift.exists()) {
        throw new Error("Shift ini sudah diproses (mencegah klik ganda / duplikasi pembayaran).");
      }

      // 4) Validate Energy, Stock, Quota
      const energyBefore = Number(u.energy ?? 100);
      if (energyBefore < PRODUCTION_CONSTANTS.MIN_ENERGY_TO_WORK) {
        throw new Error("Energy Anda di bawah 40%. Pulihkan Energy terlebih dahulu sebelum bekerja.");
      }
      const stockBefore = Number(rr.stockRemaining ?? 0);
      if (stockBefore <= 0) {
        throw new Error("Resource region habis (stok Wood 0).");
      }
      const quotaBefore = Number(lic.quotaRemaining ?? 0);
      if (quotaBefore <= 0) {
        throw new Error("Kuota licence produksi company habis. Pemilik perlu membeli licence baru (1 Diamond = 500 unit).");
      }

      // 5) Compute production strictly from authentic DB values
      const economicScoreBefore = Number(u.economic_score ?? 0);
      const skillBefore = Number(u[wp.skillKey] ?? 0);
      const countryBonus = Number(country.countryBonus ?? 0);
      const orgBonus = Number(u.org_bonus ?? 0);
      const hourlyWageGold = Number(wp.hourlyWageGold ?? 0);

      const calc = calculateProduction({
        energy: energyBefore,
        economicScore: economicScoreBefore,
        skill: skillBefore,
        countryBonus,
        orgBonus,
        baseOutput: Number(wp.baseOutput || PRODUCTION_CONSTANTS.GATHERING_BASE_OUTPUT),
        regionStock: stockBefore,
        licenseQuota: quotaBefore,
        hourlyWageGold
      });

      const companyBalanceBefore = Number(comp.balanceGold ?? 0);
      if (companyBalanceBefore < calc.wagePaidGold) {
        throw new Error(`Saldo company tidak cukup untuk membayar upah (${fmtId(calc.wagePaidGold)} Gold dibutuhkan, saldo ${fmtId(companyBalanceBefore)} Gold).`);
      }

      // 6) Prepare post-shift values (decimal preserved as-is!)
      const newCompanyBalance = round2(companyBalanceBefore - calc.wagePaidGold);
      const newInventoryQty = round2(Number(inv.quantity || 0) + calc.actualOutput);
      const newEnergy = Math.max(0, round2(energyBefore - PRODUCTION_CONSTANTS.ENERGY_COST_PER_SHIFT));
      const newGold = round2(Number(u.gold || 0) + calc.wagePaidGold);
      const newEconomicScore = economicScoreBefore + 1;
      const newSkill = Math.min(PRODUCTION_CONSTANTS.MAX_SKILL, skillBefore + 1);
      const newShiftsToday = slot;
      const newXp = Number(u.xp || 0) + 15;

      // Capture safe diagnostic summary (no full uid, no PII values)
      txDebug = {
        docs: [
          `workShifts/${shiftIdMasked} (create)`,
          `regionResources/${wp.regionResourceId} (update)`,
          `productionLicenses/${wp.licenseId} (update)`,
          `companies/${wp.companyId} (update)`,
          `companyInventory/${invId} (${invSnap.exists() ? "update" : "create"})`,
          `users/${maskUidSuffix(user.uid)} (update)`
        ],
        shiftIdMasked,
        utcDate,
        slot,
        prodPct: calc.prodPct,
        formulaOutput: calc.formulaOutput,
        actualOutput: calc.actualOutput,
        hourlyWageGold,
        wagePaidGold: calc.wagePaidGold,
        stockBefore: calc.stockBefore,
        stockAfter: calc.stockAfter,
        quotaBefore: calc.quotaBefore,
        quotaAfter: calc.quotaAfter,
        compBalBefore: companyBalanceBefore,
        compBalAfter: newCompanyBalance,
        invBefore: Number(inv.quantity || 0),
        invAfter: newInventoryQty,
        energyType: typeof u.energy,
        energyBefore,
        energyAfter: newEnergy,
        goldBefore: Number(u.gold || 0),
        goldAfter: newGold,
        currentRegionId: u.current_region_id === undefined ? "(tidak ada)" : (u.current_region_id === null ? "(null)" : (u.current_region_id || "(kosong)")),
        wpRegionId: wp.regionId,
        userExtraKeys: findExtraKeys(u, ALLOWED_USER_KEYS),
        userNullKeys: findNullKeys(u),
        compExtraKeys: findExtraKeys(comp, ALLOWED_COMPANY_KEYS),
        compNullKeys: findNullKeys(comp),
        invExtraKeys: invSnap.exists() ? findExtraKeys(inv, ALLOWED_INV_KEYS) : [],
        ruleFailures: (() => {
          const fails = [];
          const isStr = (v) => typeof v === "string";
          const isNum = (v) => typeof v === "number" && !Number.isNaN(v);
          const isTsOrStr = (v) => isStr(v) || (v && typeof v === "object" && typeof v.toDate === "function");
          const checkUserStr = (k, maxLen, required = false) => {
            if (!(k in u)) { if (required) fails.push(`users.${k}:missing`); return; }
            if (!isStr(u[k])) fails.push(`users.${k}:type=${typeof u[k]}`);
            else if ((required && u[k].length === 0) || u[k].length > maxLen) fails.push(`users.${k}:len=${u[k].length}`);
          };
          const checkUserNum = (k, min, max = null) => {
            if (!(k in u)) return;
            if (!isNum(u[k])) fails.push(`users.${k}:type=${typeof u[k]}`);
            else if ((min !== null && u[k] < min) || (max !== null && u[k] > max)) fails.push(`users.${k}:range=${u[k]}`);
          };
          checkUserStr("id", 128, true);
          if ("id" in u && u.id !== user.uid) fails.push("users.id!=uid");
          checkUserStr("username", 50, true);
          checkUserStr("email", 128);
          checkUserStr("country_code", 5);
          checkUserStr("country_name", 60);
          checkUserStr("region", 100);
          checkUserStr("region_name", 100);
          checkUserNum("level", 1);
          checkUserNum("xp", 0);
          checkUserNum("energy", 0, 100);
          checkUserNum("health", 0, 100);
          checkUserNum("gold", 0);
          checkUserNum("euro", 0);
          checkUserNum("svct", 0);
          checkUserNum("currency", 0);
          checkUserNum("diamond", 0);
          checkUserNum("income", null);
          checkUserNum("alerts", null);
          checkUserNum("messages", null);
          checkUserNum("work_bonus", null);
          checkUserNum("shifts_worked_today", 0);
          checkUserNum("economic_score", 0);
          checkUserNum("org_bonus", 0, 500);
          ["gathering_skill","hand_working_skill","guest_servicing_skill","engineering_skill","writing_aesthetics_skill","writing_skill","extraction_skill"].forEach((k) => checkUserNum(k, 0, 100));
          checkUserStr("citizenship_code", 5);
          checkUserStr("citizenship_country_id", 64);
          checkUserStr("citizenship_changed_at", 64);
          if ("current_region_id" in u && u.current_region_id !== null) checkUserStr("current_region_id", 64);
          checkUserStr("last_shift_utc_date", 10);
          checkUserStr("last_shift_id", 128);
          checkUserStr("created_at", 64);
          ["id","owner_uid","name","countryId","homeRegionId","resourceType","balanceGold","hourlyWageGold","active"].forEach((k) => {
            if (!(k in comp)) fails.push(`companies.${k}:missing`);
          });
          if ("createdAt" in comp && !isTsOrStr(comp.createdAt)) fails.push(`companies.createdAt:type=${typeof comp.createdAt}`);
          if ("updatedAt" in comp && !isTsOrStr(comp.updatedAt)) fails.push(`companies.updatedAt:type=${typeof comp.updatedAt}`);
          if ("name" in comp && (!isStr(comp.name) || comp.name.length === 0 || comp.name.length > 80)) fails.push("companies.name:invalid");
          if ("diamondBalance" in comp && (!isNum(comp.diamondBalance) || comp.diamondBalance < 0)) fails.push("companies.diamondBalance:invalid");
          if (invSnap.exists()) {
            ["id","companyId","resourceType","quantity","lastShiftId"].forEach((k) => {
              if (!(k in inv)) fails.push(`companyInventory.${k}:missing`);
            });
            if (inv.companyId !== wp.companyId) fails.push("companyInventory.companyId!=wp");
            if (inv.resourceType !== wp.resourceType) fails.push("companyInventory.resourceType!=wp");
          }
          if (rr.id !== wp.regionResourceId) fails.push("regionResources.id!=rrId");
          if (rr.resourceType !== wp.resourceType) fails.push("regionResources.resourceType!=wp");
          if (lic.id !== wp.licenseId) fails.push("productionLicenses.id!=licId");
          if (lic.companyId !== wp.companyId) fails.push("productionLicenses.companyId!=wp");
          if (lic.resourceType !== wp.resourceType) fails.push("productionLicenses.resourceType!=wp");
          const br = branchSnap.data();
          if (br.id !== wp.branchId) fails.push("branch.id!=wp");
          if (br.companyId !== wp.companyId) fails.push("branch.companyId!=wp");
          if (br.regionId !== wp.regionId) fails.push("branch.regionId!=wp");
          if (wp.id !== workplaceId) fails.push("wp.id!=workplaceId");
          return fails;
        })()
      };

      // 7) Atomic writes — all 6 docs succeed together or fail together
      tx.set(shiftRef, {
        id: shiftId,
        workerUid: user.uid,
        companyId: wp.companyId,
        branchId: wp.branchId,
        workplaceId: wp.id,
        countryId: wp.countryId,
        regionId: wp.regionId,
        regionResourceId: wp.regionResourceId,
        licenseId: wp.licenseId,
        inventoryId: invId,
        resourceType: wp.resourceType,
        skillKey: wp.skillKey,
        utcDate,
        shiftSlot: slot,
        shiftHours: PRODUCTION_CONSTANTS.SHIFT_HOURS,
        energyBefore,
        economicScoreBefore,
        skillBefore,
        countryBonus,
        orgBonus,
        stockBefore: calc.stockBefore,
        quotaBefore: calc.quotaBefore,
        hourlyWageGold,
        prodPct: calc.prodPct,
        formulaOutput: calc.formulaOutput,
        actualOutput: calc.actualOutput,
        wagePaidGold: calc.wagePaidGold,
        stockAfter: calc.stockAfter,
        quotaAfter: calc.quotaAfter,
        status: "completed",
        startedAt: serverTimestamp(),
        completedAt: serverTimestamp()
      });

      tx.update(rrRef, {
        stockRemaining: calc.stockAfter,
        lastShiftId: shiftId,
        updatedAt: serverTimestamp()
      });

      tx.update(licRef, {
        quotaRemaining: calc.quotaAfter,
        lastShiftId: shiftId,
        updatedAt: serverTimestamp()
      });

      tx.update(compRef, {
        balanceGold: newCompanyBalance,
        lastShiftId: shiftId,
        updatedAt: serverTimestamp()
      });

      if (invSnap.exists()) {
        tx.update(invRef, {
          quantity: newInventoryQty,
          lastShiftId: shiftId,
          updatedAt: serverTimestamp()
        });
      } else {
        tx.set(invRef, {
          id: invId,
          companyId: wp.companyId,
          resourceType: wp.resourceType,
          quantity: newInventoryQty,
          lastShiftId: shiftId,
          updatedAt: serverTimestamp()
        });
      }

      const userUpdates = {
        energy: newEnergy,
        gold: newGold,
        xp: newXp,
        economic_score: newEconomicScore,
        shifts_worked_today: newShiftsToday,
        last_shift_utc_date: utcDate,
        last_shift_id: shiftId,
        last_shift_at: serverTimestamp(),
        updated_at: new Date().toISOString()
      };
      userUpdates[wp.skillKey] = newSkill;
      tx.update(userRef, userUpdates);

      return {
        shiftId,
        shiftSlot: slot,
        utcDate,
        workplaceId: wp.id,
        regionId: wp.regionId,
        resourceType: wp.resourceType,
        ...calc,
        companyBalanceAfter: newCompanyBalance,
        inventoryAfter: newInventoryQty,
        userAfter: {
          energy: newEnergy,
          gold: newGold,
          xp: newXp,
          economic_score: newEconomicScore,
          [wp.skillKey]: newSkill,
          shifts_worked_today: newShiftsToday,
          last_shift_utc_date: utcDate,
          last_shift_id: shiftId
        }
      };
    });

    return result;
  } catch (err) {
    // Re-throw clean user-facing validation errors without swallowing them
    if (err instanceof Error && !err.message.toLowerCase().includes("permission")) {
      if (txDebug) err.txDebug = txDebug;
      throw err;
    }
    try {
      handleFirestoreError(auth, err, OperationType.WRITE, "workShifts/transaction");
    } catch (wrapped) {
      if (wrapped instanceof Error && txDebug) {
        wrapped.txDebug = txDebug;
      }
      throw wrapped;
    }
  }
}
