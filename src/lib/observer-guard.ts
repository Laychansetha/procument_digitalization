import { NextResponse } from 'next/server';

export const OBSERVER_READ_ONLY_ERROR =
  'Access denied. Observer accounts are read-only and cannot create, edit, delete, or modify records or settings.';

export function isObserverRole(role?: string | null): boolean {
  return String(role || '').toUpperCase() === 'OBSERVER';
}

export function rejectIfObserver(role?: string | null): NextResponse | null {
  if (isObserverRole(role)) {
    return NextResponse.json({ error: OBSERVER_READ_ONLY_ERROR }, { status: 403 });
  }
  return null;
}
