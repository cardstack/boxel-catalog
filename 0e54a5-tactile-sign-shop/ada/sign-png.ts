// A sign's picture as a PNG for email: mail apps show neither SVG nor data: URIs,
// so a browser draws it once and the record keeps the base64. It lives in the
// shop so the shopper's browser can draw it too; the back office re-exports it
// from order-email. Answers '' when it can't (no picture, no browser, a picture that won't load).
export async function pngOf(
  src: string | null | undefined,
  size = 320,
): Promise<string> {
  if (!src || typeof document === 'undefined') return '';
  try {
    let img = new Image();
    img.src = src;
    await img.decode();
    let w = img.naturalWidth || size;
    let h = img.naturalHeight || size;
    let scale = size / Math.max(w, h);
    let canvas = document.createElement('canvas');
    canvas.width = Math.max(1, Math.round(w * scale));
    canvas.height = Math.max(1, Math.round(h * scale));
    canvas.getContext('2d')?.drawImage(img, 0, 0, canvas.width, canvas.height);
    return canvas.toDataURL('image/png').split(',')[1] ?? '';
  } catch {
    return '';
  }
}
