import { CLOSED_VIA, LISTING_TYPES, type ClosedVia, type Property } from "@aqari/shared";
import Link from "next/link";
import { requireAdmin } from "@/lib/supabase/server";
import { fmtDate, priceLabel } from "@/lib/format";
import { setClosedVia } from "../../actions";

type Row = Property & {
  owner: { full_name: string | null; role: string } | null;
  deal_followups: { answer: string | null }[];
  conversations: { id: string }[];
  appointments: { status: string }[];
};

/**
 * متابعة الصفقات: هنا تكتشف الصفقات التي تمت «من وراء التطبيق».
 * إذا قال المالك «خارج التطبيق» لكن زبوناً تواصل معه عبر التطبيق قال «اشتريت»، فالعمولة مستحقة.
 */
export default async function Deals() {
  const { supabase } = await requireAdmin();
  const { data } = await supabase
    .from("properties")
    .select("*, owner:profiles!properties_owner_id_fkey(full_name, role), deal_followups(answer), conversations(id), appointments(status)")
    .in("status", ["sold", "rented", "archived"])
    .order("closed_at", { ascending: false, nullsFirst: false })
    .limit(200);
  const rows = (data as unknown as Row[]) ?? [];

  return (
    <div className="space-y-4">
      <h1 className="text-2xl font-black">الصفقات والعمولات</h1>
      <p className="max-w-3xl text-sm leading-6 text-muted">
        كل إعلان يُغلق (بيع، كراء، أو أرشفة) يظهر هنا مع عدد الزبائن الذين تواصلوا مع المعلن عبر التطبيق، وإجاباتهم على سؤال «هل اشتريت/استأجرت؟».
        الصفوف الملوّنة بالأحمر تحتاج متابعة: هناك دليل على أن الزبون جاء عن طريق التطبيق والعمولة مستحقة حسب الاتفاقية.
      </p>
      <div className="card overflow-x-auto p-0">
        <table className="w-full text-sm">
          <thead className="bg-paper text-right text-muted">
            <tr>
              <th className="p-3">العقار</th>
              <th className="p-3">المعلن</th>
              <th className="p-3">السعر</th>
              <th className="p-3">محادثات / زيارات</th>
              <th className="p-3">إجابات الزبائن</th>
              <th className="p-3">حسب المعلن</th>
              <th className="p-3">تاريخ الإغلاق</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((p) => {
              const yes = p.deal_followups.filter((f) => f.answer === "via_app").length;
              const visits = p.appointments.filter((a) => ["confirmed", "completed"].includes(a.status)).length;
              const suspicious = (yes > 0 || visits > 0) && p.closed_via !== "app" && p.status !== "archived";
              const leakedArchive = p.status === "archived" && yes > 0;
              return (
                <tr key={p.id} className={`border-t border-line ${suspicious || leakedArchive ? "bg-red-50" : ""}`}>
                  <td className="p-3">
                    <Link href={`/admin/listings/${p.id}`} className="font-bold text-brand hover:underline">
                      {p.title}
                    </Link>
                    <div className="text-xs text-muted">{p.status === "archived" ? "مؤرشف" : LISTING_TYPES[p.listing_type]}</div>
                  </td>
                  <td className="p-3">{p.owner?.full_name}</td>
                  <td className="p-3 whitespace-nowrap">{priceLabel(p)}</td>
                  <td className="p-3">
                    {p.conversations.length} / {visits}
                  </td>
                  <td className="p-3">
                    {yes > 0 ? <span className="font-bold text-red-700">{yes} قالوا نعم</span> : <span className="text-muted">{p.deal_followups.filter((f) => f.answer).length} إجابة</span>}
                  </td>
                  <td className="p-3">
                    <form action={setClosedVia} className="flex gap-1">
                      <input type="hidden" name="id" value={p.id} />
                      <select name="closed_via" defaultValue={p.closed_via ?? "unknown"} className="input w-40 py-1">
                        {(Object.keys(CLOSED_VIA) as ClosedVia[]).map((k) => (
                          <option key={k} value={k}>
                            {CLOSED_VIA[k]}
                          </option>
                        ))}
                      </select>
                      <button className="btn-outline py-1">حفظ</button>
                    </form>
                  </td>
                  <td className="p-3 text-xs text-muted whitespace-nowrap">{fmtDate(p.closed_at)}</td>
                </tr>
              );
            })}
            {rows.length === 0 && (
              <tr>
                <td colSpan={7} className="p-8 text-center text-muted">
                  لا توجد صفقات بعد
                </td>
              </tr>
            )}
          </tbody>
        </table>
      </div>
    </div>
  );
}
