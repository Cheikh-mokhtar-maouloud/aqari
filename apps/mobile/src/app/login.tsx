import { mauritanianPhoneSchema, toE164 } from '@aqari/shared';
import { useState } from 'react';
import { Text, View } from 'react-native';
import { Button, Field, Input, Muted, Screen } from '@/components/ui';
import { errorMessage, supabase } from '@/lib/supabase';
import { colors } from '@/lib/theme';

/** الدخول برقم الهاتف + رمز يصل عبر SMS (لا كلمات سر) */
export default function Login() {
  const [phone, setPhone] = useState('');
  const [code, setCode] = useState('');
  const [sentTo, setSentTo] = useState<string | null>(null);
  const [error, setError] = useState<string | undefined>();
  const [loading, setLoading] = useState(false);

  async function sendCode() {
    setError(undefined);
    const parsed = mauritanianPhoneSchema.safeParse(phone);
    if (!parsed.success) return setError(parsed.error.issues[0].message);
    setLoading(true);
    const e164 = toE164(parsed.data);
    const { error } = await supabase.auth.signInWithOtp({ phone: e164 });
    setLoading(false);
    if (error) return setError(errorMessage(error));
    setSentTo(e164);
  }

  async function verify() {
    if (!sentTo) return;
    setError(undefined);
    setLoading(true);
    const { error } = await supabase.auth.verifyOtp({ phone: sentTo, token: code.trim(), type: 'sms' });
    setLoading(false);
    if (error) setError('الرمز غير صحيح أو انتهت صلاحيته');
    // عند النجاح يتحول التطبيق تلقائياً (الحارس في _layout)
  }

  return (
    <Screen>
      <View style={{ alignItems: 'center', paddingVertical: 24, gap: 6 }}>
        <Text style={{ fontSize: 34, fontWeight: '900', color: colors.primary }}>عقاري</Text>
        <Muted>منازل وأراضٍ للبيع والكراء، موثّقة وقريبة منك</Muted>
      </View>

      {!sentTo ? (
        <>
          <Field label="رقم الهاتف" error={error}>
            <View style={{ flexDirection: 'row', gap: 8, alignItems: 'center' }}>
              <Input style={{ flex: 1 }} value={phone} onChangeText={setPhone} keyboardType="phone-pad" placeholder="22 33 44 55" maxLength={14} invalid={!!error} />
              <Text style={{ fontWeight: '700', color: colors.muted }}>222+</Text>
            </View>
          </Field>
          <Button title="أرسل رمز التحقق" onPress={sendCode} loading={loading} />
        </>
      ) : (
        <>
          <Muted>أرسلنا رمزاً من 6 أرقام إلى {sentTo}</Muted>
          <Field label="رمز التحقق" error={error}>
            <Input value={code} onChangeText={setCode} keyboardType="number-pad" maxLength={6} placeholder="••••••" style={{ fontSize: 22, letterSpacing: 8, textAlign: 'center' }} />
          </Field>
          <Button title="تأكيد" onPress={verify} loading={loading} disabled={code.length < 6} />
          <Button title="تغيير الرقم" variant="ghost" onPress={() => { setSentTo(null); setCode(''); }} />
        </>
      )}
    </Screen>
  );
}
