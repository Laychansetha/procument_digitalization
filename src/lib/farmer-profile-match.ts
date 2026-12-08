/**
 * Shared composite-key matching for FarmerPaymentProfile records.
 * Business invariant: Farmer identity is strictly (Village + Family Code).
 * Never fall back to matching Family Code alone across different villages,
 * which would pull another farmer's bank account and account holder name.
 */

export function normalizeFamilyCodeKey(code?: string | null): string {
  return String(code ?? '').trim().replace(/\s+/g, '').toUpperCase();
}

export function normalizeVillageKey(village?: string | null): string {
  return String(village ?? '')
    .trim()
    .replace(/[\u2018\u2019`]/g, "'")
    .replace(/\s+/g, ' ')
    .toLowerCase();
}

export function getFarmerCompositeKey(familyCode?: string | null, village?: string | null): string {
  return `${normalizeFamilyCodeKey(familyCode)}:::${normalizeVillageKey(village)}`;
}

export function doesFarmerProfileMatch(
  profile: { familyCode?: string | null; village?: string | null } | null | undefined,
  familyCode?: string | null,
  village?: string | null
): boolean {
  if (!profile) return false;
  const targetCode = normalizeFamilyCodeKey(familyCode);
  const targetVillage = normalizeVillageKey(village);
  if (!targetCode || !targetVillage) return false;

  return (
    normalizeFamilyCodeKey(profile.familyCode) === targetCode &&
    normalizeVillageKey(profile.village) === targetVillage
  );
}

export function findFarmerProfileByCompositeKey<
  T extends { familyCode?: string | null; village?: string | null }
>(profiles: T[], familyCode?: string | null, village?: string | null): T | null {
  const targetCode = normalizeFamilyCodeKey(familyCode);
  const targetVillage = normalizeVillageKey(village);
  if (!targetCode || !targetVillage) return null;

  return (
    profiles.find(
      (f) =>
        normalizeFamilyCodeKey(f.familyCode) === targetCode &&
        normalizeVillageKey(f.village) === targetVillage
    ) || null
  );
}
