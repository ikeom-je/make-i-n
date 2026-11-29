import { list } from './util.js';

const ACCENTS = 4;

function visualHtml(item, ctx) {
  const entry = ctx.mediaEntry(item.image);
  if (entry?.kind !== 'image' || !entry.file) return '<div class="tl-visual is-empty" aria-hidden="true"></div>';
  return `<div class="tl-visual fit-${ctx.esc(entry.fit ?? 'cover')}"><img src="${ctx.esc(ctx.mediaUrl(item.image))}" alt="${ctx.esc(ctx.t(item.org))}" loading="lazy"></div>`;
}

function itemHtml(item, i, ctx, variant, withVisual) {
  const bullets = list(item.items).map((b) => `<li>${ctx.tx(b)}</li>`).join('');
  // rows は1画面に5件以上収めるため、箇条書きではなく横並びのチップにする。
  const chips = variant === 'keywords' || variant === 'rows';
  const points = bullets ? `<ul class="${chips ? 'tl-keywords' : 'tl-points'}">${bullets}</ul>` : '';
  return `<article class="tl-item accent-${i % ACCENTS}${item.highlight ? ' is-highlight' : ''}">
  ${withVisual ? visualHtml(item, ctx) : ''}
  <div class="tl-period">${ctx.tx(item.period)}</div>
  <div class="tl-body">
    <h3 class="tl-org">${ctx.tx(item.org)}${item.badge ? ` <span class="tl-badge">${ctx.tx(item.badge)}</span>` : ''}</h3>
    ${item.title ? `<p class="tl-title">${ctx.tx(item.title)}</p>` : ''}
    ${points}
  </div>
</article>`;
}

function itemsOf(p) {
  return list(p.items).slice(0, p.limit ?? undefined);
}

const MIN = 0.05;

// "4:3" → 1.33。極端・不正な値は 16:9 に戻す(Infinity が PPTX の XML に出ると壊れたファイルになる)。
function parseRatio(value) {
  const [aw, ah] = String(value ?? '').split(':').map(Number);
  const r = aw / ah;
  return Number.isFinite(r) && r >= 0.05 && r <= 20 ? r : 16 / 9;
}

// PPTX の画像。元画像の縦横比は media の aspectRatio で受け取る(pptxgenjs の sizing は元寸法を要するため)。
function addVisual(slide, kit, ctx, item, box) {
  const entry = ctx.mediaEntry(item.image);
  // HTML と同じく画像スロットだけを使う(kit.imagePath は動画のポスターも返すため)。
  const path = entry?.kind === 'image' ? kit.imagePath(item.image) : null;
  if (!path) {
    slide.addShape(kit.pres.ShapeType.roundRect, { ...box, rectRadius: 0.06, fill: { color: 'F1F3F4' }, line: { color: 'F1F3F4' } });
    return;
  }
  const ratio = parseRatio(entry.aspectRatio);
  const fit = entry.fit ?? 'cover';
  if (fit === 'contain') {
    slide.addShape(kit.pres.ShapeType.roundRect, { ...box, rectRadius: 0.06, fill: { color: 'FFFFFF' }, line: { color: kit.colors.line, width: 0.75 } });
  }
  const pad = fit === 'contain' ? Math.min(0.12, box.w * 0.15, box.h * 0.15) : 0;
  const inner = { x: box.x + pad, y: box.y + pad, w: Math.max(MIN, box.w - pad * 2), h: Math.max(MIN, box.h - pad * 2) };
  slide.addImage({ path, ...inner, w: inner.h * ratio, h: inner.h, x: inner.x, sizing: { type: fit, w: inner.w, h: inner.h } });
}

