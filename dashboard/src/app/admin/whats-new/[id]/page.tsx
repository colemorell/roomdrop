'use client';

import { useParams, useRouter } from 'next/navigation';
import { useEffect, useRef, useState } from 'react';
import { collection, doc, getDoc, deleteField, serverTimestamp, setDoc } from 'firebase/firestore';
import { getDownloadURL, ref as storageRef, uploadBytesResumable } from 'firebase/storage';
import { COLLECTIONS } from '@roomdrop/shared';
import type { WhatsNewArticleSection, WhatsNewDoc } from '@roomdrop/shared';
import { httpsCallable } from 'firebase/functions';
import { getDbClient, getFunctionsClient, getStorageClient } from '@/lib/firebaseClient';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { ArrowLeft, Plus, Trash2, Upload } from 'lucide-react';
import Link from 'next/link';

function newDocId() {
  return doc(collection(getDbClient(), COLLECTIONS.whatsNew)).id;
}

export default function AnnouncementEditorPage() {
  const params = useParams<{ id: string }>();
  const router = useRouter();
  const isNew = params.id === 'new';

  const [docId] = useState(() => (isNew ? newDocId() : params.id));

  const [title, setTitle] = useState('');
  const [cardBody, setCardBody] = useState('');
  const [imageUrl, setImageUrl] = useState('');
  const [imagePreview, setImagePreview] = useState('');
  const [sections, setSections] = useState<WhatsNewArticleSection[]>([{ heading: '', body: '' }]);
  const [ctaLabel, setCtaLabel] = useState('');
  const [ctaUrl, setCtaUrl] = useState('');
  const [sortIndex, setSortIndex] = useState(0);
  const [published, setPublished] = useState(false);

  const [aiBrief, setAiBrief] = useState('');
  const [aiBusy, setAiBusy] = useState(false);
  const [aiErr, setAiErr] = useState<string | null>(null);
  const [aiNotes, setAiNotes] = useState<string | null>(null);

  const [uploadProgress, setUploadProgress] = useState<number | null>(null);
  const [saving, setSaving] = useState(false);
  const [msg, setMsg] = useState<{ text: string; error?: boolean } | null>(null);
  const [loadingDoc, setLoadingDoc] = useState(!isNew);

  const fileInputRef = useRef<HTMLInputElement>(null);

  useEffect(() => {
    if (isNew) return;
    void (async () => {
      try {
        const snap = await getDoc(doc(getDbClient(), COLLECTIONS.whatsNew, params.id));
        if (snap.exists()) {
          const d = snap.data() as WhatsNewDoc;
          setTitle(d.title ?? '');
          setCardBody(d.cardBody ?? '');
          setImageUrl(d.imageUrl ?? '');
          setImagePreview(d.imageUrl ?? '');
          setSections(d.articleSections?.length ? d.articleSections : [{ heading: '', body: '' }]);
          setCtaLabel(d.ctaLabel ?? '');
          setCtaUrl(d.ctaUrl ?? '');
          setSortIndex(d.sortIndex ?? 0);
          setPublished(d.published ?? false);
        }
      } finally {
        setLoadingDoc(false);
      }
    })();
  }, [isNew, params.id]);

  async function handleImageChange(e: React.ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0];
    if (!file) return;

    setImagePreview(URL.createObjectURL(file));
    setUploadProgress(0);

    const safeName = file.name.replace(/[^\w.\-]+/g, '_');
    const path = `announcements/${docId}/${Date.now()}_${safeName}`;
    const sRef = storageRef(getStorageClient(), path);
    const task = uploadBytesResumable(sRef, file);

    task.on(
      'state_changed',
      (snap) => {
        setUploadProgress(Math.round((snap.bytesTransferred / snap.totalBytes) * 100));
      },
      (uploadError) => {
        const code =
          uploadError && typeof uploadError === 'object' && 'code' in uploadError
            ? String((uploadError as { code?: string }).code)
            : '';
        const detail =
          uploadError instanceof Error
            ? uploadError.message
            : String(uploadError ?? 'Unknown error');
        setMsg({
          text:
            code === 'storage/unauthorized'
              ? 'You do not have permission to upload images.'
              : `Image upload failed${code ? ` (${code})` : ''}: ${detail}`,
          error: true,
        });
        setUploadProgress(null);
      },
      async () => {
        try {
          const url = await getDownloadURL(task.snapshot.ref);
          setImageUrl(url);
          setUploadProgress(null);
        } catch (e: unknown) {
          setMsg({
            text: `Upload finished but could not get download URL: ${e instanceof Error ? e.message : String(e)}`,
            error: true,
          });
          setUploadProgress(null);
        }
      }
    );
  }

  function addSection() {
    setSections((prev) => [...prev, { heading: '', body: '' }]);
  }

  function removeSection(index: number) {
    setSections((prev) => prev.filter((_, i) => i !== index));
  }

  function updateSection(index: number, field: keyof WhatsNewArticleSection, value: string) {
    setSections((prev) => prev.map((s, i) => (i === index ? { ...s, [field]: value } : s)));
  }

  const generateWithAi = async () => {
    setAiErr(null);
    setAiNotes(null);
    const raw = aiBrief.trim();
    if (!raw) {
      setAiErr('Describe what’s new (bullet points or a paragraph).');
      return;
    }
    setAiBusy(true);
    try {
      const fn = httpsCallable<
        { brief: string },
        {
          title: string;
          cardBody: string;
          articleSections: WhatsNewArticleSection[];
          ctaLabel: string;
          ctaUrl: string;
          sortIndex: number;
          notes?: string;
        }
      >(getFunctionsClient(), 'generateWhatsNewDraft');
      const res = await fn({ brief: raw });
      const data = res.data;
      setTitle(data.title ?? '');
      setCardBody(data.cardBody ?? '');
      setSections(
        data.articleSections?.length ? data.articleSections : [{ heading: '', body: '' }]
      );
      setCtaLabel(data.ctaLabel ?? '');
      setCtaUrl(data.ctaUrl ?? '');
      setSortIndex(typeof data.sortIndex === 'number' ? data.sortIndex : 0);
      setAiNotes(typeof data.notes === 'string' && data.notes.trim() ? data.notes.trim() : null);
      setMsg({ text: 'Fields filled from AI. Upload a hero image, then review and save.' });
    } catch (e: unknown) {
      const msg =
        e &&
        typeof e === 'object' &&
        'message' in e &&
        typeof (e as { message: unknown }).message === 'string'
          ? (e as { message: string }).message
          : e instanceof Error
            ? e.message
            : 'Draft could not be generated.';
      setAiErr(msg);
    } finally {
      setAiBusy(false);
    }
  };

  async function handleSave() {
    setMsg(null);
    if (!title.trim()) {
      setMsg({ text: 'Title is required.', error: true });
      return;
    }
    if (!cardBody.trim()) {
      setMsg({ text: 'Card preview body is required.', error: true });
      return;
    }
    if (!imageUrl) {
      setMsg({ text: 'Upload an image first.', error: true });
      return;
    }
    if (ctaUrl && !ctaUrl.startsWith('https://')) {
      setMsg({ text: 'CTA URL must start with https://', error: true });
      return;
    }
    const filteredSections = sections.filter((s) => s.body.trim());
    if (!filteredSections.length) {
      setMsg({ text: 'Add at least one article section with body text.', error: true });
      return;
    }

    setSaving(true);
    try {
      const payload = {
        title: title.trim(),
        cardBody: cardBody.trim(),
        imageUrl,
        articleSections: filteredSections,
        sortIndex,
        published,
        updatedAt: serverTimestamp(),
        ctaLabel: ctaLabel.trim() || deleteField(),
        ctaUrl: ctaUrl.trim() || deleteField(),
      };

      await setDoc(
        doc(getDbClient(), COLLECTIONS.whatsNew, docId),
        isNew ? { ...payload, createdAt: serverTimestamp() } : payload,
        { merge: true }
      );

      setMsg({ text: isNew ? 'Announcement created.' : 'Saved.' });
      if (isNew) router.replace(`/admin/whats-new/${docId}`);
    } catch (e: unknown) {
      setMsg({ text: e instanceof Error ? e.message : 'Save failed.', error: true });
    } finally {
      setSaving(false);
    }
  }

  if (loadingDoc) {
    return (
      <div className="mx-auto max-w-2xl space-y-4 animate-pulse">
        <div className="h-6 w-48 rounded bg-muted" />
        <div className="h-40 rounded-xl bg-muted" />
        <div className="h-10 rounded bg-muted" />
        <div className="h-10 rounded bg-muted" />
      </div>
    );
  }

  return (
    <div className="mx-auto min-h-0 max-w-2xl space-y-6">
      <header className="flex items-center gap-3">
        <Button asChild variant="ghost" size="icon" className="size-9 shrink-0 rounded-full">
          <Link href="/admin/whats-new">
            <ArrowLeft className="size-4" />
          </Link>
        </Button>
        <div>
          <h1 className="text-xl font-bold tracking-tight text-foreground">
            {isNew ? 'New announcement' : 'Edit announcement'}
          </h1>
          <p className="text-xs text-muted-foreground font-mono">{docId}</p>
        </div>
      </header>

      <section className="space-y-3 rounded-xl border border-border bg-card p-4">
        <div>
          <h2 className="text-sm font-medium text-foreground">Generate with AI</h2>
          <p className="text-xs text-muted-foreground">
            Paste a rough brief (what changed, tone, links). Fills card copy, article sections,
            optional CTA, and sort index. You still upload the hero image below.
          </p>
        </div>
        <div className="space-y-1.5">
          <Label htmlFor="wn-ai-brief">Brief</Label>
          <textarea
            id="wn-ai-brief"
            value={aiBrief}
            onChange={(e) => setAiBrief(e.target.value)}
            placeholder="e.g. We added three new dorms; runners can now pick up from the north lobby"
            rows={5}
            className="w-full resize-y rounded-md border border-input bg-background px-3 py-2 text-sm ring-offset-background placeholder:text-muted-foreground focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2"
          />
        </div>
        {aiErr && <p className="text-sm text-destructive">{aiErr}</p>}
        {aiNotes && <p className="text-xs text-muted-foreground">{aiNotes}</p>}
        <Button
          type="button"
          variant="secondary"
          className="rounded-full"
          disabled={aiBusy}
          onClick={() => void generateWithAi()}
        >
          {aiBusy ? 'Generating…' : 'Generate with AI'}
        </Button>
      </section>

      <section className="space-y-3 rounded-xl border border-border bg-card p-4">
        <h2 className="text-sm font-medium text-foreground">Hero image</h2>
        <div
          className="relative flex h-48 cursor-pointer items-center justify-center overflow-hidden rounded-lg border-2 border-dashed border-border bg-muted transition-colors hover:border-muted-foreground/50"
          onClick={() => fileInputRef.current?.click()}
        >
          {imagePreview ? (
            <img
              src={imagePreview}
              alt="Preview"
              className="absolute inset-0 h-full w-full object-cover"
            />
          ) : (
            <div className="flex flex-col items-center gap-2 text-muted-foreground">
              <Upload className="size-6" />
              <span className="text-sm">Click to upload image</span>
            </div>
          )}
          {uploadProgress !== null && (
            <div className="absolute inset-0 flex items-center justify-center bg-background/70">
              <div className="w-48 space-y-1">
                <div className="h-1.5 overflow-hidden rounded-full bg-muted">
                  <div
                    className="h-full rounded-full bg-primary transition-all"
                    style={{ width: `${uploadProgress}%` }}
                  />
                </div>
                <p className="text-center text-xs text-muted-foreground">{uploadProgress}%</p>
              </div>
            </div>
          )}
        </div>
        <input
          ref={fileInputRef}
          type="file"
          accept="image/*"
          className="hidden"
          onChange={handleImageChange}
        />
        {imageUrl && uploadProgress === null && (
          <p className="truncate text-xs text-muted-foreground">{imageUrl}</p>
        )}
      </section>

      <section className="space-y-4 rounded-xl border border-border bg-card p-4">
        <h2 className="text-sm font-medium text-foreground">Card</h2>
        <div className="space-y-1.5">
          <Label htmlFor="wn-title">Title</Label>
          <Input
            id="wn-title"
            value={title}
            onChange={(e) => setTitle(e.target.value)}
            placeholder="New campus pilot"
          />
        </div>
        <div className="space-y-1.5">
          <Label htmlFor="wn-cardbody">Card preview (one sentence)</Label>
          <Input
            id="wn-cardbody"
            value={cardBody}
            onChange={(e) => setCardBody(e.target.value)}
            placeholder="We're live for students — starting with every on-campus residence hall."
          />
        </div>
      </section>

      <section className="space-y-4 rounded-xl border border-border bg-card p-4">
        <div className="flex items-center justify-between">
          <h2 className="text-sm font-medium text-foreground">Article sections</h2>
          <Button
            type="button"
            size="sm"
            variant="ghost"
            className="rounded-full"
            onClick={addSection}
          >
            <Plus className="mr-1 size-3.5" />
            Add section
          </Button>
        </div>

        {sections.map((section, i) => (
          <div key={i} className="space-y-2 rounded-lg border border-border p-3">
            <div className="flex items-center justify-between">
              <span className="text-xs font-medium text-muted-foreground">Section {i + 1}</span>
              {sections.length > 1 && (
                <button
                  type="button"
                  onClick={() => removeSection(i)}
                  className="text-muted-foreground transition-colors hover:text-destructive"
                >
                  <Trash2 className="size-3.5" />
                </button>
              )}
            </div>
            <div className="space-y-1.5">
              <Label htmlFor={`wn-heading-${i}`}>Heading</Label>
              <Input
                id={`wn-heading-${i}`}
                value={section.heading}
                onChange={(e) => updateSection(i, 'heading', e.target.value)}
                placeholder="What this means for you"
              />
            </div>
            <div className="space-y-1.5">
              <Label htmlFor={`wn-body-${i}`}>Body</Label>
              <textarea
                id={`wn-body-${i}`}
                value={section.body}
                onChange={(e) => updateSection(i, 'body', e.target.value)}
                placeholder="Write the paragraph text here…"
                rows={4}
                className="w-full resize-none rounded-md border border-input bg-background px-3 py-2 text-sm ring-offset-background placeholder:text-muted-foreground focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2"
              />
            </div>
          </div>
        ))}
      </section>

      <section className="space-y-4 rounded-xl border border-border bg-card p-4">
        <div>
          <h2 className="text-sm font-medium text-foreground">CTA button</h2>
          <p className="text-xs text-muted-foreground">
            Optional. Shown at the bottom of the article.
          </p>
        </div>
        <div className="space-y-1.5">
          <Label htmlFor="wn-cta-label">Button label</Label>
          <Input
            id="wn-cta-label"
            value={ctaLabel}
            onChange={(e) => setCtaLabel(e.target.value)}
            placeholder="Learn more"
          />
        </div>
        <div className="space-y-1.5">
          <Label htmlFor="wn-cta-url">External URL (https://)</Label>
          <Input
            id="wn-cta-url"
            type="url"
            value={ctaUrl}
            onChange={(e) => setCtaUrl(e.target.value)}
            placeholder="https://example.com/campus"
          />
        </div>
      </section>

      <section className="space-y-4 rounded-xl border border-border bg-card p-4">
        <h2 className="text-sm font-medium text-foreground">Settings</h2>
        <div className="flex items-center gap-3">
          <div className="space-y-1.5 flex-1">
            <Label htmlFor="wn-sort">Sort index</Label>
            <Input
              id="wn-sort"
              type="number"
              value={sortIndex}
              onChange={(e) => setSortIndex(Number(e.target.value))}
              className="w-28"
            />
          </div>
        </div>
        <label className="flex cursor-pointer items-center gap-3">
          <div
            className={`relative h-6 w-11 rounded-full transition-colors ${published ? 'bg-emerald-500' : 'bg-muted'}`}
            onClick={() => setPublished((v) => !v)}
          >
            <div
              className={`absolute top-0.5 h-5 w-5 rounded-full bg-white shadow transition-transform ${published ? 'translate-x-5' : 'translate-x-0.5'}`}
            />
          </div>
          <span className="text-sm font-medium text-foreground">
            {published ? 'Published — visible in iOS app' : 'Draft — hidden from iOS app'}
          </span>
        </label>
      </section>

      {msg && (
        <p className={`text-sm ${msg.error ? 'text-destructive' : 'text-muted-foreground'}`}>
          {msg.text}
        </p>
      )}

      <div className="flex gap-3 pb-8">
        <Button
          type="button"
          className="rounded-full btn-cta"
          onClick={handleSave}
          disabled={saving || uploadProgress !== null}
        >
          {saving ? 'Saving…' : isNew ? 'Create announcement' : 'Save changes'}
        </Button>
        <Button asChild variant="ghost" className="rounded-full">
          <Link href="/admin/whats-new">Cancel</Link>
        </Button>
      </div>
    </div>
  );
}
