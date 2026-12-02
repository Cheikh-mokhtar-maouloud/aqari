import * as Location from 'expo-location';
import { useState } from 'react';
import { Alert, View } from 'react-native';
import MapView, { Marker, type Region } from 'react-native-maps';
import { colors, radius } from '@/lib/theme';
import { Button, Muted } from './ui';

// مركز نواكشوط كنقطة بداية
const NOUAKCHOTT: Region = { latitude: 18.0858, longitude: -15.9785, latitudeDelta: 0.12, longitudeDelta: 0.12 };

export function LocationPicker({
  latitude,
  longitude,
  onChange,
}: {
  latitude?: number | null;
  longitude?: number | null;
  onChange: (lat: number, lng: number) => void;
}) {
  const [loading, setLoading] = useState(false);
  const has = latitude != null && longitude != null;
  const [region, setRegion] = useState<Region>(
    has ? { latitude: latitude!, longitude: longitude!, latitudeDelta: 0.01, longitudeDelta: 0.01 } : NOUAKCHOTT,
  );

  async function useMyLocation() {
    setLoading(true);
    try {
      const { status } = await Location.requestForegroundPermissionsAsync();
      if (status !== 'granted') {
        Alert.alert('الموقع', 'اسمح للتطبيق باستعمال الموقع، أو حرّك الدبوس على الخريطة يدوياً');
        return;
      }
      const pos = await Location.getCurrentPositionAsync({ accuracy: Location.Accuracy.High });
      const r = { latitude: pos.coords.latitude, longitude: pos.coords.longitude, latitudeDelta: 0.005, longitudeDelta: 0.005 };
      setRegion(r);
      onChange(r.latitude, r.longitude);
    } finally {
      setLoading(false);
    }
  }

  return (
    <View style={{ gap: 8 }}>
      <View style={{ height: 260, borderRadius: radius.md, overflow: 'hidden', borderWidth: 1, borderColor: colors.border }}>
        <MapView
          style={{ flex: 1 }}
          region={region}
          onRegionChangeComplete={setRegion}
          onPress={(e) => onChange(e.nativeEvent.coordinate.latitude, e.nativeEvent.coordinate.longitude)}
        >
          {has && (
            <Marker
              draggable
              coordinate={{ latitude: latitude!, longitude: longitude! }}
              onDragEnd={(e) => onChange(e.nativeEvent.coordinate.latitude, e.nativeEvent.coordinate.longitude)}
              pinColor={colors.primary}
            />
          )}
        </MapView>
      </View>
      <Muted>اضغط على الخريطة لوضع الدبوس في مكان العقار بالضبط، أو استعمل موقعك إذا كنت عند العقار الآن.</Muted>
      <Button title="أنا عند العقار الآن — استعمل موقعي" icon="locate" variant="outline" onPress={useMyLocation} loading={loading} />
    </View>
  );
}

export function StaticMap({ latitude, longitude }: { latitude: number; longitude: number }) {
  return (
    <View style={{ height: 200, borderRadius: radius.md, overflow: 'hidden' }}>
      <MapView
        style={{ flex: 1 }}
        initialRegion={{ latitude, longitude, latitudeDelta: 0.01, longitudeDelta: 0.01 }}
        scrollEnabled={false}
        zoomEnabled={false}
      >
        <Marker coordinate={{ latitude, longitude }} pinColor={colors.primary} />
      </MapView>
    </View>
  );
}
