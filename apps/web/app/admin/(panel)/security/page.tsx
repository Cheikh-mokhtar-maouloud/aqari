import { requireAdmin } from "@/lib/supabase/server";
import { fmtDate } from "@/lib/format";

const LABELS: Record<string, string> = {
  duplicate_title_number: "رقم وثيقة ملكية مكرر",
  forged_identity_path: "محاولة توثيق بملف شخص آخر",
  forged_media_path: "مسار صورة مزور",
  forged_document_path: "مسار وثيقة مزور",
  forged_chat_media_path: "مسار صورة محادثة مزور",
  illegal_property_transition: "تغيير غير مسموح لحالة إعلان",
  illegal_appointment_transition: "تغيير غير مسموح لموعد",
  message_tamper_attempt: "محاولة تعديل رسالة",
  contact_in_listing: "رقم هاتف داخل إعلان",
  unreviewed_cover: "غلاف غير مُراجَع",
  nni_reuse: "رقم وطني موثّق في حساب آخر",
};

type Event = { id: number; user_id: string | null; kind: string; details: Record<string, unknown> | null; created_at: string };

export default async function SecurityLog() {
  const { supabase } = await requireAdmin();
  const { data } = await supabase.from("security_events").select("*").order("created_at", { ascending: false }).limit(300);
  const events = (data as Event[]) ?? [];
  const ids = [...new Set(events.map((e) => e.user_id).filter(Boolean))] as string[];
  const { data: people } = ids.length ? await supabase.from("profiles").select("id, full_name, is_blocked").in("id", ids) : { data: [] };
  const byId = new Map((people ?? []).map((p) => [p.id, p]));

  return (
    <div className="space-y-4">
      <h1 className="text-2xl font-black">السجل الأمني</h1>
      <p className="text-sm text-muted">محاولات الاحتيال والتلاعب التي أوقفتها قاعدة البيانات. مستخدم يتكرر اسمه هنا يستحق المراجعة أو الإيقاف.</p>
      <div className="card overflow-x-auto p-0">
        <table className="w-full text-sm">
          <thead className="bg-paper text-right text-muted">
            <tr>
              <th className="p-3">الوقت</th>
              <th className="p-3">النوع</th>
              <th className="p-3">المستخدم</th>
              <th className="p-3">التفاصيل</th>
            </tr>
          </thead>
          <tbody>
            {events.map((e) => {
              const who = e.user_id ? byId.get(e.user_id) : null;
              return (
                <tr key={e.id} className="border-t border-line align-top">
                  <td className="p-3 whitespace-nowrap text-xs text-muted">{fmtDate(e.created_at)}</td>
                  <td className="p-3 font-bold">{LABELS[e.kind] ?? e.kind}</td>
                  <td className="p-3">
                    {who?.full_name ?? e.user_id ?? "—"}
                    {who?.is_blocked && <span className="text-red-700"> (موقوف)</span>}
                  </td>
                  <td className="p-3">
                    <code dir="ltr" className="block max-w-md overflow-hidden text-ellipsis whitespace-nowrap text-xs text-muted">
                      {JSON.stringify(e.details)}
                    </code>
                  </td>
                </tr>
              );
            })}
            {events.length === 0 && (
              <tr>
                <td colSpan={4} className="p-8 text-center text-muted">
                  لا توجد أحداث
                </td>
              </tr>
            )}
          </tbody>
        </table>
      </div>
    </div>
  );
}
