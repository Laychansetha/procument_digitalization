import { NextResponse } from 'next/server';
import { db } from '@/lib/db';
import { getResolvedUser, getSessionOrHeaderUser } from '@/lib/sync-auth';
import { getAllowedVillagesForSession } from '@/lib/province-guard';
import { processAndSaveImage } from '@/lib/image-upload-server';
import { generateTransportId, validatePlateNumber } from '@/lib/transport-id';
import { getWarehouseId } from '@/lib/warehouse-config';
import { logAudit } from '@/lib/audit';
import { rejectIfObserver } from '@/lib/observer-guard';

export async function GET(request: Request) {
  try {
    const authUser = await getSessionOrHeaderUser(request);
    const allowedVillages = await getAllowedVillagesForSession(authUser);

    const whereClause = allowedVillages !== null
      ? {
        OR: [
          { lots: { some: { village: { in: allowedVillages } } } },
          { purchases: { some: { village: { in: allowedVillages } } } },
        ],
      }
      : {};

    const transports = await db.transportRecord.findMany({
      where: whereClause,
      include: {
        purchases: {
          include: {
            items: true,
          },
        },
        lots: true,
        intake: true,
        user: {
          select: { assignedProvinces: true },
        },
      },
      orderBy: {
        createdAt: 'desc',
      },
    });

    return NextResponse.json(transports);
  } catch (error) {
    console.error('Error fetching transport records:', error);
    return NextResponse.json({ error: 'Failed to fetch transport records.' }, { status: 500 });
  }
}

export async function POST(request: Request) {
  try {
    const authUser = await getSessionOrHeaderUser(request);
    const { userId, userName, userRole } = await getResolvedUser(request);
    const observerBlock = rejectIfObserver(authUser?.role ?? userRole);
    if (observerBlock) return observerBlock;

    const body = await request.json();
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
      selectedPurchaseIds, // Array of purchase IDs assigned to this truck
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

    if (!selectedPurchaseIds || !Array.isArray(selectedPurchaseIds) || selectedPurchaseIds.length === 0) {
      return NextResponse.json({ error: 'Please select at least one purchase record to assign to this truck.' }, { status: 400 });
    }

    // Find purchase records by exact ID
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

    const savedTruckPhoto = await processAndSaveImage(truckPhotoUrl, 'truck_loading');
    const savedDriverSig = await processAndSaveImage(driverSignature, 'sig_driver');

    // Generate Transport ID combining truck plate number and dispatch date in DDMMYY format
    // Example: Truck plate: 3A-8899, Dispatch date: 26 October 2026 -> 3A-8899_261026
    const baseId = generateTransportId(cleanPlateNumber, body.date || new Date());
    let transportId = baseId;
    let counter = 2;
    while (await db.transportRecord.findUnique({ where: { id: transportId } })) {
      transportId = `${baseId}_${counter}`;
      counter++;
    }

    // Create Transport Record
    const transport = await db.transportRecord.create({
      data: {
        id: transportId,
        driverName: driverName.trim(),
        plateNumber: cleanPlateNumber,
        mobileNumber: mobileNumber || null,
        truckCleaned: truckCleaned ?? true,
        truckPhotoUrl: savedTruckPhoto || truckPhotoUrl || null,
        driverSignature: savedDriverSig || driverSignature || null,
        loadingLocation: loadingLocation || 'Chhaeb Buying Station',
        destinationWarehouse: getWarehouseId(destinationWarehouse),
        notes: notes || null,
        totalSacks,
        totalFieldWeight,
        fieldStaffName: fieldStaffName?.trim() || userName || 'Field Inspector',
        fieldStaffDate: new Date().toISOString().split('T')[0],
        fieldStaffTime: new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }),
        status: 'EN_ROUTE',
        createdBy: userId,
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
    });

    // Link assigned purchases and mark as IN_TRANSIT
    const assignedIds = purchasesToAssign.map((p) => p.id);
    await db.purchaseRecord.updateMany({
      where: {
        id: { in: assignedIds },
      },
      data: {
        transportRecordId: transport.id,
        status: 'IN_TRANSIT',
      },
    });

    // Audit Log
    await logAudit({
      userId,
      userEmail: authUser?.email,
      userName,
      userRole,
      action: 'CREATE',
      entityType: 'TransportRecord',
      entityId: transport.id,
      details: {
        driverName,
        plateNumber,
        totalSacks,
        totalFieldWeight,
        purchaseCount: purchasesToAssign.length,
      },
    });

    return NextResponse.json(transport, { status: 201 });
  } catch (error) {
    console.error('Error creating transport record:', error);
    return NextResponse.json({ error: 'Failed to create transport record.' }, { status: 500 });
  }
}
