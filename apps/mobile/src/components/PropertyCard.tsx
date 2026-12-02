import {
  CURRENCY_LABEL,
  LISTING_TYPES,
  PROPERTY_STATUSES,
  PROPERTY_TYPES,
  RENT_PERIODS,
  formatPrice,
  type Property,
} from '@aqari/shared';
import { Ionicons } from '@expo/vector-icons';
import { Image } from 'expo-image';
import { router } from 'expo-router';
import { Pressable, StyleSheet, Text, View } from 'react-native';
import { publicMediaUrl } from '@/lib/media';
import { colors, radius, space } from '@/lib/theme';
import { VerificationBadge } from './ui';

export function priceLabel(p: Pick<Property, 'price' | 'listing_type' | 'rent_period'>) {
  const base = `${formatPrice(p.price)} ${CURRENCY_LABEL}`;
  return p.listing_type === 'rent' && p.rent_period ? `${base} / ${RENT_PERIODS[p.rent_period]}` : base;
}

export function PropertyCard({ property, showStatus }: { property: Property; showStatus?: boolean }) {
  const p = property;
  const cover = publicMediaUrl(p.cover_path);
  return (
    <Pressable onPress={() => router.push(`/property/${p.id}`)} style={({ pressed }) => [styles.card, pressed && { opacity: 0.9 }]}>
      <View>
        {cover ? (
          <Image source={cover} style={styles.image} contentFit="cover" transition={200} />
        ) : (
          <View style={[styles.image, { alignItems: 'center', justifyContent: 'center' }]}>
            <Ionicons name="image-outline" size={40} color={colors.border} />
          </View>
        )}
        <View style={styles.topRow}>
          <View style={[styles.tag, { backgroundColor: p.listing_type === 'sale' ? colors.primary : colors.accent }]}>
            <Text style={styles.tagText}>{LISTING_TYPES[p.listing_type]}</Text>
          </View>
          {p.is_featured && (!p.featured_until || new Date(p.featured_until) > new Date()) && (
            <View style={[styles.tag, { backgroundColor: '#111' }]}>
              <Text style={styles.tagText}>⭐ مميز</Text>
            </View>
          )}
          {showStatus && (
            <View style={[styles.tag, { backgroundColor: '#fff' }]}>
              <Text style={[styles.tagText, { color: colors.text }]}>{PROPERTY_STATUSES[p.status]}</Text>
            </View>
          )}
        </View>
      </View>
      <View style={{ padding: space(3), gap: space(1.5) }}>
        <Text style={styles.price}>{priceLabel(p)}</Text>
        <Text style={styles.title} numberOfLines={1}>
          {p.title}
        </Text>
        <View style={styles.row}>
          <Ionicons name="location-outline" size={14} color={colors.muted} />
          <Text style={styles.muted} numberOfLines={1}>
            {[p.neighborhood, p.district, p.city].filter(Boolean).join('، ')}
          </Text>
        </View>
        <View style={[styles.row, { gap: space(3) }]}>
          <Text style={styles.meta}>{PROPERTY_TYPES[p.property_type]}</Text>
          {p.bedrooms != null && <Meta icon="bed-outline" text={`${p.bedrooms} غرف`} />}
          {p.bathrooms != null && <Meta icon="water-outline" text={`${p.bathrooms} حمام`} />}
          {(p.land_area ?? p.built_area) != null && <Meta icon="resize-outline" text={`${p.land_area ?? p.built_area} م²`} />}
        </View>
        <VerificationBadge level={p.verification_level} />
      </View>
    </Pressable>
  );
}

function Meta({ icon, text }: { icon: 'bed-outline' | 'water-outline' | 'resize-outline'; text: string }) {
  return (
    <View style={styles.row}>
      <Ionicons name={icon} size={14} color={colors.muted} />
      <Text style={styles.meta}>{text}</Text>
    </View>
  );
}

const styles = StyleSheet.create({
  card: { backgroundColor: colors.card, borderRadius: radius.lg, overflow: 'hidden', borderWidth: 1, borderColor: colors.border },
  image: { width: '100%', aspectRatio: 16 / 10, backgroundColor: colors.primarySoft },
  topRow: { position: 'absolute', top: space(3), start: space(3), flexDirection: 'row', gap: space(2) },
  tag: { paddingHorizontal: 10, paddingVertical: 4, borderRadius: radius.pill },
  tagText: { color: '#fff', fontWeight: '700', fontSize: 12 },
  price: { fontSize: 18, fontWeight: '800', color: colors.primaryDark },
  title: { fontSize: 15, fontWeight: '700', color: colors.text },
  row: { flexDirection: 'row', alignItems: 'center', gap: 4, flexWrap: 'wrap' },
  muted: { color: colors.muted, fontSize: 13, flexShrink: 1 },
  meta: { color: colors.muted, fontSize: 12, fontWeight: '600' },
});
