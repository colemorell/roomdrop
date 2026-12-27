import * as fs from 'fs';
import * as path from 'path';
import Handlebars from 'handlebars';
import { Resend } from 'resend';

export const DROP_REQUEST_FEE_USD = 3.99;

const FROM = 'RoomDrop <no-reply@roomdrop.example.com>';

let compiledTemplate: Handlebars.TemplateDelegate | undefined;

function getCompiledTemplate(): Handlebars.TemplateDelegate {
  if (compiledTemplate) return compiledTemplate;
  const templatePath = path.join(__dirname, '../email-templates/roomdrop-email-template.html');
  const raw = fs.readFileSync(templatePath, 'utf8');
  compiledTemplate = Handlebars.compile(raw);
  return compiledTemplate;
}

export function firstNameFromDisplay(displayName: string | undefined): string {
  const t = displayName?.trim() ?? '';
  if (!t) return '';
  return t.split(/\s+/)[0] ?? '';
}

export type DropRequestEmailPayload = {
  to: string;
  firstName: string;
  orderId: string;
  sessionId: string;
  twilioNumberE164: string;
  reservedUntilIso: string;
  dropBuildingLabel?: string;
};

export async function sendDropRequestConfirmationEmail(
  payload: DropRequestEmailPayload
): Promise<void> {
  const apiKey = process.env.RESEND_API_KEY;
  if (!apiKey) {
    console.warn('sendDropRequestConfirmationEmail: RESEND_API_KEY not set, skipping email');
    return;
  }

  const { to, firstName, orderId, reservedUntilIso, dropBuildingLabel } = payload;

  const title =
    firstName.length > 0 ? `We got your drop request, ${firstName}` : 'We got your drop request';

  const subject = title;
  const preheader = `Order ${orderId} · $${DROP_REQUEST_FEE_USD.toFixed(2)} drop fee · Tap for details`;

  let reservedDisplay: string;
  try {
    reservedDisplay = new Date(reservedUntilIso).toLocaleString('en-US', {
      weekday: 'long',
      month: 'long',
      day: 'numeric',
      year: 'numeric',
      hour: 'numeric',
      minute: '2-digit',
      timeZone: 'America/Los_Angeles',
      timeZoneName: 'short',
    });
  } catch {
    reservedDisplay = reservedUntilIso;
  }

  const locationLine = dropBuildingLabel?.trim()
    ? dropBuildingLabel.trim()
    : 'Campus (add your building in the app if you haven’t yet)';

  const sections = [
    {
      badge: 'ORDER',
      title: 'Order details',
      body: [
        `<strong>Order ID</strong><br>${escapeHtml(orderId)}`,
        `<strong>Drop location</strong><br>${escapeHtml(locationLine)}`,
        `<strong>Line reserved until</strong><br>${escapeHtml(reservedDisplay)}`,
        `<strong>Drop fee</strong><br>$${DROP_REQUEST_FEE_USD.toFixed(2)} + any tip you leave your runner. Your card shows a temporary hold until the drop is delivered.`,
      ].join('<br><br>'),
    },
  ];

  const html = getCompiledTemplate()({
    subject,
    preheader,
    eyebrow: 'DROP REQUEST',
    title,
    subtitle: 'Here’s a quick summary of your drop.',
    button: {
      url: 'https://roomdrop.example.com',
      text: 'Open RoomDrop',
    },
    sections,
    year: new Date().getFullYear(),
  });

  const resend = new Resend(apiKey);
  const { error } = await resend.emails.send({
    from: FROM,
    to: [to],
    subject,
    html,
  });

  if (error) {
    console.error('sendDropRequestConfirmationEmail: Resend error', error);
    throw new Error(error.message);
  }
}

function escapeHtml(s: string): string {
  return s
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}
