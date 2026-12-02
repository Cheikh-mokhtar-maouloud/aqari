import { STORAGE_BUCKETS, type IdentityVerification } from "@aqari/shared";
import { requireAdmin } from "@/lib/supabase/server";
import { fmtDate } from "@/lib/format";
import { reviewIdentity } from "../../actions";

type Row = IdentityVerification & { profiles: { full_name: string | null; role: string } | null };

export default async function Identities({ searchParams }: { searchParams: Promise<{ all?: string }> }) {
  const { all } = await searchParams;
  const { supabase } = await requireAdmin();
  let q = supabase.from("identity_verifications").select("*, profiles!identity_verifications_user_id_fkey(full_name, role)").order("created_at", { ascending: true }).limit(100);
  if (!all) q = q.eq("status", "pending");
  const { data } = await q;
  const rows = (data as unknown as Row[]) ?? [];

  const sign = async (path: string | null) => (path ? (await supabase.storage.from(STORAGE_BUCKETS.docs).createSignedUrl(path, 3600)).data?.signedUrl : undefined);
  const withUrls = await Promise.all(
    rows.map(async (r) => {
      const [front, back, selfie] = await Promise.all([sign(r.id_front_path), sign(r.id_back_path), sign(r.selfie_path)]);
      // نفس رقم NNI مستعمل في حساب آخر؟
      const { data: same } = await supabase.from("identity_verifications").select("user_id").eq("nni", r.nni).neq("user_id", r.user_id);
      return { ...r, front, back, selfie, nniReused: (same ?? []).length > 0 };
    }),
  );

  return (
    <div className="space-y-4">
      <div className="flex items-center justify-between">
        <h1 className="text-2xl font-black">توثيق الهويات</h1>
        <a href={all ? "/admin/identities" : "/admin/identities?all=1"} className="text-sm text-brand underline">
          {all ? "المعلّقة فقط" : "عرض الكل"}
        </a>
      </div>
      {withUrls.length === 0 && <div className="card text-center text-muted">لا توجد طلبات</div>}
      {withUrls.map((r) => (
        <div key={r.id} className="card space-y-4">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div>
              <div className="text-lg font-bold">{r.profiles?.full_name}</div>
              <div className="text-sm text-muted">
                NNI: <span dir="ltr">{r.nni}</span> — {fmtDate(r.created_at)} — الحالة: {r.status}
              </div>
              {r.nniReused && <div className="mt-1 text-sm font-bold text-red-700">⚠ هذا الرقم الوطني مستعمل في حساب آخر</div>}
            </div>
          </div>
          <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
            {[
              ["وجه البطاقة", r.front],
              ["ظهر البطاقة", r.back],
              ["السيلفي", r.selfie],
            ].map(([label, url]) => (
              <div key={label} className="space-y-1">
                <div className="text-xs text-muted">{label}</div>
                {url ? (
                  <a href={url} target="_blank">
                    {/* eslint-disable-next-line @next/next/no-img-element */}
                    <img src={url} alt="" className="aspect-[4/3] w-full rounded-lg border border-line object-cover" />
                  </a>
                ) : (
                  <div className="flex aspect-[4/3] items-center justify-center rounded-lg bg-paper text-xs text-muted">لا توجد</div>
                )}
              </div>
            ))}
          </div>
          <form action={reviewIdentity} className="flex flex-wrap gap-2">
            <input type="hidden" name="id" value={r.id} />
            <input name="note" className="input flex-1" placeholder="ملاحظة عند الرفض (مثلاً: الصورة غير واضحة)" />
            <button name="status" value="verified" className="btn-primary">
              توثيق ✓
            </button>
            <button name="status" value="rejected" className="btn-danger">
              رفض
            </button>
          </form>
        </div>
      ))}
    </div>
  );
}
