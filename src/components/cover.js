import { addImageCover, fitFontSize, list, mediaVisual } from './util.js';

const MAX_IMAGES = 6;

function slotsOf(p) {
  return list(p.images).filter((s) => typeof s === 'string' && s).slice(0, MAX_IMAGES);
}

// HTML と PPTX で同じ割り付けにするため、列数は CSS の auto-fit に任せずここで決める。
function gridOf(n) {
  if (n <= 2) return { cols: Math.max(n, 1), rows: 1 };
  return { cols: Math.ceil(n / 2), rows: 2 };
}

export default {
  name: 'cover',
  description: '扉: 大きな見出しと、後に続く話題に関連する画像を並べる',
  variants: ['collage', 'plain'],
  props: {
    heading: {},
    lead: { description: '見出しの下に出す一文' },
    images: { description: `画像・動画スロットの一覧(最大 ${MAX_IMAGES} 枚。collage のみ。PPTX では動画はポスター画像)` },
  },
  defaults: { heading: { ja: 'Introduction', en: 'Introduction' } },

  render(p, ctx, section) {
    const slots = section.variant === 'collage' ? slotsOf(p) : [];
    const { cols } = gridOf(slots.length);
    const collage = slots.length
      ? `<div class="cover-collage cols-${cols}">${slots.map((s) => `<figure class="cover-tile">${mediaVisual(s, ctx)}</figure>`).join('')}</div>`
      : '';
    return `<div class="cover-wrap${collage ? ' has-collage' : ''}">
  <div class="cover-text">
    <div class="g-bar" aria-hidden="true"><i></i><i></i><i></i><i></i></div>
    <h1 class="cover-heading">${ctx.tx(p.heading)}</h1>
    ${p.lead ? `<p class="cover-lead">${ctx.tx(p.lead)}</p>` : ''}
  </div>
  ${collage}
</div>`;
  },

  pptx(slide, p, ctx, kit, section) {
    kit.addBar(slide);
    const slots = section.variant === 'collage' ? slotsOf(p) : [];
    const textW = slots.length ? 4.6 : kit.w - 1.6;
    kit.text(slide, p.heading, { x: 0.8, y: 2.3, w: textW, h: 1.5, fontSize: fitFontSize(ctx.t(p.heading), textW, 54), bold: true, valign: 'bottom', fit: 'shrink' });
    kit.text(slide, p.lead, { x: 0.8, y: 4.0, w: textW, h: 1.2, fontSize: 20, color: kit.colors.sub, valign: 'top', fit: 'shrink' });
    if (!slots.length) return;
    const { cols, rows } = gridOf(slots.length);
    // 1段のときは枠が縦に伸びすぎないよう、HTML と同じく高さを抑えて中央に置く。
    const areaH = rows === 1 ? 3.2 : kit.h - 1.6;
    const area = { x: 5.8, y: (kit.h - areaH) / 2, w: kit.w - 5.8 - 0.6, h: areaH };
    const gap = 0.15;
    const w = (area.w - gap * (cols - 1)) / cols;
    const h = (area.h - gap * (rows - 1)) / rows;
    slots.forEach((slot, i) => {
      const box = { x: area.x + (i % cols) * (w + gap), y: area.y + Math.floor(i / cols) * (h + gap), w, h };
      if (!addImageCover(slide, kit, ctx, slot, box, { allowPoster: true })) {
        slide.addShape(kit.pres.ShapeType.roundRect, { ...box, rectRadius: 0.06, fill: { color: kit.colors.soft }, line: { color: kit.colors.line, dashType: 'dash' } });
      }
    });
  },
};
