import { FieldDef, contains, field } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import TextAreaField from '@cardstack/base/text-area';

// One order email as content, and the two forms Resend sends it in: a plain-text
// part and a branded HTML part. Order builds the content once per email, so the
// two parts never say different things.

export interface OrderEmail {
  // the first line a mail app shows next to the subject
  preview: string;
  headline: string;
  paras: string[];
  // a bulleted list under the paragraphs (the signs a customer asked to change)
  list?: string[];
  button?: { label: string; href: string };
  // the signs, then (on a receipt) the money lines ending in the total, then facts like the address
  summary?: {
    order: string;
    label?: string;
    items: EmailItem[];
    totals?: [string, string][];
    rows: [string, string][];
  };
  // a small line under the button
  note?: string;
  footer: string;
}

export interface EmailItem {
  text: string;
  // the content id of the sign's picture, sent with the email as an inline attachment
  image?: string;
  // the line's price, and its unit price under the name ("$13.00 each")
  price?: string;
  each?: string;
}

export function emailText(e: OrderEmail) {
  let parts = [...e.paras];
  if (e.list?.length) parts.push(e.list.map((x) => `- ${x}`).join('\n'));
  if (e.summary) {
    parts.push(
      [
        e.summary.label ?? `Order ${e.summary.order}`,
        ...e.summary.items.map(
          (x) =>
            `- ${x.text}${x.price ? `: ${x.price}` : ''}${x.each ? ` (${x.each})` : ''}`,
        ),
      ].join('\n'),
    );
    if (e.summary.totals?.length)
      parts.push(e.summary.totals.map(([k, v]) => `${k}: ${v}`).join('\n'));
    parts.push(e.summary.rows.map(([k, v]) => `${k}: ${v}`).join('\n'));
  }
  if (e.button) parts.push(`${e.button.label}: ${e.button.href}`);
  if (e.note) parts.push(e.note);
  parts.push(e.footer, 'Tactile');
  return parts.join('\n\n');
}