export default {
  name: 'career-timeline',
  description: '経歴タイムライン。rows(行)/ cards(カード)/ axis(横軸)/ keywords(キーワードのチップ。短時間の LT 向け)。項目の image に media スロットを書くと画像を添える',
  variants: ['rows', 'cards', 'axis', 'keywords'],
  props: {
    items: { required: true, description: 'timeline 配列。各項目は {period, org, title, badge, items, highlight, image}' },
    heading: {},
    limit: { description: '先頭から何件出すか(30秒版などで短縮)' },
  },
  defaults: { items: '$.timeline', heading: { ja: '経歴', en: 'Career' } },

  render(p, ctx, section) {
    const items = itemsOf(p);
    const withVisual = items.some((it) => it.image);
    return `${p.heading ? `<h2 class="section-heading">${ctx.tx(p.heading)}</h2>` : ''}
<div class="timeline count-${items.length}${withVisual ? ' has-visual' : ''}">${items.map((it, i) => itemHtml(it, i, ctx, section.variant, withVisual)).join('')}</div>`;
  },

  pptx(slide, p, ctx, kit, section) {
    kit.addBar(slide);
    kit.text(slide, p.heading, { x: 0.6, y: 0.35, w: 12, h: 0.6, fontSize: 28, bold: true });
    const items = itemsOf(p);
    const withVisual = items.some((it) => it.image);
    const accents = [kit.colors.blue, kit.colors.red, kit.colors.yellow, kit.colors.green];
    const n = Math.max(items.length, 1);
    if (section.variant === 'rows') {
      const rowH = Math.max(0.3, Math.min(1.25, 6.1 / n));
      items.forEach((it, i) => {
        const y = 1.2 + i * rowH;
        const accent = accents[i % ACCENTS];
        slide.addShape(kit.pres.ShapeType.rect, { x: 0.6, y: y + 0.05, w: 0.06, h: Math.max(MIN, rowH - 0.2), fill: { color: accent }, line: { color: accent } });
        kit.text(slide, it.period, { x: 0.8, y, w: 1.8, h: 0.4, fontSize: 14, bold: true, color: it.highlight ? kit.colors.blue : kit.colors.sub });
        let x = 2.6;
        if (withVisual) {
          const vh = Math.max(MIN, rowH - 0.2);
          addVisual(slide, kit, ctx, it, { x, y: y + 0.05, w: vh * 16 / 9, h: vh });
          x += vh * 16 / 9 + 0.25;
        }
        const head = ctx.t(it.org) + (it.badge ? `  [${ctx.t(it.badge)}]` : '') + (it.title ? `  — ${ctx.t(it.title)}` : '');
        kit.text(slide, head, { x, y, w: 12.7 - x, h: 0.4, fontSize: 14, bold: true, color: it.highlight ? kit.colors.blue : kit.colors.text });
        kit.text(slide, list(it.items).map((b) => ctx.t(b)).join('  ·  '), { x, y: y + 0.42, w: 12.7 - x, h: Math.max(MIN, rowH - 0.5), fontSize: 11, valign: 'top', color: kit.colors.sub });
      });
      return;
    }
    const gap = 0.15;
    const colW = (kit.w - 1.2 - gap * (n - 1)) / n;
    const top = 1.2;
    const visualH = withVisual ? Math.min(1.5, (colW - 0.3) * 9 / 16) : 0;
    items.forEach((it, i) => {
      const x = 0.6 + i * (colW + gap);
      const accent = accents[i % ACCENTS];
      slide.addShape(kit.pres.ShapeType.roundRect, {
        x, y: top, w: colW, h: 5.8, rectRadius: 0.08,
        fill: { color: it.highlight ? 'E8F0FE' : kit.colors.soft }, line: { color: it.highlight ? kit.colors.blue : kit.colors.line, width: it.highlight ? 2 : 1 },
      });
      slide.addShape(kit.pres.ShapeType.rect, { x: x + 0.15, y: top + 0.12, w: colW - 0.3, h: 0.06, fill: { color: accent }, line: { color: accent } });
      let y = top + 0.3;
      if (withVisual) {
        addVisual(slide, kit, ctx, it, { x: x + 0.15, y, w: colW - 0.3, h: visualH });
        y += visualH + 0.15;
      }
      kit.text(slide, it.period, { x: x + 0.15, y, w: colW - 0.3, h: 0.35, fontSize: 13, bold: true, color: it.highlight ? kit.colors.blue : kit.colors.sub });
      kit.text(slide, it.org, { x: x + 0.15, y: y + 0.4, w: colW - 0.3, h: 0.75, fontSize: 15, bold: true, valign: 'top', color: it.highlight ? kit.colors.blue : kit.colors.text });
      const sep = section.variant === 'keywords' ? '#' : '・';
      const body = [it.badge ? `★ ${ctx.t(it.badge)}` : null, it.title ? ctx.t(it.title) : null, ...list(it.items).map((b) => `${sep}${ctx.t(b)}`)].filter(Boolean).join('\n');
      kit.text(slide, body, { x: x + 0.15, y: y + 1.2, w: colW - 0.3, h: top + 5.7 - (y + 1.2), fontSize: 10.5, valign: 'top', color: kit.colors.text });
    });
  },
};
