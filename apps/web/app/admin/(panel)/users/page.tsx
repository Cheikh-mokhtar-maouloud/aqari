import { sanitizeSearch, IDENTITY_STATUSES, USER_ROLES, type Profile, type UserRole } from "@aqari/shared";
import { requireAdmin } from "@/lib/supabase/server";
import { fmtDate } from "@/lib/format";
import { setBlocked, setRole } from "../../actions";

export default async function Users({ searchParams }: { searchParams: Promise<{ role?: string; q?: string }> }) {
  const sp = await searchParams;
  const { supabase } = await requireAdmin();
  let q = supabase.from("profiles").select("*").order("created_at", { ascending: false }).limit(300);
  if (sp.role) q = q.eq("role", sp.role);
  const qs = sanitizeSearch(sp.q);
  if (qs) q = q.or(`full_name.ilike.%${qs}%,agency_name.ilike.%${qs}%`);
  const { data } = await q;
  const rows = (data as Profile[]) ?? [];

  return (
    <div className="space-y-4">
      <h1 className="text-2xl font-black">المستخدمون</h1>
      <form className="flex flex-wrap gap-2">
        <select name="role" defaultValue={sp.role ?? ""} className="input w-48">
          <option value="">كل الأدوار</option>
          {(Object.keys(USER_ROLES) as UserRole[]).map((r) => (
            <option key={r} value={r}>
              {USER_ROLES[r]}
            </option>
          ))}
        </select>
        <input name="q" defaultValue={sp.q} placeholder="بحث بالاسم أو الوكالة" className="input w-64" />
        <button className="btn-outline">بحث</button>
      </form>
      <div className="card overflow-x-auto p-0">
        <table className="w-full text-sm">
          <thead className="bg-paper text-right text-muted">
            <tr>
              <th className="p-3">الاسم</th>
              <th className="p-3">الدور</th>
              <th className="p-3">الهوية</th>
              <th className="p-3">التقييم</th>
              <th className="p-3">التسجيل</th>
              <th className="p-3"></th>
            </tr>
          </thead>
          <tbody>
            {rows.map((u) => (
              <tr key={u.id} className={`border-t border-line ${u.is_blocked ? "bg-red-50" : ""}`}>
                <td className="p-3">
                  <div className="font-bold">{u.full_name ?? "—"}</div>
                  {u.agency_name && <div className="text-xs text-muted">{u.agency_name}</div>}
                </td>
                <td className="p-3">
                  <form action={setRole} className="flex gap-1">
                    <input type="hidden" name="id" value={u.id} />
                    <select name="role" defaultValue={u.role} className="input w-36 py-1">
                      {(Object.keys(USER_ROLES) as UserRole[]).map((r) => (
                        <option key={r} value={r}>
                          {USER_ROLES[r]}
                        </option>
                      ))}
                    </select>
                    <button className="btn-outline py-1">حفظ</button>
                  </form>
                </td>
                <td className="p-3">{IDENTITY_STATUSES[u.identity_status]}</td>
                <td className="p-3">{u.rating_count ? `⭐ ${Number(u.rating_avg).toFixed(1)} (${u.rating_count})` : "—"}</td>
                <td className="p-3 text-xs text-muted">{fmtDate(u.created_at)}</td>
                <td className="p-3">
                  <form action={setBlocked}>
                    <input type="hidden" name="id" value={u.id} />
                    <input type="hidden" name="blocked" value={String(!u.is_blocked)} />
                    <button className={u.is_blocked ? "btn-outline py-1" : "btn-danger py-1"}>{u.is_blocked ? "إلغاء الإيقاف" : "إيقاف"}</button>
                  </form>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}
