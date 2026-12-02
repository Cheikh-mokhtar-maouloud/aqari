import { LAND_USES, LISTING_TYPES, PROPERTY_CONDITIONS, PROPERTY_TYPES, VERIFICATION_LEVELS, isUuid, type Property, type PropertyMedia } from "@aqari/shared";
import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { createClient, publicMediaUrl } from "@/lib/supabase/server";
import { priceLabel } from "@/lib/format";

async function getProperty(id: string) {
  const supabase = await createClient();
  if (!isUuid(id)) return { supabase, property: null };
  const { data } = await supabase.from("properties").select("*").eq("id", id).eq("status", "published").maybeSingle<Property>();
  return { supabase, property: data };
}

// صورة ووصف تظهر عند مشاركة الرابط على واتساب وفيسبوك
export async function generateMetadata({ params }: { params: Promise<{ id: string }> }): Promise<Metadata> {
  const { id } = await params;
  const { property: p } = await getProperty(id);
  if (!p) return { title: "إعلان غير متاح" };
  const title = `${p.title} — ${priceLabel(p)}`;
  const description = `${PROPERTY_TYPES[p.property_type]} ${LISTING_TYPES[p.listing_type]} في ${p.neighborhood}، ${p.city}`;
  return {
    title,
    description,
    openGraph: { title, description, images: p.cover_path ? [publicMediaUrl(p.cover_path)!] : [] },
  };
}

export default async function PublicProperty({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  const { supabase, property: p } = await getProperty(id);
  if (!p) notFound();
  const { data: media } = await supabase.from("property_media").select("*").eq("property_id", id).order("position").returns<PropertyMedia[]>();

  const facts: [string, string | number | null | undefined][] = [
    ["النوع", PROPERTY_TYPES[p.property_type]],
    ["مساحة الأرض", p.land_area && `${p.land_area} م²`],
    ["المساحة المبنية", p.built_area && `${p.built_area} م²`],
    ["الغرف", p.bedrooms],
    ["الصالونات", p.living_rooms],
    ["الحمامات", p.bathrooms],
    ["الطوابق", p.floors],
    ["الحالة", p.condition && PROPERTY_CONDITIONS[p.condition]],
    ["الاستعمال", p.land_use && LAND_USES[p.land_use]],
  ];

  const appLink = `aqari://property/${p.id}`;

  return (
    <main className="mx-auto w-full max-w-3xl space-y-5 p-4">
      <header className="flex items-center justify-between">
        <Link href="/" className="text-2xl font-black text-brand">
          عقاري
        </Link>
        <a href={appLink} className="btn-primary">
          افتح في التطبيق
        </a>
      </header>

      <div className="flex snap-x gap-2 overflow-x-auto rounded-2xl">
        {(media ?? []).map((m) =>
          m.kind === "image" ? (
            // eslint-disable-next-line @next/next/no-img-element
            <img key={m.id} src={publicMediaUrl(m.path)} alt="" className="aspect-[4/3] w-[85%] shrink-0 snap-center rounded-2xl object-cover" />
          ) : (
            <video key={m.id} src={publicMediaUrl(m.path)} controls className="aspect-[4/3] w-[85%] shrink-0 snap-center rounded-2xl bg-black" />
          ),
        )}
      </div>

      <div className="space-y-1">
        <span className="badge bg-brand text-white">{LISTING_TYPES[p.listing_type]}</span>
        <div className="text-3xl font-black text-brand-dark">{priceLabel(p)}</div>
        <h1 className="text-xl font-bold">{p.title}</h1>
        <p className="text-muted">
          {[p.neighborhood, p.district, p.city].filter(Boolean).join("، ")}
          {p.landmark && ` — قرب ${p.landmark}`}
        </p>
        {p.verification_level > 0 && <span className="badge bg-green-700 text-white">✓ {VERIFICATION_LEVELS[p.verification_level]}</span>}
      </div>

      <div className="card grid grid-cols-2 gap-3 text-sm sm:grid-cols-3">
        {facts
          .filter(([, v]) => v != null && v !== "")
          .map(([k, v]) => (
            <div key={k}>
              <div className="text-muted">{k}</div>
              <div className="font-bold">{v}</div>
            </div>
          ))}
      </div>

      <div className="card whitespace-pre-line leading-7">{p.description}</div>

      <div className="card space-y-3 text-center">
        <p className="font-bold">للتواصل مع صاحب العقار وحجز موعد زيارة، حمّل تطبيق عقاري</p>
        <div className="flex justify-center gap-3">
          <a href={appLink} className="btn-primary">
            افتح في التطبيق
          </a>
          <a href={process.env.NEXT_PUBLIC_ANDROID_URL} className="btn-outline">
            حمّل التطبيق
          </a>
        </div>
      </div>
    </main>
  );
}
