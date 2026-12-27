import { Loader2 } from 'lucide-react';
import { cn } from '@/lib/utils';

export function LoadingSpinner({
  className,
  iconClassName,
}: {
  className?: string;
  iconClassName?: string;
}) {
  return (
    <div
      className={cn('flex items-center justify-center text-muted-foreground', className)}
      role="status"
      aria-live="polite"
    >
      <Loader2 className={cn('h-8 w-8 animate-spin', iconClassName)} aria-hidden />
      <span className="sr-only">Loading</span>
    </div>
  );
}
