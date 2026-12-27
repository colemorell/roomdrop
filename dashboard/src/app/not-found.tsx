import Link from 'next/link';

export default function NotFound() {
  return (
    <div className="flex min-h-[50vh] flex-col items-center justify-center gap-4 px-6 text-center">
      <h1 className="text-xl font-semibold text-foreground">Page not found</h1>
      <p className="max-w-sm text-sm text-muted-foreground">
        This URL isn&apos;t a RoomDrop dashboard page. Use Home or Sign in, or check the address for
        typos.
      </p>
      <div className="flex flex-wrap items-center justify-center gap-4 text-sm font-medium">
        <Link href="/" className="text-primary underline underline-offset-4 hover:no-underline">
          Home
        </Link>
        <Link
          href="/login"
          className="text-primary underline underline-offset-4 hover:no-underline"
        >
          Sign in
        </Link>
      </div>
    </div>
  );
}
