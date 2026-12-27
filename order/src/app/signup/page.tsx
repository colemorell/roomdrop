import type { Metadata } from 'next';
import { PhoneAuthPage } from '@/components/phone-auth-page';

export const metadata: Metadata = {
  title: 'Sign up',
};

export default function SignUpPage() {
  return <PhoneAuthPage mode="signup" />;
}
