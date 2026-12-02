// ثوابت مشتركة بين تطبيق الهاتف ولوحة الويب

export const PROPERTY_TYPES = {
  house: 'منزل',
  apartment: 'شقة',
  villa: 'فيلا',
  land: 'أرض',
  shop: 'محل تجاري',
} as const;
export type PropertyType = keyof typeof PROPERTY_TYPES;

export const LISTING_TYPES = {
  sale: 'للبيع',
  rent: 'للكراء',
} as const;
export type ListingType = keyof typeof LISTING_TYPES;

export const RENT_PERIODS = {
  monthly: 'شهري',
  daily: 'يومي',
} as const;
export type RentPeriod = keyof typeof RENT_PERIODS;

export const PROPERTY_CONDITIONS = {
  new: 'جديد',
  good: 'حالة جيدة',
  needs_renovation: 'يحتاج ترميم',
} as const;
export type PropertyCondition = keyof typeof PROPERTY_CONDITIONS;

export const LAND_DOCUMENT_TYPES = {
  titre_foncier: 'رسم عقاري (Titre foncier)',
  permis_occuper: 'رخصة حيازة (Permis d’occuper)',
  other: 'وثيقة أخرى',
} as const;
export type LandDocumentType = keyof typeof LAND_DOCUMENT_TYPES;

export const LAND_USES = {
  residential: 'سكنية',
  commercial: 'تجارية',
  agricultural: 'زراعية',
} as const;
export type LandUse = keyof typeof LAND_USES;

export const PROPERTY_STATUSES = {
  draft: 'مسودة',
  pending_review: 'قيد المراجعة',
  published: 'منشور',
  rejected: 'مرفوض',
  sold: 'تم البيع',
  rented: 'تم الكراء',
  archived: 'مؤرشف',
} as const;
export type PropertyStatus = keyof typeof PROPERTY_STATUSES;

/** مستويات التوثيق: 0 لا شيء، 1 هوية المعلن، 2 وثائق العقار مراجعة، 3 زيارة ميدانية */
export const VERIFICATION_LEVELS = {
  0: 'غير موثّق',
  1: 'حساب موثّق',
  2: 'وثائق مُراجَعة',
  3: 'عقار موثّق ميدانياً',
} as const;
export type VerificationLevel = 0 | 1 | 2 | 3;

export const USER_ROLES = {
  client: 'زبون',
  owner: 'مالك',
  agent: 'سمسار / وكيل عقاري',
  admin: 'مدير',
} as const;
export type UserRole = keyof typeof USER_ROLES;

export const IDENTITY_STATUSES = {
  none: 'غير موثّق',
  pending: 'قيد المراجعة',
  verified: 'موثّق',
  rejected: 'مرفوض',
} as const;
export type IdentityStatus = keyof typeof IDENTITY_STATUSES;

export const APPOINTMENT_STATUSES = {
  pending: 'بانتظار الموافقة',
  confirmed: 'مؤكد',
  rejected: 'مرفوض',
  rescheduled: 'وقت مقترح جديد',
  cancelled: 'ملغى',
  completed: 'تمت الزيارة',
  no_show: 'لم يحضر',
} as const;
export type AppointmentStatus = keyof typeof APPOINTMENT_STATUSES;

export const DOCUMENT_TYPES = {
  title: 'وثيقة الملكية',
  mandate: 'وكالة من المالك',
  other: 'وثيقة أخرى',
} as const;
export type DocumentType = keyof typeof DOCUMENT_TYPES;

export const CLOSED_VIA = {
  app: 'عن طريق التطبيق',
  outside: 'خارج التطبيق',
  unknown: 'غير معروف',
} as const;
export type ClosedVia = keyof typeof CLOSED_VIA;

export const WEEKDAYS = ['الأحد', 'الإثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'] as const;

export const CITIES = [
  'نواكشوط',
  'نواذيبو',
  'روصو',
  'كيفة',
  'كيهيدي',
  'ازويرات',
  'أطار',
  'النعمة',
  'سيلبابي',
  'ألاك',
  'أكجوجت',
  'تجكجة',
  'لعيون',
] as const;

/** مقاطعات نواكشوط */
export const NOUAKCHOTT_DISTRICTS = [
  'تفرغ زينة',
  'لكصر',
  'السبخة',
  'الميناء',
  'عرفات',
  'دار النعيم',
  'توجنين',
  'تيارت',
  'الرياض',
] as const;

export const CURRENCY = 'MRU';
export const CURRENCY_LABEL = 'أوقية';

export const MIN_IMAGES = 5;
export const MAX_IMAGES = 20;
export const MAX_VIDEOS = 3;
export const MAX_VIDEO_SECONDS = 90;

/** أنواع العقار التي تحتوي على مبنى (غرف، حمامات...) */
export const BUILT_TYPES: PropertyType[] = ['house', 'apartment', 'villa', 'shop'];

export const STORAGE_BUCKETS = {
  media: 'property-media', // عام: صور وفيديوهات الإعلانات
  docs: 'private-docs', // خاص: بطاقات التعريف ووثائق الملكية
  chat: 'chat-media', // خاص: صور المحادثات
} as const;

export const TERMS_VERSION = '2026-12';
