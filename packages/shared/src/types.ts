import type {
  AppointmentStatus,
  ClosedVia,
  DocumentType,
  IdentityStatus,
  LandDocumentType,
  LandUse,
  ListingType,
  PropertyCondition,
  PropertyStatus,
  PropertyType,
  RentPeriod,
  UserRole,
  VerificationLevel,
} from './constants';

export interface Profile {
  id: string;
  full_name: string | null;
  role: UserRole;
  avatar_url: string | null;
  agency_name: string | null;
  identity_status: IdentityStatus;
  terms_accepted_at: string | null;
  terms_version: string | null;
  is_blocked: boolean;
  rating_avg: number | null;
  rating_count: number;
  created_at: string;
}

export interface IdentityVerification {
  id: string;
  user_id: string;
  nni: string;
  id_front_path: string;
  id_back_path: string | null;
  selfie_path: string;
  status: Exclude<IdentityStatus, 'none'>;
  reviewer_note: string | null;
  reviewed_by: string | null;
  reviewed_at: string | null;
  created_at: string;
}

export interface Property {
  id: string;
  owner_id: string;
  title: string;
  description: string;
  property_type: PropertyType;
  listing_type: ListingType;
  rent_period: RentPeriod | null;
  price: number;
  negotiable: boolean;
  deposit: number | null;
  city: string;
  district: string | null;
  neighborhood: string;
  landmark: string | null;
  latitude: number;
  longitude: number;
  land_area: number | null;
  built_area: number | null;
  bedrooms: number | null;
  bathrooms: number | null;
  living_rooms: number | null;
  floors: number | null;
  has_kitchen: boolean | null;
  has_yard: boolean | null;
  has_garage: boolean | null;
  has_water: boolean | null;
  has_electricity: boolean | null;
  furnished: boolean | null;
  condition: PropertyCondition | null;
  land_document_type: LandDocumentType | null;
  is_corner: boolean | null;
  street_width: number | null;
  land_use: LandUse | null;
  is_owner_listing: boolean;
  status: PropertyStatus;
  verification_level: VerificationLevel;
  is_featured: boolean;
  featured_until: string | null;
  rejection_reason: string | null;
  duplicate_flag: boolean;
  views_count: number;
  closed_via: ClosedVia | null;
  closed_at: string | null;
  cover_path: string | null;
  created_at: string;
  updated_at: string;
}

export interface PropertyMedia {
  id: string;
  property_id: string;
  kind: 'image' | 'video';
  path: string;
  position: number;
  created_at: string;
}

export interface PropertyDocument {
  id: string;
  property_id: string;
  doc_type: DocumentType;
  path: string;
  title_number: string | null;
  status: 'pending' | 'approved' | 'rejected';
  reviewer_note: string | null;
  created_at: string;
}

export interface AvailabilitySlot {
  id: string;
  property_id: string;
  weekday: number; // 0 = الأحد
  start_time: string; // "16:00"
  end_time: string;
}

export interface Appointment {
  id: string;
  property_id: string;
  client_id: string;
  owner_id: string;
  scheduled_at: string;
  proposed_at: string | null;
  status: AppointmentStatus;
  note: string | null;
  created_at: string;
}

export interface Conversation {
  id: string;
  property_id: string;
  client_id: string;
  owner_id: string;
  last_message: string | null;
  last_message_at: string | null;
  created_at: string;
}

export interface Message {
  id: string;
  conversation_id: string;
  sender_id: string;
  kind: 'text' | 'image';
  body: string | null;
  media_path: string | null;
  read_at: string | null;
  created_at: string;
}

export interface DealFollowup {
  id: string;
  property_id: string;
  client_id: string;
  answer: 'via_app' | 'yes' | 'no' | null;
  answered_at: string | null;
  created_at: string;
}

export interface PropertyFilters {
  listing_type?: ListingType;
  property_type?: PropertyType;
  city?: string;
  district?: string;
  min_price?: number;
  max_price?: number;
  min_bedrooms?: number;
  verified_only?: boolean;
  search?: string;
}
