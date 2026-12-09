'use client';

import { Printer, X, ShieldCheck } from 'lucide-react';
import { getReportTranslation } from '@/lib/report-translations';
import { formatPurchaseId } from '@/lib/purchase-id';
import { formatDateTimeDDMMYYYY } from '@/lib/date-format';
import { doesFarmerProfileMatch } from '@/lib/farmer-profile-match';
import { resolveGooName, type VillageProvinceRef } from '@/lib/goo-config';
import PrintableSignature, { convertSignatureToDarkInk } from '@/components/PrintableSignature';

interface PrintReceiptModalProps {
  isOpen: boolean;
  onClose: () => void;
  purchase: any;
  farmerProfile?: any;
  villages?: VillageProvinceRef[];
  currentUserAssignedProvinces?: string | null;
  lang?: 'en' | 'km';
}

export default function PrintReceiptModal({
  isOpen,
  onClose,
  purchase,
  farmerProfile,
  villages = [],
  currentUserAssignedProvinces,
  lang = 'en',
}: PrintReceiptModalProps) {
  if (!isOpen || !purchase) return null;

  const t = getReportTranslation(lang);
  const item = purchase.items?.[0] || {};
  const sacksCount = item.sacks || 0;

  const matchedProfile = doesFarmerProfileMatch(purchase.farmerProfile, purchase.familyCode, purchase.village)
    ? purchase.farmerProfile
    : doesFarmerProfileMatch(farmerProfile, purchase.familyCode, purchase.village)
      ? farmerProfile
      : null;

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

  const handlePrint = async () => {
    await Promise.all([
      convertSignatureToDarkInk(purchase.signatureFarmer),
      convertSignatureToDarkInk(purchase.signatureStaff),
    ]);
    await new Promise<void>((resolve) => requestAnimationFrame(() => resolve()));
    window.print();
  };

  const receiptId = formatPurchaseId(purchase);
  const gooName = resolveGooName({
    villageNames: [purchase.village],
    villages,
    creatorAssignedProvinces: purchase.user?.assignedProvinces,
    currentUserAssignedProvinces,
  });

  return (
    <>
      {/* 1. ON-SCREEN MODAL PREVIEW (Hidden during printing) */}
      <div className="fixed inset-0 bg-black/80 backdrop-blur-sm z-50 flex items-center justify-center p-4 print:hidden">
        <div className="bg-white text-slate-900 rounded-2xl w-full max-w-2xl shadow-2xl overflow-hidden flex flex-col max-h-[90vh]">
          {/* Top Control Bar */}
          <div className="p-4 bg-slate-100 border-b border-slate-200 flex items-center justify-between">
            <h3 className="font-extrabold text-sm text-slate-800">Paddy Purchase Invoice</h3>
            <div className="flex items-center gap-2">
              <button
                onClick={handlePrint}
                className="bg-emerald-600 hover:bg-emerald-700 text-white px-4 py-2 rounded-xl font-extrabold text-xs flex items-center gap-2 shadow-md"
              >
                <Printer className="w-4 h-4" /> Print Invoice
              </button>
              <button onClick={onClose} className="p-1.5 text-slate-500 hover:text-slate-800 rounded-lg">
                <X className="w-5 h-5" />
              </button>
            </div>
          </div>

          {/* Screen Preview Content */}
          <div className="p-6 overflow-y-auto space-y-4 text-xs font-sans">
            {/* Header: Farmer Information */}
            <div className="text-center border-b border-slate-300 pb-3 space-y-1">
              {gooName && (
                <p className="text-[11px] font-normal text-slate-800 tracking-wide leading-tight">
                  {gooName}
                </p>
              )}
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
                  <span className="text-slate-800">{formatDateTimeDDMMYYYY(purchase.createdAt)}</span>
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
                    <td className="p-2.5 text-right font-mono font-bold">{Math.round(purchase.totalWeight).toLocaleString()} kg</td>
                    <td className="p-2.5 text-right font-mono">{(item.finalPrice || item.standardPrice || 0).toLocaleString()}</td>
                    <td className="p-2.5 text-right font-mono font-bold text-slate-900">
                      {purchase.totalPayment.toLocaleString()} KHR
                    </td>
                  </tr>
                </tbody>
              </table>
            </div>

            {/* Financial Summary */}
            <div className="space-y-1.5 max-w-sm ml-auto text-xs">
              <div className="flex justify-between py-0.5 border-b border-slate-200">
                <span className="text-slate-600">{t.grossPaddyValue}</span>
                <span className="font-mono font-bold text-slate-900">{purchase.totalPayment.toLocaleString()} KHR</span>
              </div>
              <div className="flex justify-between py-0.5 border-b border-slate-200 text-red-600">
                <span>{t.seedDeduction}</span>
                <span className="font-mono font-bold">-{purchase.seedDeduction.toLocaleString()} KHR</span>
              </div>
              <div className="flex justify-between py-1.5 border-t-2 border-slate-900 font-extrabold text-sm text-emerald-800">
                <span>{t.netPaymentToFarmer}</span>
                <span className="font-mono">{purchase.netPayment.toLocaleString()} KHR</span>
              </div>
            </div>

            {/* Compact Centered Bank Info */}
            <div className="bg-slate-50 border border-slate-200 rounded-lg px-3 py-1.5 text-[11px] text-center flex flex-wrap items-center justify-center gap-x-3 gap-y-0.5">
              <span>
                <span className="text-slate-500">Bank Name:</span>{' '}
                <strong className="text-slate-900">{bankNameDisplay}</strong>
              </span>
              <span className="text-slate-300">|</span>
              <span>
                <span className="text-slate-500">Account Holder:</span>{' '}
                <strong className="text-slate-900">{accountHolderDisplay}</strong>
              </span>
              <span className="text-slate-300">|</span>
              <span>
                <span className="text-slate-500">Bank Number:</span>{' '}
                <strong className="font-mono text-slate-900">{accountNumberDisplay}</strong>
              </span>
            </div>

            {/* Organic Certification Declaration */}
            <div className="flex items-center justify-center gap-2 bg-emerald-50/70 border border-emerald-200 rounded-lg px-3 py-2 text-[11px] text-emerald-950">
              <ShieldCheck className="w-4 h-4 text-emerald-700 shrink-0" />
              <p className="font-bold text-emerald-900">EU &amp; NOP Organic Certification Status: 100% Certified Organic Paddy</p>
            </div>

            {/* Dual Signatures Block */}
            <div className="grid grid-cols-2 gap-8 pt-4 border-t border-slate-300 text-center">
              <div className="flex flex-col items-center">
                <p className="font-bold text-slate-800 text-xs mb-1.5">{t.farmerSignature}</p>
                <div className="w-full h-[84px] py-1 flex items-center justify-center">
                  <PrintableSignature src={purchase.signatureFarmer} alt="Farmer Signature" />
                </div>
                <div className="w-full border-b border-slate-400 my-1" />
                <p className="text-[11px] text-slate-700 font-bold">{purchase.farmerName}</p>
                <p className="text-[10px] text-slate-400 italic">Signature & Date</p>
              </div>

              <div className="flex flex-col items-center">
                <p className="font-bold text-slate-800 text-xs mb-1.5">{t.staffSignature}</p>
                <div className="w-full h-[84px] py-1 flex items-center justify-center">
                  <PrintableSignature src={purchase.signatureStaff} alt="Staff Signature" />
                </div>
                <div className="w-full border-b border-slate-400 my-1" />
                <p className="text-[11px] text-slate-700 font-bold">{purchase.purchasingStaffName || 'Field Inspector'}</p>
                <p className="text-[10px] text-slate-400 italic">Signature & Date</p>
              </div>
            </div>
          </div>
        </div>
      </div>

      {/* 2. DEDICATED OFFICIAL PAPER REPORT TEMPLATE (Rendered ONLY during window.print()) */}
      <div className="official-print-document hidden print:block w-full bg-white text-slate-900 font-sans p-2">
        {/* Header: Farmer Information */}
        <div className="text-center border-b-2 border-slate-900 pb-3 mb-4 space-y-1">
          {gooName && (
            <p className="text-[11px] font-normal text-slate-800 tracking-wide leading-tight">
              {gooName}
            </p>
          )}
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
              <span className="text-slate-800">{formatDateTimeDDMMYYYY(purchase.createdAt)}</span>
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
              <td className="p-2.5 text-right font-mono font-bold border-r border-slate-200">{Math.round(purchase.totalWeight).toLocaleString()} kg</td>
              <td className="p-2.5 text-right font-mono border-r border-slate-200">{(item.finalPrice || item.standardPrice || 0).toLocaleString()}</td>
              <td className="p-2.5 text-right font-mono font-bold text-slate-900">
                {purchase.totalPayment.toLocaleString()} KHR
              </td>
            </tr>
          </tbody>
        </table>

        {/* Financial Summary */}
        <div className="max-w-xs ml-auto space-y-1 text-xs mb-4">
          <div className="flex justify-between py-1 border-b border-slate-200">
            <span className="text-slate-700">{t.grossPaddyValue}</span>
            <span className="font-mono font-bold text-slate-900">{purchase.totalPayment.toLocaleString()} KHR</span>
          </div>
          <div className="flex justify-between py-1 border-b border-slate-200 text-red-700">
            <span>{t.seedDeduction}</span>
            <span className="font-mono font-bold">-{purchase.seedDeduction.toLocaleString()} KHR</span>
          </div>
          <div className="flex justify-between py-2 border-t-2 border-slate-900 font-extrabold text-sm text-slate-900">
            <span>{t.netPaymentToFarmer}</span>
            <span className="font-mono">{purchase.netPayment.toLocaleString()} KHR</span>
          </div>
        </div>

        {/* Compact Centered Bank Info */}
        <div className="bg-slate-50 border border-slate-300 rounded-lg px-3 py-1.5 mb-3 text-[11px] text-center flex flex-wrap items-center justify-center gap-x-3 gap-y-0.5 avoid-break">
          <span>
            <span className="text-slate-600">Bank Name:</span>{' '}
            <strong className="text-slate-900">{bankNameDisplay}</strong>
          </span>
          <span className="text-slate-400">|</span>
          <span>
            <span className="text-slate-600">Account Holder:</span>{' '}
            <strong className="text-slate-900">{accountHolderDisplay}</strong>
          </span>
          <span className="text-slate-400">|</span>
          <span>
            <span className="text-slate-600">Bank Number:</span>{' '}
            <strong className="font-mono text-slate-900">{accountNumberDisplay}</strong>
          </span>
        </div>

        {/* Organic Certification Declaration */}
        <div className="flex items-center justify-center gap-2 bg-emerald-50 border border-emerald-300 rounded-lg px-3 py-2 mb-5 text-[11px] text-slate-900">
          <ShieldCheck className="w-4 h-4 text-emerald-800 shrink-0" />
          <p className="font-bold text-slate-900">EU &amp; NOP Organic Certification Status: 100% Certified Organic Paddy</p>
        </div>

        {/* Dual Signatures */}
        <div className="grid grid-cols-2 gap-8 pt-6 border-t-2 border-slate-300 text-center avoid-break">
          <div className="flex flex-col items-center">
            <p className="font-bold text-slate-800 text-xs mb-1.5">{t.farmerSignature}</p>
            <div className="w-full h-[84px] py-1 flex items-center justify-center">
              <PrintableSignature src={purchase.signatureFarmer} alt="Farmer Signature" />
            </div>
            <div className="w-full border-b border-slate-400 my-1" />
            <p className="text-[11px] text-slate-700 font-bold">{purchase.farmerName}</p>
            <p className="text-[10px] text-slate-500 italic">Signature & Date</p>
          </div>

          <div className="flex flex-col items-center">
            <p className="font-bold text-slate-800 text-xs mb-1.5">{t.staffSignature}</p>
            <div className="w-full h-[84px] py-1 flex items-center justify-center">
              <PrintableSignature src={purchase.signatureStaff} alt="Staff Signature" />
            </div>
            <div className="w-full border-b border-slate-400 my-1" />
            <p className="text-[11px] text-slate-700 font-bold">{purchase.purchasingStaffName || 'Field Inspector'}</p>
            <p className="text-[10px] text-slate-500 italic">Signature & Date</p>
          </div>
        </div>
      </div>
    </>
  );
}