const ESCAPES: Record<string, string> = {
  '&': '&amp;',
  '<': '&lt;',
  '>': '&gt;',
  '"': '&quot;',
  "'": '&#39;',
};
// every order value (sign names, notes, address) goes through this before it reaches the HTML
export const esc = (v: unknown) =>
  String(v ?? '').replace(/[&<>"']/g, (c) => ESCAPES[c]);
const br = (v: string) => esc(v).replace(/\n/g, '<br>');

// Mail apps don't read CSS variables or web fonts reliably, so the shop theme's
// values (Theme/tactile.json) are copied here, each with a web-safe fallback.
const INK = '#121417';
const MUTED_INK = '#5D6168';
const PAPER = '#F6F5F2';
const LINE = '#E6E4DF';
const SANS = "Inter, -apple-system, 'Segoe UI', Helvetica, Arial, sans-serif";
const DISPLAY =
  "'Bricolage Grotesque', Inter, -apple-system, 'Segoe UI', Helvetica, Arial, sans-serif";
const MONO = "'IBM Plex Mono', Menlo, Consolas, monospace";

export function emailHtml(e: OrderEmail) {
  let item = (x: EmailItem) =>
    `<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="margin:0 0 8px;"><tr>` +
    (x.image
      ? `<td valign="middle" width="84" style="padding:0 12px 0 0;width:72px;"><img src="cid:${esc(x.image)}" width="72" alt="" style="display:block;width:72px;height:auto;border:0;"></td>`
      : '') +
    `<td valign="middle" style="font-family:${SANS};font-size:15px;line-height:1.45;color:${INK};">${esc(x.text)}` +
    (x.each
      ? `<br><span class="muted" style="font-size:13px;color:${MUTED_INK};">${esc(x.each)}</span>`
      : '') +
    `</td>` +
    (x.price
      ? `<td valign="middle" align="right" style="padding:0 0 0 12px;white-space:nowrap;font-family:${SANS};font-size:15px;line-height:1.45;color:${INK};font-variant-numeric:tabular-nums;">${esc(x.price)}</td>`
      : '') +
    `</tr></table>`;
  let totals = (rows: [string, string][]) =>
    `<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" class="rule" style="margin-top:8px;border-top:1px solid ${LINE};">` +
    rows
      .map(([k, v], i) => {
        let last = i === rows.length - 1;
        let weight = last
          ? 'font-weight:700;font-size:15px;'
          : 'font-size:14px;';
        return (
          `<tr><td style="padding:${last ? '10px' : '8px'} 12px 0 0;font-family:${SANS};${weight}line-height:1.45;color:${INK};">${esc(k)}</td>` +
          `<td align="right" style="padding:${last ? '10px' : '8px'} 0 0;white-space:nowrap;font-family:${SANS};${weight}line-height:1.45;color:${INK};font-variant-numeric:tabular-nums;">${esc(v)}</td></tr>`
        );
      })
      .join('') +
    `</table>`;
  let p = (text: string) =>
    `<p style="margin:0 0 14px;font-family:${SANS};font-size:15px;line-height:1.55;color:${INK};">${br(text)}</p>`;
  let list = e.list?.length
    ? `<ul style="margin:0 0 14px;padding:0 0 0 20px;font-family:${SANS};font-size:15px;line-height:1.55;color:${INK};">${e.list.map((x) => `<li style="margin:0 0 4px;">${br(x)}</li>`).join('')}</ul>`
    : '';
  let button = e.button
    ? `<table role="presentation" cellpadding="0" cellspacing="0" border="0" style="margin:8px 0 18px;"><tr><td class="btn" bgcolor="${INK}" style="border-radius:10px;background:${INK};">` +
      `<a href="${esc(e.button.href)}" class="btn-a" style="display:inline-block;padding:13px 24px;font-family:${SANS};font-size:15px;font-weight:600;line-height:1;color:#FFFFFF;text-decoration:none;border-radius:10px;">${esc(e.button.label)}</a>` +
      `</td></tr></table>`
    : '';
  let summary = e.summary
    ? `<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" class="panel" bgcolor="${PAPER}" style="margin:6px 0 18px;background:${PAPER};border-radius:10px;"><tr><td style="padding:16px 18px;">` +
      `<p class="muted" style="margin:0 0 8px;font-family:${MONO};font-size:12px;font-weight:600;letter-spacing:0.06em;text-transform:uppercase;color:${MUTED_INK};">${esc(e.summary.label ?? `Order ${e.summary.order}`)}</p>` +
      e.summary.items.map(item).join('') +
      (e.summary.totals?.length ? totals(e.summary.totals) : '') +
      (e.summary.rows.length
        ? `<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" class="rule" style="margin-top:12px;border-top:1px solid ${LINE};">` +
          e.summary.rows
            .map(
              ([k, v]) =>
                `<tr><td class="muted" valign="top" style="padding:10px 12px 0 0;width:120px;font-family:${SANS};font-size:13px;line-height:1.45;color:${MUTED_INK};">${esc(k)}</td>` +
                `<td valign="top" style="padding:10px 0 0;font-family:${SANS};font-size:14px;line-height:1.45;color:${INK};">${br(v)}</td></tr>`,
            )
            .join('') +
          `</table>`
        : '') +
      `</td></tr></table>`
    : '';
  let note = e.note
    ? `<p class="muted" style="margin:0 0 14px;font-family:${SANS};font-size:13px;line-height:1.45;color:${MUTED_INK};">${br(e.note)}</p>`
    : '';
  return `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="light dark"><meta name="supported-color-schemes" content="light dark">
<title>${esc(e.headline)}</title>
<style>
@media (prefers-color-scheme: dark) {
  .page { background:#0B0C0E !important; }
  .card { background:#17191C !important; border-color:#2A2D31 !important; }
  .card p, .card li, .card td, .card h1, .brand { color:#F2F1EE !important; }
  .muted, .card .muted { color:#A5A9B0 !important; }
  .rule { border-color:#2A2D31 !important; }
  .panel { background:#202327 !important; }
  .btn { background:#F2F1EE !important; }
  .card .btn-a { color:#121417 !important; }
}
@media (max-width: 620px) { .pad { padding:24px 20px !important; } }
</style></head>
<body class="page" style="margin:0;padding:0;background:${PAPER};">
<div style="display:none;max-height:0;overflow:hidden;opacity:0;">${esc(e.preview)}</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" class="page" bgcolor="${PAPER}" style="background:${PAPER};"><tr><td align="center" style="padding:24px 12px;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="max-width:600px;">
<tr><td style="padding:0 4px 14px;"><span class="brand" style="font-family:${DISPLAY};font-size:20px;font-weight:800;letter-spacing:-0.01em;color:${INK};">Tactile</span></td></tr>
<tr><td class="card pad" bgcolor="#FFFFFF" style="background:#FFFFFF;border:1px solid ${LINE};border-radius:14px;padding:32px 36px;">
<h1 style="margin:0 0 16px;font-family:${DISPLAY};font-size:26px;font-weight:800;line-height:1.15;letter-spacing:-0.01em;color:${INK};">${esc(e.headline)}</h1>
${e.paras.map(p).join('')}${list}${summary}${button}${note}
<p class="muted rule" style="margin:18px 0 0;padding-top:16px;border-top:1px solid ${LINE};font-family:${SANS};font-size:13px;line-height:1.45;color:${MUTED_INK};">${br(e.footer)}</p>
</td></tr>
<tr><td class="muted" style="padding:14px 4px 0;font-family:${SANS};font-size:12px;line-height:1.45;color:${MUTED_INK};">Tactile · ADA signs, made to order</td></tr>
</table></td></tr></table>
</body></html>`;
}

// The sign picture as a PNG for email (see the shop's ada/sign-png): one copy, drawn
// by the back office for orders and by the shopper's browser for a price request.
export { pngOf } from '../ada/sign-png';

// A sign picture sent with an order or price email as an inline image, in the shape
// Resend's attachments take; the email's HTML shows it as cid:<content_id>.
export class EmailImage extends FieldDef {
  static displayName = 'Email Image';
  @field content = contains(TextAreaField);
  @field filename = contains(StringField);
  @field content_id = contains(StringField);
}
