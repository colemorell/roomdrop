import type { Metadata } from 'next';
import { PhoneAuthPage } from '@/components/phone-auth-page';

export const metadata: Metadata = {
  title: 'Sign in',
};

export default function LoginPage() {
  return <PhoneAuthPage mode="signin" />;
}
