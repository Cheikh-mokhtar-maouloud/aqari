import { STORAGE_BUCKETS } from '@aqari/shared';
import { ImageManipulator, SaveFormat } from 'expo-image-manipulator';
import { supabase } from './supabase';

export function publicMediaUrl(path: string | null | undefined): string | undefined {
  if (!path) return undefined;
  return supabase.storage.from(STORAGE_BUCKETS.media).getPublicUrl(path).data.publicUrl;
}

export async function signedUrl(bucket: string, path: string, seconds = 3600): Promise<string | undefined> {
  const { data } = await supabase.storage.from(bucket).createSignedUrl(path, seconds);
  return data?.signedUrl;
}

function extFrom(uri: string, mime?: string | null): string {
  const fromUri = uri.split('?')[0].split('.').pop();
  if (fromUri && fromUri.length <= 5) return fromUri.toLowerCase();
  if (mime?.includes('/')) return mime.split('/')[1];
  return 'bin';
}

const MAX_WIDTH = 1600;

/**
 * يعيد ترميز الصورة قبل رفعها: يحذف بيانات EXIF المخفية (موقع GPS الذي التُقطت فيه الصورة،
 * نوع الهاتف، التاريخ) ويصغّر الصور الكبيرة. بدون هذا قد تكشف صورة في المحادثة عنوان بيت الزبون.
 */
async function sanitizeImage(uri: string): Promise<{ uri: string; mimeType: string }> {
  let ref = await ImageManipulator.manipulate(uri).renderAsync();
  if (ref.width > MAX_WIDTH) {
    ref = await ImageManipulator.manipulate(uri).resize({ width: MAX_WIDTH }).renderAsync();
  }
  const out = await ref.saveAsync({ format: SaveFormat.JPEG, compress: 0.8 });
  return { uri: out.uri, mimeType: 'image/jpeg' };
}

/** يرفع ملفاً محلياً (صورة أو فيديو) إلى التخزين ويعيد مساره */
export async function uploadFile(params: {
  bucket: string;
  folder: string; // يجب أن يبدأ بمعرّف المستخدم (أو معرّف المحادثة لصور المحادثة)
  uri: string;
  mimeType?: string | null;
}): Promise<string> {
  let { uri, mimeType } = params;
  const { bucket, folder } = params;
  if (!mimeType || mimeType.startsWith('image/')) {
    ({ uri, mimeType } = await sanitizeImage(uri));
  }
  const ext = extFrom(uri, mimeType);
  const path = `${folder}/${Date.now()}-${Math.random().toString(36).slice(2, 8)}.${ext}`;
  const body = await (await fetch(uri)).arrayBuffer();
  const { error } = await supabase.storage.from(bucket).upload(path, body, {
    contentType: mimeType ?? undefined,
    upsert: false,
  });
  if (error) throw error;
  return path;
}
