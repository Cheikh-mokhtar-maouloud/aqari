import { WEEKDAYS, type AvailabilitySlot } from '@aqari/shared';
import { Ionicons } from '@expo/vector-icons';
import { useLocalSearchParams } from 'expo-router';
import { useEffect, useState } from 'react';
import { Alert, Pressable, Text, View } from 'react-native';
import { Button, Card, Chip, Muted, Screen, styles } from '@/components/ui';
import { errorMessage, supabase } from '@/lib/supabase';
import { colors } from '@/lib/theme';

const HOURS = Array.from({ length: 15 }, (_, i) => i + 8); // 08:00 → 22:00
const hh = (h: number) => `${String(h).padStart(2, '0')}:00`;

type Draft = { weekday: number; start: number; end: number };

/** المالك يحدد الأيام والساعات التي يستقبل فيها الزوار */
export default function Availability() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const [rows, setRows] = useState<Draft[]>([]);
  const [day, setDay] = useState(6);
  const [start, setStart] = useState(16);
  const [end, setEnd] = useState(19);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    supabase
      .from('availability_slots')
      .select('*')
      .eq('property_id', id)
      .then(({ data }) =>
        setRows(
          ((data as AvailabilitySlot[]) ?? []).map((s) => ({
            weekday: s.weekday,
            start: Number(s.start_time.slice(0, 2)),
            end: Number(s.end_time.slice(0, 2)),
          })),
        ),
      );
  }, [id]);

  function add() {
    if (end <= start) return Alert.alert('', 'ساعة النهاية يجب أن تكون بعد ساعة البداية');
    setRows([...rows, { weekday: day, start, end }].sort((a, b) => a.weekday - b.weekday || a.start - b.start));
  }

  function addEveryDay() {
    const extra = [0, 1, 2, 3, 4, 6].map((d) => ({ weekday: d, start, end }));
    setRows([...rows, ...extra].sort((a, b) => a.weekday - b.weekday || a.start - b.start));
  }

  async function save() {
    setSaving(true);
    try {
      const del = await supabase.from('availability_slots').delete().eq('property_id', id);
      if (del.error) throw del.error;
      if (rows.length) {
        const ins = await supabase
          .from('availability_slots')
          .insert(rows.map((r) => ({ property_id: id, weekday: r.weekday, start_time: hh(r.start), end_time: hh(r.end) })));
        if (ins.error) throw ins.error;
      }
      Alert.alert('تم الحفظ', 'سيختار الزبائن مواعيدهم ضمن هذه الأوقات.');
    } catch (e) {
      Alert.alert('خطأ', errorMessage(e));
    } finally {
      setSaving(false);
    }
  }

  return (
    <Screen>
      <Muted>حدد متى يمكن للزبائن زيارة العقار. إذا لم تحدد شيئاً سيقترح عليهم التطبيق أوقاتاً عامة وتؤكدها أنت.</Muted>
      <Card>
        <Text style={{ fontWeight: '800' }}>اليوم</Text>
        <View style={styles.wrap}>
          {WEEKDAYS.map((w, i) => (
            <Chip key={w} label={w} selected={day === i} onPress={() => setDay(i)} />
          ))}
        </View>
        <Text style={{ fontWeight: '800' }}>من</Text>
        <View style={styles.wrap}>
          {HOURS.map((h) => (
            <Chip key={h} label={hh(h)} selected={start === h} onPress={() => setStart(h)} />
          ))}
        </View>
        <Text style={{ fontWeight: '800' }}>إلى</Text>
        <View style={styles.wrap}>
          {HOURS.map((h) => (
            <Chip key={h} label={hh(h)} selected={end === h} onPress={() => setEnd(h)} />
          ))}
        </View>
        <View style={{ flexDirection: 'row', gap: 8 }}>
          <Button title="إضافة" icon="add" variant="outline" style={{ flex: 1 }} onPress={add} />
          <Button title="كل الأيام عدا الجمعة" variant="ghost" style={{ flex: 1 }} onPress={addEveryDay} />
        </View>
      </Card>

      {rows.map((r, i) => (
        <View key={i} style={{ flexDirection: 'row', alignItems: 'center', gap: 10, backgroundColor: '#fff', padding: 12, borderRadius: 12 }}>
          <Ionicons name="time-outline" size={20} color={colors.primary} />
          <Text style={{ flex: 1, fontWeight: '700' }}>
            {WEEKDAYS[r.weekday]}: {hh(r.start)} — {hh(r.end)}
          </Text>
          <Pressable onPress={() => setRows(rows.filter((_, j) => j !== i))} hitSlop={8}>
            <Ionicons name="trash-outline" size={20} color={colors.danger} />
          </Pressable>
        </View>
      ))}

      <Button title="حفظ الأوقات" onPress={save} loading={saving} />
    </Screen>
  );
}
