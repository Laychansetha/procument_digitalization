import { NextResponse } from 'next/server';
import { getServerSession } from 'next-auth';
import { authOptions } from '@/lib/auth';
import { db } from '@/lib/db';
import { isVillageAuthorized } from '@/lib/province-guard';
import { processAndSaveImage } from '@/lib/image-upload-server';
import { logAudit } from '@/lib/audit';
import { rejectIfObserver } from '@/lib/observer-guard';

export async function PUT(
  request: Request,
  { params }: { params: Promise<{ id: string }> }
) {
  try {
    const session = await getServerSession(authOptions);
    const userId = (session?.user as { id?: string })?.id;
    const userRole = (session?.user as { role?: string })?.role;

    if (!session || !userId) {
      return NextResponse.json({ error: 'Unauthorized.' }, { status: 401 });
    }
    const observerBlock = rejectIfObserver(userRole);
    if (observerBlock) return observerBlock;

    const { id } = await params;
    const body = await request.json();

    const existing = await db.farmerProfile.findUnique({
      where: { id },
    });

    if (!existing) {
      return NextResponse.json({ error: 'Farmer profile not found.' }, { status: 404 });
    }

    if (session.user && !(await isVillageAuthorized(existing.village, session.user as any))) {
      return NextResponse.json({ error: `Unauthorized. Record belongs to village '${existing.village}' which is outside your assigned province.` }, { status: 403 });
    }

    if (body.village && session.user && !(await isVillageAuthorized(body.village, session.user as any))) {
      return NextResponse.json({ error: `Unauthorized. Target village '${body.village}' is outside your assigned province.` }, { status: 403 });
    }

    const savedDocUrl =
      body.bankDocumentUrl !== undefined
        ? (await processAndSaveImage(body.bankDocumentUrl, 'doc')) || body.bankDocumentUrl
        : existing.bankDocumentUrl;

    const effectivePaymentMethod = body.paymentMethod !== undefined ? body.paymentMethod : existing.paymentMethod;
    let validatedAccountNumber = existing.accountNumber;
    if (effectivePaymentMethod === 'Bank Transfer') {
      const candidate =
        body.accountNumber !== undefined ? String(body.accountNumber ?? '').trim() : String(existing.accountNumber ?? '').trim();
      if (!candidate || candidate === '—') {
        return NextResponse.json(
          { error: 'Bank Account Number is required for Bank Transfer.' },
          { status: 400 }
        );
      }
      if (!/^[0-9]+$/.test(candidate)) {
        return NextResponse.json(
          { error: 'Bank Account Number must contain numbers only (0-9) without spaces, hyphens, or special characters.' },
          { status: 400 }
        );
      }
      validatedAccountNumber = candidate;
    } else {
      validatedAccountNumber = '—';
    }

    const updated = await db.farmerProfile.update({
      where: { id },
      data: {
        familyCode: body.familyCode !== undefined ? String(body.familyCode).toUpperCase().trim() : existing.familyCode,
        farmerName: body.farmerName !== undefined ? String(body.farmerName).trim() : existing.farmerName,
        accountHolder: body.accountHolder !== undefined ? body.accountHolder : existing.accountHolder,
        relationship: body.relationship !== undefined ? body.relationship : existing.relationship,
        paymentMethod: effectivePaymentMethod,
        bankName: body.bankName !== undefined ? body.bankName : existing.bankName,
        accountNumber: validatedAccountNumber,
        bankDocumentUrl: savedDocUrl,
        village: body.village !== undefined ? body.village : existing.village,
        phone: body.phone !== undefined ? body.phone : existing.phone,
        notes: body.notes !== undefined ? body.notes : existing.notes,
        ...(userId ? { createdBy: userId } : {}),
      },
      include: {
        user: {
          select: { id: true, name: true, email: true },
        },
      },
    });

    // Create Audit Log
    await logAudit({
      userId,
      userEmail: session.user?.email,
      userName: session.user?.name || 'User',
      userRole: (userRole as any) || 'FIELD',
      action: 'UPDATE',
      entityType: 'FarmerProfile',
      entityId: id,
      details: {
        familyCode: updated.familyCode,
        farmerName: updated.farmerName,
        bankName: updated.bankName,
        accountNumber: updated.accountNumber,
        accountHolder: updated.accountHolder,
        relationship: updated.relationship,
      },
    });

    return NextResponse.json(updated);
  } catch (error: any) {
    if (error?.code === 'P2002') {
      return NextResponse.json(
        { error: 'A Farmer Profile with this Family Code and Village already exists.' },
        { status: 409 }
      );
    }
    console.error('Error updating farmer profile:', error);
    return NextResponse.json({ error: 'Failed to update farmer profile.' }, { status: 500 });
  }
}

export async function DELETE(
  request: Request,
  { params }: { params: Promise<{ id: string }> }
) {
  try {
    const session = await getServerSession(authOptions);
    const userId = (session?.user as { id?: string })?.id;
    const userRole = (session?.user as { role?: string })?.role;

    if (!session || !userId) {
      return NextResponse.json({ error: 'Unauthorized.' }, { status: 401 });
    }
    const observerBlock = rejectIfObserver(userRole);
    if (observerBlock) return observerBlock;

    const { id } = await params;

    const existing = await db.farmerProfile.findUnique({
      where: { id },
    });

    if (!existing) {
      return NextResponse.json({ error: 'Farmer profile not found.' }, { status: 404 });
    }

    // Check village authorization for Field Staff / Province bounds
    if (session.user && !(await isVillageAuthorized(existing.village, session.user as any))) {
      return NextResponse.json(
        { error: `Unauthorized. Record belongs to village '${existing.village}' which is outside your assigned province.` },
        { status: 403 }
      );
    }

    await db.farmerProfile.delete({
      where: { id },
    });

    // Audit Log
    await logAudit({
      userId,
      userEmail: session.user?.email,
      userName: session.user?.name || 'Field Staff',
      userRole: ((session.user as { role?: string })?.role as any) || 'FIELD',
      action: 'DELETE',
      entityType: 'FarmerProfile',
      entityId: id,
      details: {
        familyCode: existing.familyCode,
        farmerName: existing.farmerName,
        bankName: existing.bankName,
        accountNumber: existing.accountNumber,
      },
    });

    return NextResponse.json({ success: true });
  } catch (error) {
    console.error('Error deleting farmer profile:', error);
    return NextResponse.json({ error: 'Failed to delete farmer profile.' }, { status: 500 });
  }
}
