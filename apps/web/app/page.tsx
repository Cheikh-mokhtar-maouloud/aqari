import { LISTING_TYPES, PROPERTY_TYPES, type Property } from "@aqari/shared";
import Link from "next/link";
import { createClient, publicMediaUrl } from "@/lib/supabase/server";
import { priceLabel } from "@/lib/format";

export default async function Home() {
  const supabase = await createClient();
  const { data } = await supabase
    .from("properties")
    .select("*")
    .eq("status", "published")
    .order("is_featured", { ascending: false })
    .order("created_at", { ascending: false })
    .limit(12);
  const items = (data as Property[]) ?? [];

  return (
    <main className="mx-auto w-full max-w-6xl space-y-10 p-4 md:p-8">
      <header className="flex items-center justify-between">
        <span className="text-3xl font-black text-brand">عقاري</span>
        <a href={process.env.NEXT_PUBLIC_ANDROID_URL} className="btn-primary">
          حمّل التطبيق
        </a>
      </header>

      <section className="rounded-3xl bg-brand px-6 py-12 text-white md:px-12">
        <h1 className="text-3xl font-black leading-tight md:text-5xl">منزلك أو أرضك القادمة، موثّقة وقريبة منك</h1>
        <p className="mt-4 max-w-2xl text-lg text-white/85">
          منازل وشقق وأراضٍ للبيع والكراء، بالصور والفيديو والموقع على الخريطة. تواصل مع المالك واحجز موعد زيارة من داخل التطبيق.
        </p>
        <ul className="mt-6 grid gap-3 text-sm md:grid-cols-3">
          <li className="rounded-xl bg-white/10 p-4">✓ نراجع هوية المعلن ووثائق الملكية</li>
          <li className="rounded-xl bg-white/10 p-4">✓ مواعيد زيارة ومحادثة آمنة داخل التطبيق</li>
          <li className="rounded-xl bg-white/10 p-4">✓ كل المعلومات: الغرف، المساحة، الماء والكهرباء، الموقع</li>
        </ul>
      </section>

      <section className="space-y-4">
        <h2 className="text-2xl font-black">أحدث العقارات</h2>
        <div className="grid gap-5 sm:grid-cols-2 lg:grid-cols-3">
          {items.map((p) => (
            <Link key={p.id} href={`/p/${p.id}`} className="card overflow-hidden p-0 transition hover:shadow-lg">
              {p.cover_path ? (
                // eslint-disable-next-line @next/next/no-img-element
                <img src={publicMediaUrl(p.cover_path)} alt="" className="aspect-[16/10] w-full object-cover" />
              ) : (
                <div className="aspect-[16/10] w-full bg-brand-soft" />
              )}
              <div className="space-y-1 p-4">
                <div className="text-xs font-bold text-accent">
                  {PROPERTY_TYPES[p.property_type]} {LISTING_TYPES[p.listing_type]}
                </div>
                <div className="text-lg font-black text-brand-dark">{priceLabel(p)}</div>
                <div className="font-bold">{p.title}</div>
                <div className="text-sm text-muted">
                  {p.neighborhood}، {p.city}
                </div>
              </div>
            </Link>
          ))}
          {items.length === 0 && <p className="text-muted">لا توجد إعلانات منشورة بعد.</p>}
        </div>
      </section>

      <footer className="border-t border-line pt-6 text-sm text-muted">
        © عقاري — <Link href="/admin">الإدارة</Link>
      </footer>
    </main>
  );
}
