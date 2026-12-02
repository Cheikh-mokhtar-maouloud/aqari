import { Ionicons } from '@expo/vector-icons';
import { Tabs } from 'expo-router/tabs';
import { canList, useAuth } from '@/lib/auth';
import { colors } from '@/lib/theme';

export default function TabsLayout() {
  const { profile } = useAuth();
  const lister = canList(profile);

  return (
    <Tabs
      screenOptions={{
        tabBarActiveTintColor: colors.primary,
        tabBarInactiveTintColor: colors.muted,
        headerTitleStyle: { fontWeight: '800' },
        tabBarLabelStyle: { fontWeight: '700', fontSize: 11 },
      }}
    >
      <Tabs.Screen
        name="index"
        options={{ title: 'البحث', headerShown: false, tabBarIcon: ({ color, size }) => <Ionicons name="search" color={color as string} size={size} /> }}
      />
      <Tabs.Screen
        name="favorites"
        options={{ title: 'المفضلة', tabBarIcon: ({ color, size }) => <Ionicons name="heart-outline" color={color as string} size={size} /> }}
      />
      <Tabs.Screen
        name="my-listings"
        options={{
          title: 'إعلاناتي',
          href: lister ? undefined : null,
          tabBarIcon: ({ color, size }) => <Ionicons name="add-circle" color={color as string} size={size + 4} />,
        }}
      />
      <Tabs.Screen
        name="messages"
        options={{ title: 'الرسائل', tabBarIcon: ({ color, size }) => <Ionicons name="chatbubbles-outline" color={color as string} size={size} /> }}
      />
      <Tabs.Screen
        name="appointments"
        options={{ title: 'المواعيد', tabBarIcon: ({ color, size }) => <Ionicons name="calendar-outline" color={color as string} size={size} /> }}
      />
      <Tabs.Screen
        name="profile"
        options={{ title: 'حسابي', tabBarIcon: ({ color, size }) => <Ionicons name="person-circle-outline" color={color as string} size={size} /> }}
      />
    </Tabs>
  );
}
