import Link from "next/link";
import { redirect } from "next/navigation";
import { requireAdmin } from "@/lib/supabase/server";
import { signOut } from "../actions";

const NAV = [
  { href: "/admin", label: "لوحة القيادة" },
  { href: "/admin/listings?status=pending_review", label: "إعلانات للمراجعة" },
  { href: "/admin/identities", label: "توثيق الهويات" },
  { href: "/admin/listings", label: "كل الإعلانات" },
  { href: "/admin/deals", label: "الصفقات والعمولات" },
  { href: "/admin/users", label: "المستخدمون" },
  { href: "/admin/security", label: "السجل الأمني" },
];

export default async function PanelLayout({ children }: { children: React.ReactNode }) {
  const { user, isAdmin } = await requireAdmin();
  if (!user) redirect("/admin/login");
  if (!isAdmin) {
    return (
      <main className="flex min-h-screen flex-col items-center justify-center gap-4 p-6">
        <p className="text-lg font-bold">هذا الحساب ليس حساب مدير.</p>
        <form action={signOut}>
          <button className="btn-outline">تسجيل الخروج</button>
        </form>
      </main>
    );
  }

  return (
    <div className="flex min-h-screen">
      <aside className="hidden w-60 shrink-0 border-l border-line bg-white p-4 md:block">
        <div className="mb-6 text-2xl font-black text-brand">عقاري</div>
        <nav className="space-y-1">
          {NAV.map((n) => (
            <Link key={n.href} href={n.href} className="block rounded-lg px-3 py-2 text-sm font-bold hover:bg-brand-soft">
              {n.label}
            </Link>
          ))}
        </nav>
        <form action={signOut} className="mt-8">
          <button className="text-sm text-muted hover:text-ink">تسجيل الخروج</button>
        </form>
      </aside>
      <div className="min-w-0 flex-1">
        <nav className="flex gap-2 overflow-x-auto border-b border-line bg-white p-3 md:hidden">
          {NAV.map((n) => (
            <Link key={n.href} href={n.href} className="shrink-0 rounded-full border border-line px-3 py-1 text-xs font-bold">
              {n.label}
            </Link>
          ))}
        </nav>
        <main className="mx-auto max-w-6xl p-4 md:p-8">{children}</main>
      </div>
    </div>
  );
}
