-- Safe, idempotent production data repair migration:
-- Synchronizes any existing TransportRecord.id whose prefix no longer matches its edited plateNumber
-- (e.g. 3A-2727-PREY-VENG_071226 with plateNumber '3A-2727' -> 3A-2727_071226,
--       3A-5545-KP_071226       with plateNumber '3A-5545' -> 3A-5545_071226).
-- PostgreSQL ON UPDATE CASCADE on PurchaseRecord.transportRecordId, TransportLot.transportId,
-- and WarehouseIntake.transportId automatically propagates the renamed ID without data loss.

DO $$
DECLARE
  rec RECORD;
  clean_plate TEXT;
  date_suffix TEXT;
  base_id TEXT;
  candidate_id TEXT;
  suffix_num INTEGER;
BEGIN
  -- 1. Normalize plateNumber whitespace & casing
  UPDATE "TransportRecord"
  SET "plateNumber" = regexp_replace(UPPER(TRIM("plateNumber")), '\s*-\s*', '-', 'g')
  WHERE "plateNumber" IS NOT NULL
    AND "plateNumber" <> regexp_replace(UPPER(TRIM("plateNumber")), '\s*-\s*', '-', 'g');

  -- 2. Re-align any TransportRecord.id that does not match its current plateNumber
  FOR rec IN
    SELECT "id", "plateNumber", "createdAt"
    FROM "TransportRecord"
    WHERE "id" LIKE '%\_%' ESCAPE '\'
      AND "id" NOT LIKE 'offline\_%' ESCAPE '\'
      AND "plateNumber" IS NOT NULL
      AND TRIM("plateNumber") <> ''
    ORDER BY "createdAt" ASC, "id" ASC
  LOOP
    clean_plate := regexp_replace(
      regexp_replace(UPPER(TRIM(rec."plateNumber")), '\s*-\s*', '-', 'g'),
      '\s+',
      '-',
      'g'
    );

    -- Preserve the existing 6-digit DDMMYY dispatch date suffix from TransportRecord.id
    date_suffix := (regexp_match(rec."id", '_([0-9]{6})(?:_[0-9]+)?$'))[1];
    IF date_suffix IS NULL THEN
      date_suffix := to_char(rec."createdAt" AT TIME ZONE 'Asia/Phnom_Penh', 'DDMMYY');
    END IF;

    base_id := clean_plate || '_' || date_suffix;

    -- Skip records whose ID already matches plateNumber + date suffix (with optional _2, _3 counter)
    IF rec."id" = base_id
       OR (
         LEFT(rec."id", LENGTH(base_id) + 1) = base_id || '_'
         AND SUBSTRING(rec."id" FROM LENGTH(base_id) + 2) ~ '^[0-9]+$'
       )
    THEN
      CONTINUE;
    END IF;

    -- Choose a guaranteed unique new ID
    candidate_id := base_id;
    suffix_num := 2;
    WHILE EXISTS (SELECT 1 FROM "TransportRecord" WHERE "id" = candidate_id) LOOP
      candidate_id := base_id || '_' || suffix_num::TEXT;
      suffix_num := suffix_num + 1;
    END LOOP;

    -- Atomically rename primary key (cascades to PurchaseRecord, TransportLot, WarehouseIntake)
    UPDATE "TransportRecord"
    SET "id" = candidate_id
    WHERE "id" = rec."id";

    -- Keep non-FK rejection logs attached to the renamed Transport ID
    UPDATE "RejectionLog"
    SET "entityId" = candidate_id
    WHERE "entityType" = 'TransportRecord'
      AND "entityId" = rec."id";
  END LOOP;
END $$;
