'use client';

import { useEffect, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import { Printer, X, ShieldCheck, FileStack, PenLine } from 'lucide-react';
import { formatImageSrc } from '@/lib/image-utils';
import { getReportTranslation } from '@/lib/report-translations';
import { formatPurchaseId } from '@/lib/purchase-id';
import { formatTransportId } from '@/lib/transport-id';
import { formatDateTimeDDMMYYYY } from '@/lib/date-format';
import { doesFarmerProfileMatch, findFarmerProfileByCompositeKey } from '@/lib/farmer-profile-match';

interface PrintTruckInvoicesModalProps {
  isOpen: boolean;
  onClose: () => void;
  truckData: any;
  farmerProfiles?: any[];
  lang?: 'en' | 'km';
}

export default function PrintTruckInvoicesModal({
  isOpen,
  onClose,
  truckData,
  farmerProfiles = [],
  lang = 'en',
}: PrintTruckInvoicesModalProps) {
  // Blank lines by default for physical wet-ink signing
  const [includeDigitalSignatures, setIncludeDigitalSignatures] = useState(false);
  const [isPreparingPrint, setIsPreparingPrint] = useState(false);
  const originalTitleRef = useRef<string | null>(null);

  useEffect(() => {
    if (!isOpen) return;

    document.body.classList.add('batch-print-open');

    const handleAfterPrint = () => {
      if (originalTitleRef.current !== null) {
        document.title = originalTitleRef.current;
        originalTitleRef.current = null;
      }
    };

    window.addEventListener('afterprint', handleAfterPrint);
    return () => {
      document.body.classList.remove('batch-print-open');
      window.removeEventListener('afterprint', handleAfterPrint);
      if (originalTitleRef.current !== null) {
        document.title = originalTitleRef.current;
        originalTitleRef.current = null;
      }
    };
  }, [isOpen]);

  if (!isOpen || !truckData) return null;

  const t = getReportTranslation(lang);
  const transport = truckData.transport || {};
  const purchases: any[] = truckData.purchases || [];
  const transportIdFormatted = formatTransportId(transport);

  const signedInvoicesCount = purchases.filter((p) =>
    Boolean(formatImageSrc(p.signatureFarmer) || formatImageSrc(p.signatureStaff))
  ).length;

  const preloadImage = (src: string) =>
    new Promise<void>((resolve) => {
      const img = new Image();
      const done = () => resolve();
      const timer = setTimeout(done, 4000);
      img.onload = () => {
        clearTimeout(timer);
        if (typeof img.decode === 'function') {
          img.decode().then(done).catch(done);
        } else {
          done();
        }
      };
      img.onerror = () => {
        clearTimeout(timer);
        done();
      };
      img.src = src;
    });

  const handlePrintAll = async () => {
    if (purchases.length === 0 || isPreparingPrint) return;

    if (includeDigitalSignatures) {
      const sigUrls = Array.from(
        new Set(
          purchases.flatMap((p) => [
            formatImageSrc(p.signatureFarmer),
            formatImageSrc(p.signatureStaff),
          ]).filter(Boolean)
        )
      );
      if (sigUrls.length > 0) {
        setIsPreparingPrint(true);
        try {
          await Promise.all(sigUrls.map((url) => preloadImage(url)));
          await new Promise<void>((resolve) => requestAnimationFrame(() => resolve()));
        } finally {
          setIsPreparingPrint(false);
        }
      }
    }

    const safeTrId = transportIdFormatted.replace(/[^a-zA-Z0-9-]/g, '_');
    const dateStr = new Date().toISOString().split('T')[0];

    if (originalTitleRef.current === null) {
      originalTitleRef.current = document.title;
    }
    document.title = `${safeTrId}_All_Invoices_${dateStr}`;

    window.print();
  };

  const renderInvoiceBody = (purchase: any, index: number, totalCount: number, isPrintVariant: boolean) => {
    const item = purchase.items?.[0] || {};
    const sacksCount = item.sacks || 0;
    const receiptId = formatPurchaseId(purchase);
    const totalWeight = Number(purchase.totalWeight || 0);
    const totalPayment = Number(purchase.totalPayment || 0);
    const seedDeduction = Number(purchase.seedDeduction || 0);
    const netPayment = Number(purchase.netPayment || 0);
    const unitPrice = Number(item.finalPrice || item.standardPrice || 0);
    const farmerSigSrc = includeDigitalSignatures ? formatImageSrc(purchase.signatureFarmer) : '';
    const staffSigSrc = includeDigitalSignatures ? formatImageSrc(purchase.signatureStaff) : '';

    const matchedProfile = doesFarmerProfileMatch(purchase.farmerProfile, purchase.familyCode, purchase.village)
      ? purchase.farmerProfile
      : findFarmerProfileByCompositeKey(farmerProfiles, purchase.familyCode, purchase.village);

    const isCashProfile = matchedProfile?.paymentMethod === 'Cash';
    const bankNameDisplay = matchedProfile
      ? isCashProfile
        ? 'Cash'
        : matchedProfile.bankName || 'N/A'
      : 'N/A';
    const accountHolderDisplay = matchedProfile
      ? matchedProfile.accountHolder || matchedProfile.farmerName || purchase.farmerName || 'N/A'
      : 'N/A';
    const rawAccountNumber = String(matchedProfile?.accountNumber ?? '').trim();
    const accountNumberDisplay = matchedProfile
      ? isCashProfile
        ? 'Cash'
        : rawAccountNumber && rawAccountNumber !== '—' && rawAccountNumber !== '-'
          ? rawAccountNumber
          : 'N/A'
      : 'N/A';

    if (isPrintVariant) {
      return (
        <div key={purchase.id || index} className="official-print-page font-sans text-slate-900 bg-white">
          {/* Header: Farmer Information */}
          <div className="text-center border-b-2 border-slate-900 pb-3 mb-4 space-y-1">
            <p className="text-base font-black tracking-wide text-slate-900">
              <span className="text-slate-700 font-bold">{t.familyCode}</span>{' '}
              <span className="text-emerald-800">{purchase.familyCode}</span>
            </p>
            <p className="text-sm font-bold text-slate-900">
              <span className="text-slate-700">{t.farmerName}</span> {purchase.farmerName}
            </p>
            <p className="text-xs text-slate-800">
              <span className="text-slate-700 font-bold">{t.village}</span> {purchase.village}
            </p>
          </div>

          {/* Two-Column Billing & Invoice Information */}
          <div className="grid grid-cols-12 gap-6 p-3.5 bg-slate-50 border border-slate-300 rounded-lg mb-4 text-xs items-start">
            <div className="col-span-7 space-y-1 leading-relaxed">
              <p>
                <strong className="text-slate-700">Bill To:</strong>{' '}
                <span className="font-bold text-slate-900">IBIS RICE CONSERVATION CO., LTD</span>
              </p>
              <p>
                <strong className="text-slate-700">Address:</strong>{' '}
                <span className="text-slate-800">
                  No.361, Street Tumnub 7 Makara, Serey Deydos Village, Sangkat Prey Veng, Khan Dangkor, Phnom Penh
                </span>
              </p>
              <p>
                <strong className="text-slate-700">VAT TIN:</strong>{' '}
                <span className="font-mono font-semibold text-slate-900">K006-901800972</span>
              </p>
            </div>
            <div className="col-span-5 space-y-1 leading-relaxed">
              <p>
                <strong className="text-slate-700">Invoice No:</strong>{' '}
                <span className="font-mono font-bold text-slate-900">{receiptId}</span>
              </p>
              <p>
                <strong className="text-slate-700">Invoice Date &amp; Time:</strong>{' '}
                <span className="text-slate-800">{formatDateTimeDDMMYYYY(purchase.createdAt || purchase.date)}</span>
              </p>
              <p>
                <strong className="text-slate-700">Purchase Staff:</strong>{' '}
                <span className="text-slate-800">{purchase.purchasingStaffName || 'Field Inspector'}</span>
              </p>
            </div>
          </div>

          {/* Items Table */}
          <table className="w-full text-left text-xs border-collapse border border-slate-300 mb-4">
            <thead className="bg-slate-100 font-bold text-slate-800 uppercase border-b border-slate-300">
              <tr>
                <th className="p-2.5 border-r border-slate-300">{t.varietyGrade}</th>
                <th className="p-2.5 text-center border-r border-slate-300">{t.sacks}</th>
                <th className="p-2.5 text-right border-r border-slate-300">{t.weightKg}</th>
                <th className="p-2.5 text-right border-r border-slate-300">{t.unitPriceKhr}</th>
                <th className="p-2.5 text-right">{t.grossTotalKhr}</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-200">
              <tr>
                <td className="p-2.5 font-bold border-r border-slate-200">
                  Organic {item.variety || 'Red Jasmine'} ({item.grade || 'A1'})
                </td>
                <td className="p-2.5 text-center font-bold border-r border-slate-200">{sacksCount}</td>
                <td className="p-2.5 text-right font-mono font-bold border-r border-slate-200">
                  {Math.round(totalWeight).toLocaleString()} kg
                </td>
                <td className="p-2.5 text-right font-mono border-r border-slate-200">
                  {unitPrice.toLocaleString()}
                </td>
                <td className="p-2.5 text-right font-mono font-bold text-slate-900">
                  {totalPayment.toLocaleString()} KHR
                </td>
              </tr>
            </tbody>
          </table>

          {/* Financial Summary */}
          <div className="max-w-xs ml-auto space-y-1 text-xs mb-4">
            <div className="flex justify-between py-1 border-b border-slate-200">
              <span className="text-slate-700">{t.grossPaddyValue}</span>
              <span className="font-mono font-bold text-slate-900">{totalPayment.toLocaleString()} KHR</span>
            </div>
            <div className="flex justify-between py-1 border-b border-slate-200 text-red-700">
              <span>{t.seedDeduction}</span>
              <span className="font-mono font-bold">-{seedDeduction.toLocaleString()} KHR</span>
            </div>
            <div className="flex justify-between py-2 border-t-2 border-slate-900 font-extrabold text-sm text-slate-900">
              <span>{t.netPaymentToFarmer}</span>
              <span className="font-mono">{netPayment.toLocaleString()} KHR</span>
            </div>
          </div>

          {/* Payment Bank Details */}
          <div className="bg-slate-50 border border-slate-300 rounded-lg px-3.5 py-2.5 mb-4 text-xs avoid-break">
            <p className="text-[10px] font-extrabold uppercase tracking-wider text-slate-600 mb-1.5">
              Payment Bank Details
            </p>
            <div className="grid grid-cols-3 gap-4">
              <div>
                <span className="text-[10px] text-slate-600 block">Bank Name</span>
                <span className="font-bold text-slate-900">{bankNameDisplay}</span>
              </div>
              <div>
                <span className="text-[10px] text-slate-600 block">Account Holder Name</span>
                <span className="font-bold text-slate-900">{accountHolderDisplay}</span>
              </div>
              <div>
                <span className="text-[10px] text-slate-600 block">Bank Account Number</span>
                <span className="font-mono font-bold text-slate-900">{accountNumberDisplay}</span>
              </div>
            </div>
          </div>

          {/* Organic Certification Declaration */}
          <div className="flex items-center justify-center gap-2 bg-emerald-50 border border-emerald-300 rounded-lg px-3 py-2 mb-5 text-[11px] text-slate-900">
            <ShieldCheck className="w-4 h-4 text-emerald-800 shrink-0" />
            <p className="font-bold text-slate-900">EU &amp; NOP Organic Certification Status: 100% Certified Organic Paddy</p>
          </div>

          {/* Dual Signatures */}
          <div className="grid grid-cols-2 gap-8 pt-6 border-t-2 border-slate-300 text-center avoid-break">
            <div className="flex flex-col items-center">
              <p className="font-bold text-slate-800 text-xs mb-2">{t.farmerSignature}</p>
              <div className="w-full h-20 flex items-end justify-center">
                {farmerSigSrc ? (
                  <img
                    src={farmerSigSrc}
                    alt="Farmer Signature"
                    loading="eager"
                    decoding="sync"
                    className="h-full object-contain mx-auto"
                  />
                ) : null}
              </div>
              <div className="w-full border-b border-slate-400 my-1" />
              <p className="text-[11px] text-slate-700 font-bold">{purchase.farmerName}</p>
              <p className="text-[10px] text-slate-500 italic">Signature &amp; Date</p>
            </div>

            <div className="flex flex-col items-center">
              <p className="font-bold text-slate-800 text-xs mb-2">{t.staffSignature}</p>
              <div className="w-full h-20 flex items-end justify-center">
                {staffSigSrc ? (
                  <img
                    src={staffSigSrc}
                    alt="Staff Signature"
                    loading="eager"
                    decoding="sync"
                    className="h-full object-contain mx-auto"
                  />
                ) : null}
              </div>
              <div className="w-full border-b border-slate-400 my-1" />
              <p className="text-[11px] text-slate-700 font-bold">{purchase.purchasingStaffName || 'Field Inspector'}</p>
              <p className="text-[10px] text-slate-500 italic">Signature &amp; Date</p>
            </div>
          </div>

          {/* Subtle Truck Reference Footer */}
          <div className="mt-6 pt-2 border-t border-slate-200 flex items-center justify-between text-[10px] text-slate-500 font-mono">
            <span>
              Transport ID: {transportIdFormatted}
              {transport.plateNumber ? ` · Plate: ${transport.plateNumber}` : ''}
            </span>
            <span>
              Invoice {index + 1} of {totalCount}
            </span>
          </div>
        </div>
      );
    }

    // On-screen preview card (1:1 match with PrintReceiptModal preview)
    return (
      <div
        key={purchase.id || index}
        className="bg-white text-slate-900 rounded-xl border border-slate-300 shadow-sm p-6 space-y-4 text-xs font-sans"
      >
        {/* Header: Farmer Information */}
        <div className="text-center border-b border-slate-300 pb-3 space-y-1">
          <p className="text-sm font-black text-slate-900 tracking-wide">
            <span className="text-slate-600 font-bold">{t.familyCode}</span>{' '}
            <span className="text-emerald-700">{purchase.familyCode}</span>
          </p>
          <p className="text-xs font-bold text-slate-900">
            <span className="text-slate-600">{t.farmerName}</span> {purchase.farmerName}
          </p>
          <p className="text-xs text-slate-800">
            <span className="text-slate-600 font-bold">{t.village}</span> {purchase.village}
          </p>
        </div>

        {/* Two-Column Billing & Invoice Information */}
        <div className="grid grid-cols-12 gap-5 bg-slate-50 p-3.5 rounded-xl border border-slate-200 text-xs items-start">
          <div className="col-span-7 space-y-1 leading-relaxed">
            <p>
              <strong className="text-slate-600">Bill To:</strong>{' '}
              <span className="font-bold text-slate-900">IBIS RICE CONSERVATION CO., LTD</span>
            </p>
            <p>
              <strong className="text-slate-600">Address:</strong>{' '}
              <span className="text-slate-800">
                No.361, Street Tumnub 7 Makara, Serey Deydos Village, Sangkat Prey Veng, Khan Dangkor, Phnom Penh
              </span>
            </p>
            <p>
              <strong className="text-slate-600">VAT TIN:</strong>{' '}
              <span className="font-mono font-semibold text-slate-900">K006-901800972</span>
            </p>
          </div>
          <div className="col-span-5 space-y-1 leading-relaxed">
            <p>
              <strong className="text-slate-600">Invoice No:</strong>{' '}
              <span className="font-mono font-bold text-slate-900">{receiptId}</span>
            </p>
            <p>
              <strong className="text-slate-600">Invoice Date &amp; Time:</strong>{' '}
              <span className="text-slate-800">{formatDateTimeDDMMYYYY(purchase.createdAt || purchase.date)}</span>
            </p>
            <p>
              <strong className="text-slate-600">Purchase Staff:</strong>{' '}
              <span className="text-slate-800">{purchase.purchasingStaffName || 'Field Inspector'}</span>
            </p>
          </div>
        </div>

        {/* Items Table */}
        <div className="border border-slate-300 rounded-xl overflow-hidden">
          <table className="w-full text-left text-xs border-collapse">
            <thead className="bg-slate-100 text-slate-700 font-bold uppercase border-b border-slate-300">
              <tr>
                <th className="p-2.5">{t.varietyGrade}</th>
                <th className="p-2.5 text-center">{t.sacks}</th>
                <th className="p-2.5 text-right">{t.weightKg}</th>
                <th className="p-2.5 text-right">{t.unitPriceKhr}</th>
                <th className="p-2.5 text-right">{t.grossTotalKhr}</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-200">
              <tr>
                <td className="p-2.5 font-bold">
                  <span className="inline-flex items-center gap-1.5">
                    <span>Organic {item.variety || 'Red Jasmine'} ({item.grade || 'A1'})</span>
                  </span>
                </td>
                <td className="p-2.5 text-center font-bold">{sacksCount}</td>
                <td className="p-2.5 text-right font-mono font-bold">
                  {Math.round(totalWeight).toLocaleString()} kg
                </td>
                <td className="p-2.5 text-right font-mono">{unitPrice.toLocaleString()}</td>
                <td className="p-2.5 text-right font-mono font-bold text-slate-900">
                  {totalPayment.toLocaleString()} KHR
                </td>
              </tr>
            </tbody>
          </table>
        </div>

        {/* Financial Summary */}
        <div className="space-y-1.5 max-w-sm ml-auto text-xs">
          <div className="flex justify-between py-0.5 border-b border-slate-200">
            <span className="text-slate-600">{t.grossPaddyValue}</span>
            <span className="font-mono font-bold text-slate-900">{totalPayment.toLocaleString()} KHR</span>
          </div>
          <div className="flex justify-between py-0.5 border-b border-slate-200 text-red-600">
            <span>{t.seedDeduction}</span>
            <span className="font-mono font-bold">-{seedDeduction.toLocaleString()} KHR</span>
          </div>
          <div className="flex justify-between py-1.5 border-t-2 border-slate-900 font-extrabold text-sm text-emerald-800">
            <span>{t.netPaymentToFarmer}</span>
            <span className="font-mono">{netPayment.toLocaleString()} KHR</span>
          </div>
        </div>

        {/* Payment Bank Details */}
        <div className="bg-slate-50 border border-slate-200 rounded-xl px-3.5 py-2.5 text-xs">
          <p className="text-[10px] font-extrabold uppercase tracking-wider text-slate-500 mb-1.5">
            Payment Bank Details
          </p>
          <div className="grid grid-cols-3 gap-3">
            <div>
              <span className="text-[10px] text-slate-500 block">Bank Name</span>
              <span className="font-bold text-slate-900">{bankNameDisplay}</span>
            </div>
            <div>
              <span className="text-[10px] text-slate-500 block">Account Holder Name</span>
              <span className="font-bold text-slate-900">{accountHolderDisplay}</span>
            </div>
            <div>
              <span className="text-[10px] text-slate-500 block">Bank Account Number</span>
              <span className="font-mono font-bold text-slate-900">{accountNumberDisplay}</span>
            </div>
          </div>
        </div>

        {/* Organic Certification Declaration */}
        <div className="flex items-center justify-center gap-2 bg-emerald-50/70 border border-emerald-200 rounded-lg px-3 py-2 text-[11px] text-emerald-950">
          <ShieldCheck className="w-4 h-4 text-emerald-700 shrink-0" />
          <p className="font-bold text-emerald-900">EU &amp; NOP Organic Certification Status: 100% Certified Organic Paddy</p>
        </div>

        {/* Dual Signatures Block */}
        <div className="grid grid-cols-2 gap-8 pt-4 border-t border-slate-300 text-center">
          <div className="flex flex-col items-center">
            <p className="font-bold text-slate-800 text-xs mb-2">{t.farmerSignature}</p>
            <div className="w-full h-20 flex items-end justify-center">
              {farmerSigSrc ? (
                <img src={farmerSigSrc} alt="Farmer Signature" className="h-full object-contain mx-auto" />
              ) : null}
            </div>
            <div className="w-full border-b border-slate-400 my-1" />
            <p className="text-[11px] text-slate-700 font-bold">{purchase.farmerName}</p>
            <p className="text-[10px] text-slate-400 italic">Signature &amp; Date</p>
          </div>

          <div className="flex flex-col items-center">
            <p className="font-bold text-slate-800 text-xs mb-2">{t.staffSignature}</p>
            <div className="w-full h-20 flex items-end justify-center">
              {staffSigSrc ? (
                <img src={staffSigSrc} alt="Staff Signature" className="h-full object-contain mx-auto" />
              ) : null}
            </div>
            <div className="w-full border-b border-slate-400 my-1" />
            <p className="text-[11px] text-slate-700 font-bold">{purchase.purchasingStaffName || 'Field Inspector'}</p>
            <p className="text-[10px] text-slate-400 italic">Signature &amp; Date</p>
          </div>
        </div>

        {/* Subtle Truck Reference Footer */}
        <div className="pt-2 border-t border-slate-200 flex items-center justify-between text-[10px] text-slate-500 font-mono">
          <span>
            Transport ID: {transportIdFormatted}
            {transport.plateNumber ? ` · Plate: ${transport.plateNumber}` : ''}
          </span>
          <span>
            Invoice {index + 1} of {totalCount}
          </span>
        </div>
      </div>
    );
  };

  const printPortal =
    typeof document !== 'undefined'
      ? createPortal(
          <div className="official-print-document official-print-batch hidden print:block w-full bg-white text-slate-900">
            {purchases.map((purchase, idx) => renderInvoiceBody(purchase, idx, purchases.length, true))}
          </div>,
          document.body
        )
      : null;

  return (
    <>
      {/* 1. ON-SCREEN BATCH PREVIEW MODAL (Hidden during printing) */}
      <div className="fixed inset-0 bg-black/80 backdrop-blur-sm z-[60] flex items-center justify-center p-4 print:hidden">
        <div className="bg-slate-100 text-slate-900 rounded-2xl w-full max-w-3xl shadow-2xl overflow-hidden flex flex-col max-h-[92vh]">
          {/* Top Control Bar */}
          <div className="p-4 bg-white border-b border-slate-200 flex flex-wrap items-center justify-between gap-3">
            <div className="flex items-center gap-2.5">
              <div className="w-9 h-9 bg-emerald-100 border border-emerald-200 rounded-xl flex items-center justify-center text-emerald-700">
                <FileStack className="w-4 h-4" />
              </div>
              <div>
                <h3 className="font-extrabold text-sm text-slate-900 flex items-center gap-2 flex-wrap">
                  <span>All Truck Purchase Invoices</span>
                  <span className="bg-sky-100 text-sky-800 text-[10px] font-mono font-bold px-2 py-0.5 rounded-full border border-sky-200">
                    {transportIdFormatted}
                  </span>
                  <span className="bg-emerald-100 text-emerald-800 text-[10px] font-bold px-2 py-0.5 rounded-full border border-emerald-200">
                    {purchases.length} {purchases.length === 1 ? 'Invoice' : 'Invoices'}
                  </span>
                </h3>
                <p className="text-[11px] text-slate-500">
                  1 invoice per A4 page · Use Save as PDF
                </p>
              </div>
            </div>

            <div className="flex items-center gap-2 flex-wrap">
              <label
                className={`inline-flex items-center gap-1.5 px-3 py-1.5 rounded-xl border text-[11px] font-bold cursor-pointer select-none transition-colors ${
                  includeDigitalSignatures
                    ? 'bg-sky-50 border-sky-300 text-sky-900'
                    : 'bg-slate-50 border-slate-300 text-slate-700 hover:bg-slate-100'
                }`}
              >
                <input
                  type="checkbox"
                  checked={includeDigitalSignatures}
                  onChange={(e) => setIncludeDigitalSignatures(e.target.checked)}
                  className="accent-emerald-600 rounded"
                />
                <PenLine className="w-3.5 h-3.5" />
                <span>Include Digital Signatures</span>
                <span className="text-[10px] font-mono text-slate-500">
                  ({signedInvoicesCount}/{purchases.length} signed)
                </span>
              </label>

              <button
                onClick={handlePrintAll}
                disabled={purchases.length === 0 || isPreparingPrint}
                className="bg-emerald-600 hover:bg-emerald-700 disabled:bg-slate-300 disabled:cursor-not-allowed text-white px-4 py-2 rounded-xl font-extrabold text-xs flex items-center gap-2 shadow-md transition-colors"
              >
                <Printer className="w-4 h-4" />
                <span>
                  {isPreparingPrint ? 'Preparing PDF...' : `Print / Save All (${purchases.length}) PDF`}
                </span>
              </button>

              <button
                onClick={onClose}
                className="p-1.5 text-slate-500 hover:text-slate-800 rounded-lg"
                title="Close"
              >
                <X className="w-5 h-5" />
              </button>
            </div>
          </div>

          {/* Scrollable Preview Stack */}
          <div className="p-5 overflow-y-auto space-y-5">
            {purchases.length === 0 ? (
              <div className="bg-white rounded-xl border border-slate-200 p-10 text-center text-slate-500 text-xs">
                No purchase invoices are linked to this truck.
              </div>
            ) : (
              purchases.map((purchase, idx) => (
                <div key={purchase.id || idx} className="space-y-1.5">
                  <div className="flex items-center justify-between px-1 text-[11px] font-bold text-slate-500">
                    <span>
                      Page {idx + 1} of {purchases.length} — {purchase.familyCode} ({purchase.farmerName})
                    </span>
                    <span className="font-mono text-slate-600">{formatPurchaseId(purchase)}</span>
                  </div>
                  {renderInvoiceBody(purchase, idx, purchases.length, false)}
                </div>
              ))
            )}
          </div>
        </div>
      </div>

      {/* 2. DEDICATED MULTI-PAGE OFFICIAL PRINT DOCUMENT (Rendered in document.body portal during window.print()) */}
      {printPortal}
    </>
  );
}
