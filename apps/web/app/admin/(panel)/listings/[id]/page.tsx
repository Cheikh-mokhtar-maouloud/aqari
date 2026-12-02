import {
  DOCUMENT_TYPES,
  IDENTITY_STATUSES,
  LAND_DOCUMENT_TYPES,
  LAND_USES,
  LISTING_TYPES,
  PROPERTY_CONDITIONS,
  PROPERTY_STATUSES,
  PROPERTY_TYPES,
  STORAGE_BUCKETS,
  VERIFICATION_LEVELS,
  isUuid,
  type Profile,
  type Property,
  type PropertyDocument,
  type PropertyMedia,
} from "@aqari/shared";
import Link from "next/link";
import { notFound } from "next/navigation";
import { publicMediaUrl, requireAdmin } from "@/lib/supabase/server";
import { fmtDate, priceLabel } from "@/lib/format";
import { archiveListing, featureListing, publishListing, rejectListing, reviewDocument, setVerificationLevel } from "../../../actions";

const yn = (v: boolean | null) => (v == null ? "—" : v ? "نعم" : "لا");

export default async function ListingReview({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!isUuid(id)) notFound();
  const { supabase } = await requireAdmin();
  const { data: p } = await supabase.from("properties").select("*").eq("id", id).single<Property>();
  if (!p) notFound();

  const [{ data: media }, { data: docs }, { data: owner }, { data: identity }, { count: ownerListings }] = await Promise.all([
    supabase.from("property_media").select("*").eq("property_id", id).order("position").returns<PropertyMedia[]>(),
    supabase.from("property_documents").select("*").eq("property_id", id).order("created_at").returns<PropertyDocument[]>(),
    supabase.from("profiles").select("*").eq("id", p.owner_id).single<Profile>(),
    supabase.from("identity_verifications").select("nni, status").eq("user_id", p.owner_id).order("created_at", { ascending: false }).limit(1).maybeSingle(),
    supabase.from("properties").select("id", { count: "exact", head: true }).eq("owner_id", p.owner_id),
  ]);

  const docUrls = await Promise.all(
    (docs ?? []).map(async (d) => (await supabase.storage.from(STORAGE_BUCKETS.docs).createSignedUrl(d.path, 3600)).data?.signedUrl),
  );

  // إعلانات أخرى بنفس رقم الوثيقة
  const numbers = (docs ?? []).map((d) => d.title_number).filter((n): n is string => !!n);
  const { data: dupDocs } = numbers.length
    ? await supabase.from("property_documents").select("property_id, title_number, properties(title, owner_id)").in("title_number", numbers).neq("property_id", id)
    : { data: [] };

  const details: [string, string | number | null][] = [
    ["النوع", `${PROPERTY_TYPES[p.property_type]} — ${LISTING_TYPES[p.listing_type]}`],
    ["السعر", priceLabel(p) + (p.negotiable ? " (قابل للتفاوض)" : "")],
    ["الموقع", [p.neighborhood, p.district, p.city].filter(Boolean).join("، ") + (p.landmark ? ` — قرب ${p.landmark}` : "")],
    ["مساحة الأرض", p.land_area && `${p.land_area} م²`],
    ["المساحة المبنية", p.built_area && `${p.built_area} م²`],
    ["الغرف / الصالونات / الحمامات", p.bedrooms != null ? `${p.bedrooms} / ${p.living_rooms ?? "—"} / ${p.bathrooms ?? "—"}` : null],
    ["الطوابق", p.floors],
    ["ماء / كهرباء", p.property_type !== "land" ? `${yn(p.has_water)} / ${yn(p.has_electricity)}` : null],
    ["الحالة", p.condition && PROPERTY_CONDITIONS[p.condition]],
    ["استعمال الأرض", p.land_use && LAND_USES[p.land_use]],
    ["في زاوية", p.property_type === "land" ? yn(p.is_corner) : null],
    ["وثيقة الملكية المصرح بها", p.land_document_type && LAND_DOCUMENT_TYPES[p.land_document_type]],
    ["يعرضه", p.is_owner_listing ? "المالك نفسه" : "وكيل (يجب رفع وكالة)"],
    ["المشاهدات", p.views_count],
    ["أُنشئ", fmtDate(p.created_at)],
  ];

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-start justify-between gap-4">
        <div>
          <Link href="/admin/listings" className="text-sm text-muted">
            → الإعلانات
          </Link>
          <h1 className="text-2xl font-black">{p.title}</h1>
          <div className="mt-1 flex flex-wrap gap-2">
            <span className="badge bg-brand-soft text-brand-dark">{PROPERTY_STATUSES[p.status]}</span>
            <span className="badge bg-blue-50 text-blue-800">{VERIFICATION_LEVELS[p.verification_level]}</span>
            {p.is_featured && <span className="badge bg-amber-100 text-amber-800">مميز حتى {fmtDate(p.featured_until)}</span>}
            {p.duplicate_flag && <span className="badge bg-red-100 text-red-800">⚠ رقم وثيقة مكرر</span>}
          </div>
        </div>
        <a href={`https://www.google.com/maps/search/?api=1&query=${p.latitude},${p.longitude}`} target="_blank" className="btn-outline">
          الموقع على الخريطة
        </a>
      </div>

      {/* القرارات */}
      <div className="card space-y-4 border-brand">
        <h2 className="font-black">القرار</h2>
        <div className="flex flex-wrap gap-3">
          {p.status !== "published" && (
            <form action={publishListing}>
              <input type="hidden" name="id" value={p.id} />
              <button className="btn-primary">✓ نشر الإعلان</button>
            </form>
          )}
          <form action={rejectListing} className="flex gap-2">
            <input type="hidden" name="id" value={p.id} />
            <input name="reason" className="input w-72" placeholder="سبب الرفض (يظهر للمعلن)" />
            <button className="btn-danger">رفض</button>
          </form>
          {p.status !== "archived" && (
            <form action={archiveListing}>
              <input type="hidden" name="id" value={p.id} />
              <button className="btn-outline">أرشفة</button>
            </form>
          )}
        </div>
        <div className="flex flex-wrap gap-6">
          <form action={setVerificationLevel} className="flex items-center gap-2">
            <input type="hidden" name="id" value={p.id} />
            <select name="level" defaultValue={p.verification_level} className="input w-56">
              {Object.entries(VERIFICATION_LEVELS).map(([k, v]) => (
                <option key={k} value={k}>
                  {k} — {v}
                </option>
              ))}
            </select>
            <button className="btn-outline">تعيين مستوى التوثيق</button>
          </form>
          <form action={featureListing} className="flex items-center gap-2">
            <input type="hidden" name="id" value={p.id} />
            <select name="days" defaultValue="7" className="input w-36">
              <option value="0">إلغاء التمييز</option>
              <option value="7">7 أيام</option>
              <option value="15">15 يوماً</option>
              <option value="30">30 يوماً</option>
            </select>
            <button className="btn-outline">⭐ تمييز (مدفوع)</button>
          </form>
        </div>
      </div>

      <div className="grid gap-6 lg:grid-cols-3">
        <div className="space-y-6 lg:col-span-2">
          <div className="card">
            <h2 className="mb-3 font-black">الصور والفيديو ({media?.length ?? 0})</h2>
            <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">
              {(media ?? []).map((m) =>
                m.kind === "image" ? (
                  <a key={m.id} href={publicMediaUrl(m.path)} target="_blank">
                    {/* eslint-disable-next-line @next/next/no-img-element */}
                    <img src={publicMediaUrl(m.path)} alt="" className="aspect-square w-full rounded-lg object-cover" />
                  </a>
                ) : (
                  <video key={m.id} src={publicMediaUrl(m.path)} controls className="aspect-square w-full rounded-lg bg-black" />
                ),
              )}
            </div>
          </div>
          <div className="card">
            <h2 className="mb-3 font-black">الوصف</h2>
            <p className="whitespace-pre-line leading-7">{p.description}</p>
          </div>
          <div className="card">
            <h2 className="mb-3 font-black">التفاصيل</h2>
            <dl className="grid grid-cols-1 gap-x-6 gap-y-2 text-sm sm:grid-cols-2">
              {details
                .filter(([, v]) => v != null && v !== "")
                .map(([k, v]) => (
                  <div key={k} className="flex justify-between gap-2 border-b border-line py-1">
                    <dt className="text-muted">{k}</dt>
                    <dd className="font-bold">{v}</dd>
                  </div>
                ))}
            </dl>
          </div>
        </div>

        <div className="space-y-6">
          <div className="card space-y-2 text-sm">
            <h2 className="font-black">المعلن</h2>
            <div className="text-base font-bold">{owner?.full_name}</div>
            {owner?.agency_name && <div>{owner.agency_name}</div>}
            <div>الهوية: {owner && IDENTITY_STATUSES[owner.identity_status]}</div>
            {identity?.nni && <div>NNI: {identity.nni}</div>}
            <div>عدد إعلاناته: {ownerListings}</div>
            {owner?.is_blocked && <div className="font-bold text-red-700">الحساب موقوف</div>}
          </div>

          <div className="card space-y-4">
            <h2 className="font-black">وثائق الملكية</h2>
            {(docs ?? []).length === 0 && <p className="text-sm text-red-700">لم يرفع المعلن أي وثيقة بعد.</p>}
            {(docs ?? []).map((d, i) => (
              <div key={d.id} className="space-y-2 border-b border-line pb-4">
                <div className="text-sm font-bold">
                  {DOCUMENT_TYPES[d.doc_type]} {d.title_number && <span dir="ltr">— {d.title_number}</span>}
                </div>
                {docUrls[i] && (
                  <a href={docUrls[i]} target="_blank">
                    {/* eslint-disable-next-line @next/next/no-img-element */}
                    <img src={docUrls[i]} alt="" className="w-full rounded-lg border border-line" />
                  </a>
                )}
                <div className="text-xs text-muted">الحالة: {d.status}</div>
                <form action={reviewDocument} className="space-y-2">
                  <input type="hidden" name="id" value={d.id} />
                  <input name="note" className="input" placeholder="ملاحظة (مثلاً: الاسم لا يطابق الهوية)" defaultValue={d.reviewer_note ?? ""} />
                  <div className="flex gap-2">
                    <button name="status" value="approved" className="btn-primary flex-1">
                      قبول
                    </button>
                    <button name="status" value="rejected" className="btn-danger flex-1">
                      رفض
                    </button>
                  </div>
                </form>
              </div>
            ))}
            <p className="text-xs leading-5 text-muted">
              تحقق أن الاسم على الوثيقة يطابق هوية المعلن (أو الوكالة)، ثم تحقق من أصالة الوثيقة لدى مصلحة الدومين أو عبر الموثق الشريك قبل منح المستوى 2.
            </p>
          </div>

          {(dupDocs ?? []).length > 0 && (
            <div className="card space-y-2 border-red-300 bg-red-50">
              <h2 className="font-black text-red-800">⚠ نفس رقم الوثيقة في إعلانات أخرى</h2>
              {(dupDocs as unknown as { property_id: string; title_number: string; properties: { title: string } | null }[]).map((d) => (
                <Link key={d.property_id} href={`/admin/listings/${d.property_id}`} className="block text-sm font-bold text-red-800 underline">
                  {d.properties?.title} ({d.title_number})
                </Link>
              ))}
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
