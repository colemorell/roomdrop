import type { Metadata } from 'next';

export const metadata: Metadata = {
  title: 'Orders',
};

export default function HistoryLayout({ children }: { children: React.ReactNode }) {
  return <>{children}</>;
}
