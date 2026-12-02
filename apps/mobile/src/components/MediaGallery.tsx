import type { PropertyMedia } from '@aqari/shared';
import { Image } from 'expo-image';
import { useVideoPlayer, VideoView } from 'expo-video';
import { useState } from 'react';
import { FlatList, Modal, Pressable, StyleSheet, Text, useWindowDimensions, View } from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import { publicMediaUrl } from '@/lib/media';
import { colors } from '@/lib/theme';

/** معرض صور وفيديوهات العقار: الصور قابلة للتمرير والتكبير، والفيديو يُشغَّل داخل التطبيق */
export function MediaGallery({ media }: { media: PropertyMedia[] }) {
  const { width } = useWindowDimensions();
  const [index, setIndex] = useState(0);
  const [video, setVideo] = useState<string | null>(null);
  const [zoom, setZoom] = useState<string | null>(null);

  if (media.length === 0) {
    return (
      <View style={[styles.slide, { width, alignItems: 'center', justifyContent: 'center' }]}>
        <Ionicons name="image-outline" size={48} color={colors.border} />
      </View>
    );
  }

  return (
    <View>
      <FlatList
        data={media}
        horizontal
        pagingEnabled
        keyExtractor={(m) => m.id}
        showsHorizontalScrollIndicator={false}
        onMomentumScrollEnd={(e) => setIndex(Math.round(Math.abs(e.nativeEvent.contentOffset.x) / width))}
        renderItem={({ item }) => {
          const url = publicMediaUrl(item.path)!;
          if (item.kind === 'video') {
            return (
              <Pressable onPress={() => setVideo(url)} style={[styles.slide, { width, alignItems: 'center', justifyContent: 'center', backgroundColor: '#000' }]}>
                <Ionicons name="play-circle" size={72} color="#fff" />
                <Text style={{ color: '#fff', marginTop: 6, fontWeight: '700' }}>فيديو العقار</Text>
              </Pressable>
            );
          }
          return (
            <Pressable onPress={() => setZoom(url)}>
              <Image source={url} style={[styles.slide, { width }]} contentFit="cover" transition={150} />
            </Pressable>
          );
        }}
      />
      <View style={styles.counter}>
        <Text style={{ color: '#fff', fontWeight: '700', fontSize: 12 }}>
          {index + 1} / {media.length}
        </Text>
      </View>

      <Modal visible={!!video} animationType="slide" onRequestClose={() => setVideo(null)}>
        {video && <VideoPlayerScreen url={video} onClose={() => setVideo(null)} />}
      </Modal>
      <Modal visible={!!zoom} transparent animationType="fade" onRequestClose={() => setZoom(null)}>
        <Pressable style={{ flex: 1, backgroundColor: '#000', justifyContent: 'center' }} onPress={() => setZoom(null)}>
          {zoom && <Image source={zoom} style={{ width: '100%', height: '80%' }} contentFit="contain" />}
        </Pressable>
      </Modal>
    </View>
  );
}

function VideoPlayerScreen({ url, onClose }: { url: string; onClose: () => void }) {
  const player = useVideoPlayer(url, (p) => {
    p.play();
  });
  return (
    <View style={{ flex: 1, backgroundColor: '#000', justifyContent: 'center' }}>
      <VideoView player={player} style={{ width: '100%', height: '70%' }} nativeControls contentFit="contain" />
      <Pressable onPress={onClose} style={{ position: 'absolute', top: 50, end: 20 }} hitSlop={12}>
        <Ionicons name="close-circle" size={36} color="#fff" />
      </Pressable>
    </View>
  );
}

const styles = StyleSheet.create({
  slide: { aspectRatio: 4 / 3, backgroundColor: colors.primarySoft },
  counter: { position: 'absolute', bottom: 12, end: 12, backgroundColor: 'rgba(0,0,0,0.6)', paddingHorizontal: 10, paddingVertical: 4, borderRadius: 99 },
});
