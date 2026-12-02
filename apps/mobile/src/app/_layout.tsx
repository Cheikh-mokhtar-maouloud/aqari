import { Stack } from 'expo-router';
import { StatusBar } from 'expo-status-bar';
import { AuthProvider, useAuth } from '@/lib/auth';
import { colors } from '@/lib/theme';
import { Loading } from '@/components/ui';

function RootNavigator() {
  const { session, profile, loading } = useAuth();
  if (loading || (session && !profile)) return <Loading />;

  const signedIn = !!session;
  const needsOnboarding = signedIn && !profile?.full_name;

  return (
    <Stack
      screenOptions={{
        headerStyle: { backgroundColor: colors.card },
        headerTintColor: colors.text,
        headerTitleStyle: { fontWeight: '800' },
        headerBackButtonDisplayMode: 'minimal',
        contentStyle: { backgroundColor: colors.bg },
      }}
    >
      {/* الزوار يستطيعون التصفح بدون حساب، ويُطلب منهم الدخول عند الحجز أو المراسلة */}
      <Stack.Protected guard={!needsOnboarding}>
        <Stack.Screen name="(tabs)" options={{ headerShown: false }} />
        <Stack.Screen name="property/[id]/index" options={{ title: '' }} />
        <Stack.Screen name="property/[id]/book" options={{ title: 'حجز موعد زيارة' }} />
        <Stack.Screen name="filters" options={{ title: 'تصفية النتائج', presentation: 'modal' }} />
        <Stack.Screen name="terms" options={{ title: 'الشروط واتفاقية العمولة' }} />
      </Stack.Protected>

      <Stack.Protected guard={signedIn && !needsOnboarding}>
        <Stack.Screen name="property/form" options={{ title: 'إعلان عقار' }} />
        <Stack.Screen name="property/[id]/documents" options={{ title: 'وثائق الملكية' }} />
        <Stack.Screen name="property/[id]/availability" options={{ title: 'أوقات الزيارة' }} />
        <Stack.Screen name="chat/[id]" options={{ title: 'محادثة' }} />
        <Stack.Screen name="verify-identity" options={{ title: 'توثيق الهوية' }} />
      </Stack.Protected>

      <Stack.Protected guard={!signedIn}>
        <Stack.Screen name="login" options={{ title: 'تسجيل الدخول', presentation: 'modal' }} />
      </Stack.Protected>

      <Stack.Protected guard={needsOnboarding}>
        <Stack.Screen name="onboarding" options={{ title: 'إكمال الحساب', headerBackVisible: false }} />
      </Stack.Protected>
    </Stack>
  );
}

export default function RootLayout() {
  return (
    <AuthProvider>
      <StatusBar style="dark" />
      <RootNavigator />
    </AuthProvider>
  );
}
