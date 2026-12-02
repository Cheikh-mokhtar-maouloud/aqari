import { router } from 'expo-router';
import type { Session } from '@supabase/supabase-js';

/** يوجّه الزائر لتسجيل الدخول قبل الإجراءات التي تحتاج حساباً */
export function requireAuth(session: Session | null): boolean {
  if (!session) {
    router.push('/login');
    return false;
  }
  return true;
}
