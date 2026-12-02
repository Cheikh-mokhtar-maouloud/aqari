"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { isUuid } from "@aqari/shared";
import { createClient, requireAdmin } from "@/lib/supabase/server";

async function admin() {
  const { supabase, isAdmin } = await requireAdmin();
  if (!isAdmin) throw new Error("غير مسموح");
  return supabase;
}

const str = (f: FormData, k: string, max = 500) => {
  const v = f.get(k);
  return typeof v === "string" && v.trim() ? v.trim().slice(0, max) : null;
};

/** يقبل فقط معرّفاً صحيحاً (UUID) */
const idOf = (f: FormData) => {
  const v = str(f, "id");
  if (!isUuid(v)) throw new Error("معرّف غير صالح");
  return v;
};

/** يقبل فقط قيمة من قائمة محددة */
function oneOf<T extends string>(f: FormData, k: string, allowed: readonly T[]): T {
  const v = str(f, k);
  if (!v || !(allowed as readonly string[]).includes(v)) throw new Error("قيمة غير صالحة");
  return v as T;
}

export async function signOut() {
  const supabase = await createClient();
  await supabase.auth.signOut();
  redirect("/admin/login");
}

// ---------- الإعلانات ----------
export async function publishListing(form: FormData) {
  const supabase = await admin();
  const id = idOf(form);
  const { error } = await supabase.from("properties").update({ status: "published", rejection_reason: null, duplicate_flag: false }).eq("id", id);
  if (error) throw error;
  revalidatePath("/admin", "layout");
}

export async function rejectListing(form: FormData) {
  const supabase = await admin();
  const id = idOf(form);
  const reason = str(form, "reason", 300) ?? "الإعلان لا يستوفي الشروط";
  const { error } = await supabase.from("properties").update({ status: "rejected", rejection_reason: reason }).eq("id", id);
  if (error) throw error;
  revalidatePath("/admin", "layout");
}

export async function setVerificationLevel(form: FormData) {
  const supabase = await admin();
  const id = idOf(form);
  const level = Number(oneOf(form, "level", ["0", "1", "2", "3"] as const));
  const { error } = await supabase.from("properties").update({ verification_level: level }).eq("id", id);
  if (error) throw error;
  revalidatePath("/admin", "layout");
}

export async function featureListing(form: FormData) {
  const supabase = await admin();
  const id = idOf(form);
  const days = Number(oneOf(form, "days", ["0", "7", "15", "30"] as const));
  const until = days > 0 ? new Date(Date.now() + days * 86400_000).toISOString() : null;
  const { error } = await supabase.from("properties").update({ is_featured: days > 0, featured_until: until }).eq("id", id);
  if (error) throw error;
  revalidatePath("/admin", "layout");
}

export async function archiveListing(form: FormData) {
  const supabase = await admin();
  const { error } = await supabase.from("properties").update({ status: "archived" }).eq("id", idOf(form));
  if (error) throw error;
  revalidatePath("/admin", "layout");
}

export async function reviewDocument(form: FormData) {
  const supabase = await admin();
  const { error } = await supabase
    .from("property_documents")
    .update({ status: oneOf(form, "status", ["approved", "rejected"] as const), reviewer_note: str(form, "note") })
    .eq("id", idOf(form));
  if (error) throw error;
  revalidatePath("/admin", "layout");
}

// ---------- الهويات ----------
export async function reviewIdentity(form: FormData) {
  const supabase = await admin();
  const { error } = await supabase
    .from("identity_verifications")
    .update({ status: oneOf(form, "status", ["verified", "rejected"] as const), reviewer_note: str(form, "note") })
    .eq("id", idOf(form));
  if (error) throw error;
  revalidatePath("/admin", "layout");
}

// ---------- المستخدمون ----------
export async function setBlocked(form: FormData) {
  const supabase = await admin();
  const { error } = await supabase.from("profiles").update({ is_blocked: oneOf(form, "blocked", ["true", "false"] as const) === "true" }).eq("id", idOf(form));
  if (error) throw error;
  revalidatePath("/admin/users");
}

export async function setRole(form: FormData) {
  const supabase = await admin();
  const { error } = await supabase.from("profiles").update({ role: oneOf(form, "role", ["client", "owner", "agent", "admin"] as const) }).eq("id", idOf(form));
  if (error) throw error;
  revalidatePath("/admin/users");
}

// ---------- الصفقات ----------
export async function setClosedVia(form: FormData) {
  const supabase = await admin();
  const { error } = await supabase.from("properties").update({ closed_via: oneOf(form, "closed_via", ["app", "outside", "unknown"] as const) }).eq("id", idOf(form));
  if (error) throw error;
  revalidatePath("/admin/deals");
}
