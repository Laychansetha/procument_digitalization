import { NextResponse } from 'next/server';
import { getServerSession } from 'next-auth';
import { authOptions } from '@/lib/auth';
import { db } from '@/lib/db';
import { processAndSaveImage } from '@/lib/image-upload-server';
import { logAudit } from '@/lib/audit';
import { getWarehouseId } from '@/lib/warehouse-config';
import { getSessionOrHeaderUser } from '@/lib/sync-auth';
import { getRegeneratedTransportBaseId, validatePlateNumber } from '@/lib/transport-id';
import { rejectIfObserver } from '@/lib/observer-guard';

export async function PUT(
  request: Request,
  { params }: { params: Promise<{ id: string }> }
) {
  try {
    const authUser = await getSessionOrHeaderUser(request);
    const userId = authUser?.id;
    const userRole = authUser?.role;

    if (!authUser || !userId) {
      return NextResponse.json({ error: 'Unauthorized.' }, { status: 401 });
    }
    const observerBlock = rejectIfObserver(userRole);
    if (observerBlock) return observerBlock;

    const { id } = await params;
    const body = await request.json();

    const existing = await db.transportRecord.findUnique({
      where: { id },
      include: {
        intake: true,
        purchases: true,
      },
    });

    if (!existing) {
      return NextResponse.json({ error: 'Transport record not found.' }, { status: 404 });
    }

    // LOCKING RULE: Field Team can ONLY edit transport record if status is REJECTED or if EN_ROUTE before warehouse receiving
    if (existing.status !== 'REJECTED' && (existing.intake || existing.status !== 'EN_ROUTE')) {
      return NextResponse.json(
        { error: 'This transport record has already been received by the warehouse and can no longer be edited.' },
        { status: 400 }
      );
    }

    const {
      driverName,
      plateNumber,
      mobileNumber,
      loadingLocation,
      destinationWarehouse,
      notes,
      truckCleaned,
      truckPhotoUrl,
      driverSignature,
      selectedPurchaseIds,
      fieldStaffName,
    } = body;

    if (!driverName || !plateNumber) {
      return NextResponse.json({ error: 'Driver name and plate number are required.' }, { status: 400 });
    }

    const plateCheck = validatePlateNumber(plateNumber);
    if (!plateCheck.valid) {
      return NextResponse.json({ error: plateCheck.error }, { status: 400 });
    }
    const cleanPlateNumber = plateCheck.normalized;
    const cleanDriverName = String(driverName).trim();

    if (!selectedPurchaseIds || !Array.isArray(selectedPurchaseIds) || selectedPurchaseIds.length === 0) {
      return NextResponse.json({ error: 'Please select at least one purchase record to assign to this truck.' }, { status: 400 });
    }

    // Fetch details of selected purchase records
    const purchasesToAssign = await db.purchaseRecord.findMany({
      where: {
        id: { in: selectedPurchaseIds },
      },
      include: {
        items: true,
      },
    });

    if (purchasesToAssign.length === 0) {
      return NextResponse.json({ error: 'Selected purchase records were not found.' }, { status: 404 });
    }

    // Calculate totals
    const totalSacks = purchasesToAssign.reduce((sum, p) => sum + (p.items?.[0]?.sacks || 0), 0);
    const totalFieldWeight = purchasesToAssign.reduce((sum, p) => sum + p.totalWeight, 0);

    const savedTruckPhoto = truckPhotoUrl !== undefined ? await processAndSaveImage(truckPhotoUrl, 'truck_loading') : existing.truckPhotoUrl;
    const savedDriverSig = driverSignature !== undefined ? await processAndSaveImage(driverSignature, 'sig_driver') : existing.driverSignature;

    // Determine whether Transport ID must be regenerated to match the updated plate number
    const { baseId, needsRename } = getRegeneratedTransportBaseId(
      id,
      cleanPlateNumber,
      existing.createdAt || existing.date
    );

    const updated = await db.$transaction(async (tx) => {
      let targetId = id;
      if (needsRename) {
        let candidate = baseId;
        let counter = 2;
        while (candidate !== id && (await tx.transportRecord.findUnique({ where: { id: candidate } }))) {
          candidate = `${baseId}_${counter}`;
          counter++;
        }
        targetId = candidate;
      }

      // 1. Unlink purchases that were removed from this truck
      await tx.purchaseRecord.updateMany({
        where: {
          transportRecordId: id,
          id: { notIn: selectedPurchaseIds },
        },
        data: {
          transportRecordId: null,
          status: 'PENDING',
        },
      });

      // 2. Clear existing TransportLots before potential PK rename
      await tx.transportLot.deleteMany({
        where: { transportId: id },
      });

      // 3. Atomically rename TransportRecord.id when plate number changed
      // PostgreSQL ON UPDATE CASCADE automatically updates PurchaseRecord.transportRecordId,
      // TransportLot.transportId, and WarehouseIntake.transportId.
      if (targetId !== id) {
        await tx.$executeRaw`UPDATE "TransportRecord" SET "id" = ${targetId} WHERE "id" = ${id}`;

        // Keep non-FK rejection logs attached to the updated Transport ID
        await tx.rejectionLog.updateMany({
          where: {
            entityType: 'TransportRecord',
            entityId: id,
          },
          data: {
            entityId: targetId,
          },
        });
      }

      // 4. Link newly assigned purchases and mark as IN_TRANSIT
      await tx.purchaseRecord.updateMany({
        where: {
          id: { in: selectedPurchaseIds },
        },
        data: {
          transportRecordId: targetId,
          status: 'IN_TRANSIT',
        },
      });

      // 5. Update TransportRecord details and recreate TransportLots
      const updatedRecord = await tx.transportRecord.update({
        where: { id: targetId },
        data: {
          driverName: cleanDriverName,
          plateNumber: cleanPlateNumber,
          mobileNumber: mobileNumber !== undefined ? mobileNumber : existing.mobileNumber,
          fieldStaffName: fieldStaffName !== undefined ? fieldStaffName.trim() : existing.fieldStaffName,
          truckCleaned: truckCleaned !== undefined ? Boolean(truckCleaned) : existing.truckCleaned,
          truckPhotoUrl: savedTruckPhoto || truckPhotoUrl || existing.truckPhotoUrl,
          driverSignature: savedDriverSig || driverSignature || existing.driverSignature,
          loadingLocation: loadingLocation || existing.loadingLocation,
          destinationWarehouse: destinationWarehouse ? getWarehouseId(destinationWarehouse) : existing.destinationWarehouse,
          notes: notes !== undefined ? notes : existing.notes,
          totalSacks,
          totalFieldWeight,
          status: 'EN_ROUTE',
          lots: {
            create: purchasesToAssign.map((p) => ({
              variety: p.items?.[0]?.variety || 'Red Jasmine',
              familyCode: p.familyCode,
              farmerName: p.farmerName,
              village: p.village,
              sacks: p.items?.[0]?.sacks || 0,
              weight: p.totalWeight,
              purchaseRecordId: p.id,
            })),
          },
        },
        include: {
          purchases: {
            include: {
              items: true,
            },
          },
          lots: true,
          intake: true,
        },
      });

      // 6. If an existing WarehouseIntake existed, update it with new field weights and reset inventory status
      if (existing.intake) {
        const netWeight = existing.intake.warehouseNetWeight || 0;
        const diffKg = Number((netWeight - totalFieldWeight).toFixed(2));
        const diffPercent = totalFieldWeight > 0 ? Number(((diffKg / totalFieldWeight) * 100).toFixed(2)) : 0;

        await tx.warehouseIntake.update({
          where: { id: existing.intake.id },
          data: {
            status: 'RECEIVED',
            inventoryStatus: 'WAITING_FOR_INVENTORY',
            weightDiffKg: diffKg,
            weightDiffPercent: diffPercent,
          },
        });
      }

      // 7. Resolve any active rejection logs for this transport record or intake
      await tx.rejectionLog.updateMany({
        where: {
          OR: [
            { entityType: 'TransportRecord', entityId: targetId },
            ...(existing.intake ? [{ entityType: 'WarehouseIntake', entityId: existing.intake.id }] : []),
          ],
          status: 'REJECTED',
        },
        data: {
          status: 'RESOLVED',
          resolvedAt: new Date(),
          resolvedByName: authUser.name || authUser.email || 'Field Staff',
        },
      });

      return updatedRecord;
    });

    // Audit Log
    await logAudit({
      userId,
      userEmail: authUser.email,
      userName: authUser.name || 'Field Staff',
      userRole,
      action: 'UPDATE',
      entityType: 'TransportRecord',
      entityId: updated.id,
      details: {
        ...(updated.id !== id ? { previousTransportId: id, newTransportId: updated.id } : {}),
        previousPlateNumber: existing.plateNumber,
        driverName: cleanDriverName,
        plateNumber: cleanPlateNumber,
        totalSacks,
        totalFieldWeight,
        purchaseCount: purchasesToAssign.length,
      },
    });

    return NextResponse.json(updated);
  } catch (error) {
    console.error('Error updating transport record:', error);
    return NextResponse.json({ error: 'Failed to update transport record.' }, { status: 500 });
  }
}

