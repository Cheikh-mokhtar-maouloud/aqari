import { CITIES, LISTING_TYPES, NOUAKCHOTT_DISTRICTS, PROPERTY_TYPES, type PropertyFilters } from '@aqari/shared';
import { Ionicons } from '@expo/vector-icons';
import { router } from 'expo-router';
import { useState } from 'react';
import { Pressable, Text, View } from 'react-native';
import { Button, Chip, ChipGroup, Field, NumberInput, Screen, Stepper, styles } from '@/components/ui';
import { setFilters, useFilters } from '@/lib/filters';
import { colors } from '@/lib/theme';

export default function Filters() {
  const current = useFilters();
  const [f, setF] = useState<PropertyFilters>(current);
  const set = (patch: Partial<PropertyFilters>) => setF({ ...f, ...patch });

  return (
    <Screen>
      <Field label="العملية">
        <ChipGroup options={LISTING_TYPES} value={f.listing_type} onChange={(v) => set({ listing_type: f.listing_type === v ? undefined : v })} />
      </Field>
      <Field label="نوع العقار">
        <ChipGroup options={PROPERTY_TYPES} value={f.property_type} onChange={(v) => set({ property_type: f.property_type === v ? undefined : v })} />
      </Field>
      <Field label="المدينة">
        <View style={styles.wrap}>
          {CITIES.map((c) => (
            <Chip key={c} label={c} selected={f.city === c} onPress={() => set({ city: f.city === c ? undefined : c, district: undefined })} />
          ))}
        </View>
      </Field>
      {f.city === 'نواكشوط' && (
        <Field label="المقاطعة">
          <View style={styles.wrap}>
            {NOUAKCHOTT_DISTRICTS.map((d) => (
              <Chip key={d} label={d} selected={f.district === d} onPress={() => set({ district: f.district === d ? undefined : d })} />
            ))}
          </View>
        </Field>
      )}
      <View style={{ flexDirection: 'row', gap: 12 }}>
        <View style={{ flex: 1 }}>
          <Field label="أقل سعر">
            <NumberInput value={f.min_price} onChange={(v) => set({ min_price: v ?? undefined })} placeholder="0" />
          </Field>
        </View>
        <View style={{ flex: 1 }}>
          <Field label="أعلى سعر">
            <NumberInput value={f.max_price} onChange={(v) => set({ max_price: v ?? undefined })} placeholder="بدون حد" />
          </Field>
        </View>
      </View>
      {f.property_type !== 'land' && (
        <Field label="عدد الغرف (على الأقل)">
          <Stepper value={f.min_bedrooms} onChange={(v) => set({ min_bedrooms: v || undefined })} />
        </Field>
      )}
      <Pressable onPress={() => set({ verified_only: !f.verified_only })} style={{ flexDirection: 'row', gap: 10, alignItems: 'center' }}>
        <Ionicons name={f.verified_only ? 'checkbox' : 'square-outline'} size={24} color={colors.primary} />
        <Text style={{ fontWeight: '700' }}>العقارات ذات الوثائق المُراجَعة فقط</Text>
      </Pressable>

      <Button
        title="عرض النتائج"
        onPress={() => {
          setFilters({ ...f, search: current.search });
          router.back();
        }}
      />
      <Button title="مسح الكل" variant="ghost" onPress={() => setF({})} />
    </Screen>
  );
}
