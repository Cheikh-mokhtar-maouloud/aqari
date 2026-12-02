import { sanitizeSearch, LISTING_TYPES, PROPERTY_STATUSES, PROPERTY_TYPES, VERIFICATION_LEVELS, type Property, type PropertyStatus } from "@aqari/shared";
import Link from "next/link";
import { requireAdmin } from "@/lib/supabase/server";
import { fmtDate, priceLabel } from "@/lib/format";

type Row = Property & { owner: { full_name: string | null; identity_status: string } | null };

export default async function Listings({ searchParams }: { searchParams: Promise<{ status?: string; duplicate?: string; q?: string }> }) {
  const sp = await searchParams;
  const { supabase } = await requireAdmin();
  let q = supabase
    .from("properties")
    .select("*, owner:profiles!properties_owner_id_fkey(full_name, identity_status)")
    .order("updated_at", { ascending: false })
    .limit(200);
  if (sp.status && sp.status in PROPERTY_STATUSES) q = q.eq("status", sp.status);
  if (sp.duplicate) q = q.eq("duplicate_flag", true);
  const qs = sanitizeSearch(sp.q);
  if (qs) q = q.or(`title.ilike.%${qs}%,neighborhood.ilike.%${qs}%`);
  const { data } = await q;
  const rows = (data as unknown as Row[]) ?? [];

  return (
    <div className="space-y-4">
      <h1 className="text-2xl font-black">الإعلانات</h1>
      <div className="flex flex-wrap items-center gap-2">
        <Link href="/admin/listings" className={`badge border ${!sp.status ? "bg-brand text-white" : "border-line bg-white"}`}>
          الكل
        </Link>
        {(Object.keys(PROPERTY_STATUSES) as PropertyStatus[]).map((s) => (
          <Link key={s} href={`/admin/listings?status=${s}`} className={`badge border ${sp.status === s ? "bg-brand text-white" : "border-line bg-white"}`}>
            {PROPERTY_STATUSES[s]}
          </Link>
        ))}
        <form className="ms-auto">
          {sp.status && <input type="hidden" name="status" value={sp.status} />}
          <input name="q" defaultValue={sp.q} placeholder="بحث بالعنوان أو الحي" className="input w-56" />
        </form>
      </div>

      <div className="card overflow-x-auto p-0">
        <table className="w-full text-sm">
          <thead className="bg-paper text-right text-muted">
            <tr>
              <th className="p-3">العقار</th>
              <th className="p-3">النوع</th>
              <th className="p-3">السعر</th>
              <th className="p-3">المعلن</th>
              <th className="p-3">الحالة</th>
              <th className="p-3">التوثيق</th>
              <th className="p-3">آخر تحديث</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((p) => (
              <tr key={p.id} className="border-t border-line hover:bg-paper">
                <td className="p-3">
                  <Link href={`/admin/listings/${p.id}`} className="font-bold text-brand hover:underline">
                    {p.title}
                  </Link>
                  <div className="text-xs text-muted">
                    {p.neighborhood}، {p.city}
                  </div>
                  {p.duplicate_flag && <span className="badge mt-1 bg-red-100 text-red-800">⚠ مكرر</span>}
                </td>
                <td className="p-3">
                  {PROPERTY_TYPES[p.property_type]} — {LISTING_TYPES[p.listing_type]}
                </td>
                <td className="p-3 whitespace-nowrap">{priceLabel(p)}</td>
                <td className="p-3">
                  {p.owner?.full_name ?? "—"}
                  {p.owner?.identity_status === "verified" && <span className="text-green-700"> ✓</span>}
                </td>
                <td className="p-3">{PROPERTY_STATUSES[p.status]}</td>
                <td className="p-3 text-xs">{VERIFICATION_LEVELS[p.verification_level]}</td>
                <td className="p-3 text-xs text-muted whitespace-nowrap">{fmtDate(p.updated_at)}</td>
              </tr>
            ))}
            {rows.length === 0 && (
              <tr>
                <td colSpan={7} className="p-8 text-center text-muted">
                  لا توجد إعلانات
                </td>
              </tr>
            )}
          </tbody>
        </table>
      </div>
    </div>
  );
}