export async function DELETE(
  request: Request,
  { params }: { params: Promise<{ id: string }> }
) {
  try {
    const session = await getServerSession(authOptions);
    const userRole = (session?.user as { role?: string })?.role;
    const userId = (session?.user as { id?: string })?.id;

    if (!session || !userId || userRole !== 'ADMIN') {
      return NextResponse.json(
        { error: 'Unauthorized. Admin role required to delete transport records.' },
        { status: 403 }
      );
    }

    const { id } = await params;

    const existing = await db.transportRecord.findUnique({
      where: { id },
      include: { purchases: true },
    });

    if (!existing) {
      return NextResponse.json({ error: 'Transport record not found.' }, { status: 404 });
    }

    // Unlink purchases back to unassigned PENDING status
    await db.purchaseRecord.updateMany({
      where: { transportRecordId: id },
      data: { transportRecordId: null, status: 'PENDING' },
    });

    // Delete transport record
    await db.transportRecord.delete({
      where: { id },
    });

    // Audit Log
    await logAudit({
      userId,
      userEmail: session.user?.email,
      userName: session.user?.name || 'Admin',
      userRole: 'ADMIN',
      action: 'DELETE',
      entityType: 'TransportRecord',
      entityId: id,
      details: {
        driverName: existing.driverName,
        plateNumber: existing.plateNumber,
        purchasesUnlinkedCount: existing.purchases.length,
      },
    });

    return NextResponse.json({ success: true });
  } catch (error) {
    console.error('Error deleting transport record:', error);
    return NextResponse.json({ error: 'Failed to delete transport record.' }, { status: 500 });
  }
}
