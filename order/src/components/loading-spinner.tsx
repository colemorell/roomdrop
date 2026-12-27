import { cn } from '@/lib/utils';

export function LoadingSpinner({
  size = 20,
  iconClassName,
}: {
  size?: number;
  iconClassName?: string;
}) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 20 20"
      fill="none"
      aria-label="Loading"
      className={cn('animate-spin', iconClassName)}
    >
      <circle cx="10" cy="10" r="8" stroke="currentColor" strokeOpacity="0.2" strokeWidth="2.5" />
      <path d="M10 2a8 8 0 0 1 8 8" stroke="currentColor" strokeWidth="2.5" strokeLinecap="round" />
    </svg>
  );
}
