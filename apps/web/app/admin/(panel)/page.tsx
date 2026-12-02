import Link from "next/link";
import { requireAdmin } from "@/lib/supabase/server";

export default async function Dashboard() {
  const { supabase } = await requireAdmin();
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  type Q = any;
  const count = async (table: string, f?: (q: Q) => Q) => {
    let q: Q = supabase.from(table).select("id", { count: "exact", head: true });
    if (f) q = f(q);
    const { count } = await q;
    return count ?? 0;
  };

  const [pending, published, identities, docs, duplicates, users, appointments, closed, leaks] = await Promise.all([
    count("properties", (q) => q.eq("status", "pending_review")),
    count("properties", (q) => q.eq("status", "published")),
    count("identity_verifications", (q) => q.eq("status", "pending")),
    count("property_documents", (q) => q.eq("status", "pending")),
    count("properties", (q) => q.eq("duplicate_flag", true)),
    count("profiles"),
    count("appointments"),
    count("properties", (q) => q.in("status", ["sold", "rented"])),
    count("deal_followups", (q) => q.eq("answer", "via_app")),
  ]);

  const cards = [
    { label: "إعلانات تنتظر المراجعة", value: pending, href: "/admin/listings?status=pending_review", urgent: pending > 0 },
    { label: "هويات تنتظر التوثيق", value: identities, href: "/admin/identities", urgent: identities > 0 },
    { label: "وثائق ملكية تنتظر المراجعة", value: docs, href: "/admin/listings?status=pending_review", urgent: docs > 0 },
    { label: "إعلانات مكررة مشبوهة", value: duplicates, href: "/admin/listings?duplicate=1", urgent: duplicates > 0 },
    { label: "إعلانات منشورة", value: published, href: "/admin/listings?status=published" },
    { label: "المستخدمون", value: users, href: "/admin/users" },
    { label: "مواعيد الزيارة", value: appointments },
    { label: "صفقات مُغلقة", value: closed, href: "/admin/deals" },
    { label: "زبائن قالوا: اشتريت عن طريق التطبيق", value: leaks, href: "/admin/deals" },
  ];

  return (
    <div className="space-y-6">
      <h1 className="text-2xl font-black">لوحة القيادة</h1>
      <div className="grid grid-cols-2 gap-4 lg:grid-cols-3">
        {cards.map((c) => {
          const body = (
            <div className={`card h-full ${c.urgent ? "border-accent bg-amber-50" : ""}`}>
              <div className="text-3xl font-black text-brand">{c.value}</div>
              <div className="mt-1 text-sm text-muted">{c.label}</div>
            </div>
          );
          return c.href ? (
            <Link key={c.label} href={c.href}>
              {body}
            </Link>
          ) : (
            <div key={c.label}>{body}</div>
          );
        })}
      </div>
    </div>
  );
}
