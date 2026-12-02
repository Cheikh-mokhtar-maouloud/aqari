import { z } from 'zod';
import { BUILT_TYPES, MIN_IMAGES, type PropertyType } from './constants';

const optionalInt = z.number().int().min(0).nullable().optional();
const optionalNum = z.number().min(0).nullable().optional();
const optionalBool = z.boolean().nullable().optional();

/** التحقق من حقول الإعلان قبل إرساله للمراجعة: الحقول الإلزامية تختلف حسب نوع العقار */
export const propertySchema = z
  .object({
    title: z.string().trim().min(5, 'العنوان قصير جداً').max(120),
    description: z.string().trim().min(20, 'اكتب وصفاً من 20 حرفاً على الأقل').max(4000),
    property_type: z.enum(['house', 'apartment', 'villa', 'land', 'shop']),
    listing_type: z.enum(['sale', 'rent']),
    rent_period: z.enum(['monthly', 'daily']).nullable().optional(),
    price: z.number({ error: 'السعر مطلوب' }).positive('السعر مطلوب'),
    negotiable: z.boolean(),
    deposit: optionalNum,
    city: z.string().min(2, 'المدينة مطلوبة'),
    district: z.string().nullable().optional(),
    neighborhood: z.string().trim().min(2, 'الحي مطلوب'),
    landmark: z.string().nullable().optional(),
    latitude: z.number({ error: 'حدد الموقع على الخريطة' }).min(-90).max(90),
    longitude: z.number({ error: 'حدد الموقع على الخريطة' }).min(-180).max(180),
    land_area: optionalNum,
    built_area: optionalNum,
    bedrooms: optionalInt,
    bathrooms: optionalInt,
    living_rooms: optionalInt,
    floors: optionalInt,
    has_kitchen: optionalBool,
    has_yard: optionalBool,
    has_garage: optionalBool,
    has_water: optionalBool,
    has_electricity: optionalBool,
    furnished: optionalBool,
    condition: z.enum(['new', 'good', 'needs_renovation']).nullable().optional(),
    land_document_type: z.enum(['titre_foncier', 'permis_occuper', 'other']).nullable().optional(),
    is_corner: optionalBool,
    street_width: optionalNum,
    land_use: z.enum(['residential', 'commercial', 'agricultural']).nullable().optional(),
    is_owner_listing: z.boolean(),
  })
  .superRefine((p, ctx) => {
    const req = (field: string, ok: boolean, message: string) => {
      if (!ok) ctx.addIssue({ code: 'custom', path: [field], message });
    };
    if (p.listing_type === 'rent') req('rent_period', !!p.rent_period, 'حدد مدة الكراء');

    if (BUILT_TYPES.includes(p.property_type as PropertyType)) {
      req('built_area', p.built_area != null && p.built_area > 0, 'المساحة المبنية مطلوبة');
      req('bathrooms', p.bathrooms != null, 'عدد الحمامات مطلوب');
      req('has_water', p.has_water != null, 'حدد هل يوجد ماء');
      req('has_electricity', p.has_electricity != null, 'حدد هل توجد كهرباء');
      req('condition', !!p.condition, 'حدد حالة البناء');
      if (p.property_type !== 'shop') {
        req('bedrooms', p.bedrooms != null, 'عدد الغرف مطلوب');
        req('living_rooms', p.living_rooms != null, 'عدد الصالونات مطلوب');
      }
      if (p.property_type === 'house' || p.property_type === 'villa') {
        req('land_area', p.land_area != null && p.land_area > 0, 'مساحة الأرض مطلوبة');
        req('floors', p.floors != null, 'عدد الطوابق مطلوب');
      }
    }

    if (p.property_type === 'land') {
      req('land_area', p.land_area != null && p.land_area > 0, 'مساحة الأرض مطلوبة');
      req('land_use', !!p.land_use, 'حدد نوع استعمال الأرض');
      req('is_corner', p.is_corner != null, 'حدد هل الأرض في زاوية');
    }

    if (p.listing_type === 'sale') {
      req('land_document_type', !!p.land_document_type, 'حدد نوع وثيقة الملكية');
    }
  });

export type PropertyInput = z.infer<typeof propertySchema>;

export function validateMediaCount(imageCount: number): string | null {
  if (imageCount < MIN_IMAGES) return `أضف ${MIN_IMAGES} صور على الأقل (لديك ${imageCount})`;
  return null;
}

/** رقم التعريف الوطني الموريتاني (NNI) يتكون من 10 أرقام */
export const nniSchema = z.string().regex(/^\d{10}$/, 'رقم التعريف الوطني يتكون من 10 أرقام');

/** أرقام الهواتف الموريتانية: 8 أرقام تبدأ بـ 2 أو 3 أو 4 */
export const mauritanianPhoneSchema = z
  .string()
  .transform((s) => s.replace(/[\s\-.]/g, '').replace(/^(\+?222|00222)/, ''))
  .pipe(z.string().regex(/^[234]\d{7}$/, 'رقم هاتف غير صحيح'));

export function toE164(phone: string): string {
  const local = phone.replace(/[\s\-.]/g, '').replace(/^(\+?222|00222)/, '');
  return `+222${local}`;
}

export function formatPrice(price: number): string {
  return new Intl.NumberFormat('fr-FR').format(price);
}

/** تنظيف نص البحث قبل وضعه في فلتر PostgREST (يمنع حقن شروط إضافية) */
export function sanitizeSearch(input: string | null | undefined): string {
  return (input ?? '')
    .normalize('NFKC')
    .replace(/[^\p{L}\p{N}\s\-]/gu, ' ')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, 60);
}

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export function isUuid(v: unknown): v is string {
  return typeof v === 'string' && UUID_RE.test(v);
}
