// The toolbar icon while the vault is locked: the app icon in grey with a padlock in the corner, drawn in the
// background (OffscreenCanvas) from the packaged icon, so no second set of images ships.

/** Greys RGBA pixels in place and fades them a little, keeping transparency. */
export function greyOut(pixels: Uint8ClampedArray): Uint8ClampedArray {
  for (let i = 0; i < pixels.length; i += 4) {
    const luma = 0.299 * pixels[i]! + 0.587 * pixels[i + 1]! + 0.114 * pixels[i + 2]!;
    const grey = Math.round(luma * 0.6 + 255 * 0.25);
    pixels[i] = pixels[i + 1] = pixels[i + 2] = grey;
    pixels[i + 3] = Math.round(pixels[i + 3]! * 0.8);
  }
  return pixels;
}

/** A filled padlock in the bottom-right corner, about half the icon's size, outlined so it shows on any toolbar. */
function drawPadlock(ctx: OffscreenCanvasRenderingContext2D, size: number) {
  const s = size / 32;
  const body = { x: 15 * s, y: 18 * s, w: 15 * s, h: 12 * s };
  ctx.lineJoin = 'round';
  // shackle
  ctx.beginPath();
  ctx.arc(body.x + body.w / 2, body.y, 4.5 * s, Math.PI, 0);
  ctx.lineWidth = 5 * s;
  ctx.strokeStyle = '#ffffff';
  ctx.stroke();
  ctx.lineWidth = 2.4 * s;
  ctx.strokeStyle = '#2c2c2e';
  ctx.stroke();
  // body
  ctx.beginPath();
  ctx.roundRect(body.x, body.y, body.w, body.h, 2.5 * s);
  ctx.lineWidth = 2 * s;
  ctx.strokeStyle = '#ffffff';
  ctx.stroke();
  ctx.fillStyle = '#2c2c2e';
  ctx.fill();
}

/** The locked icon at the toolbar's sizes, or null where the browser can't draw one (the plain icon stays). */
export async function lockedIcon(iconUrl: string, sizes = [16, 32]): Promise<Record<number, ImageData> | null> {
  if (typeof OffscreenCanvas === 'undefined' || typeof createImageBitmap === 'undefined') return null;
  try {
    const bitmap = await createImageBitmap(await (await fetch(iconUrl)).blob());
    const out: Record<number, ImageData> = {};
    for (const size of sizes) {
      const canvas = new OffscreenCanvas(size, size);
      const ctx = canvas.getContext('2d');
      if (!ctx) return null;
      ctx.drawImage(bitmap, 0, 0, size, size);
      const image = ctx.getImageData(0, 0, size, size);
      greyOut(image.data);
      ctx.putImageData(image, 0, 0);
      drawPadlock(ctx, size);
      out[size] = ctx.getImageData(0, 0, size, size);
    }
    return out;
  } catch {
    return null;
  }
}
