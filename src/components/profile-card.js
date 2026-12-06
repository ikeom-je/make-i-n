import { esc } from '../core/i18n.js';
import { addImageCover, list } from './util.js';

const LABELS = {
  interests: { ja: '好きな領域', en: 'Into' },
  hobbies: { ja: '趣味', en: 'Hobbies' },
  trends: { ja: 'いまのはやり', en: 'Lately' },
  family: { ja: '家族', en: 'Family' },
};
const PHOTO_LABEL = { ja: '顔写真', en: 'Photo' };
const GROUPS = ['interests', 'hobbies', 'trends'];
const CAREER_KEYWORDS = 2;
// 1枚の横一列に読める大きさで並べられるのは6件まで。それより多い経歴は career-timeline で見せる。
const MAX_CAREER = 6;
const ACCENTS = 4;
const MIN = 0.05;

// 所属・肩書・キャッチコピーは無い profile もあるため、defaults の参照($.role など)にはしない。
// 参照にすると、値の無い profile では talk の検証が通らなくなる。
function basicsOf(p, ctx) {
  const pick = (key) => (p[key] !== undefined ? p[key] : ctx.profile?.[key]);
  return { affiliation: pick('affiliation'), role: pick('role'), tagline: pick('tagline') };
}

// 経歴は「短い名前」でつなぐ。長い正式名は career-timeline に任せ、ここでは流れだけを見せる。
function careerOf(p, ctx) {
  return list(p.career).filter((it) => it && typeof it === 'object').slice(0, MAX_CAREER).map((it) => ({
    period: it.period,
    name: ctx.t(it.short) ? it.short : it.org,
    keywords: list(it.items).filter((k) => ctx.t(k)).slice(0, CAREER_KEYWORDS),
    highlight: Boolean(it.highlight),
  }));
}

function valuesOf(p, key, ctx) {
  return list(p[key]).filter((v) => ctx.t(v));
}

function labelOf(p, key) {
  return p.labels?.[key] ?? LABELS[key];
}

function photoHtml(slot, ctx, name) {
  const entry = ctx.mediaEntry(slot);
  if (entry?.kind === 'image' && entry.file) {
    return `<div class="pc-photo"><img src="${esc(ctx.mediaUrl(slot))}" alt="${esc(ctx.t(name))}"></div>`;
  }
  return `<div class="pc-photo is-empty" data-slot="${esc(slot)}"><span>${ctx.tx(PHOTO_LABEL)}</span></div>`;
}

export default {
  name: 'profile-card',
  description: '人物カード: 写真・名前・経歴の流れ・好きな領域・趣味・はやり・家族を1枚にまとめる',
  variants: ['default'],
  props: {
    name: { required: true },
    affiliation: { description: '省略時は profile の affiliation' },
    role: { description: '省略時は profile の role' },
    tagline: { description: '省略時は profile の tagline' },
    photo: { description: '顔写真の image スロット' },
    career: { description: `経歴(timeline と同じ形。short があれば短い名前として使う。先頭から ${MAX_CAREER} 件まで)` },
    interests: { description: '好きな領域(テキストの一覧)' },
    hobbies: { description: '趣味(テキストの一覧)' },
    trends: { description: 'いまのはやり(テキストの一覧)' },
    family: { description: '家族(テキスト)' },
    labels: { description: '見出しの差し替え({ interests, hobbies, trends, family })' },
  },
  defaults: { name: '$.name' },

  render(p, ctx) {
    const b = basicsOf(p, ctx);
    const sub = [ctx.tx(b.affiliation), ctx.tx(b.role)].filter(Boolean).join(' <span class="sep">／</span> ');
    const career = careerOf(p, ctx).map((c, i) => `<li class="pc-step accent-${i % ACCENTS}${c.highlight ? ' is-highlight' : ''}">
      <span class="pc-period">${ctx.tx(c.period)}</span><span class="pc-step-name">${ctx.tx(c.name)}</span>
      ${c.keywords.length ? `<span class="pc-step-kw">${c.keywords.map((k) => ctx.tx(k)).join(' · ')}</span>` : ''}</li>`).join('');
    const groups = GROUPS.filter((k) => valuesOf(p, k, ctx).length).map((k) => `<div class="pc-group pc-${k}">
      <h3 class="pc-label">${ctx.tx(labelOf(p, k))}</h3>
      <ul class="pc-chips">${valuesOf(p, k, ctx).map((v) => `<li>${ctx.tx(v)}</li>`).join('')}</ul></div>`).join('');
    const family = ctx.t(p.family);
    return `<div class="pc-wrap">
  <div class="pc-head">
    ${p.photo ? photoHtml(p.photo, ctx, p.name) : ''}
    <div class="pc-id">
      <h2 class="pc-name">${ctx.tx(p.name)}</h2>
      ${sub ? `<p class="pc-role">${sub}</p>` : ''}
      ${ctx.t(b.tagline) ? `<p class="pc-tagline">${ctx.tx(b.tagline)}</p>` : ''}
    </div>
  </div>
  ${career ? `<ol class="pc-career">${career}</ol>` : ''}
  ${groups ? `<div class="pc-groups">${groups}</div>` : ''}
  ${family ? `<p class="pc-family"><span class="pc-label">${ctx.tx(labelOf(p, 'family'))}</span>${ctx.tx(p.family)}</p>` : ''}
</div>`;
  },

  pptx(slide, p, ctx, kit) {
    kit.addBar(slide);
    const { colors } = kit;
    const b = basicsOf(p, ctx);
    let x = 0.6;
    if (p.photo) {
      const box = { x: 0.6, y: 0.45, w: 1.5, h: 1.5, rounding: true };
      if (!addImageCover(slide, kit, ctx, p.photo, box, { defaultRatio: 1 })) {
        slide.addShape(kit.pres.ShapeType.ellipse, { x: box.x, y: box.y, w: box.w, h: box.h, fill: { color: colors.soft }, line: { color: colors.line, dashType: 'dash' } });
      }
      x = 2.35;
    }
    const headW = kit.w - x - 0.6;
    const sub = [ctx.t(b.affiliation), ctx.t(b.role)].filter(Boolean).join(' ／ ');
    kit.text(slide, p.name, { x, y: 0.4, w: headW, h: 0.7, fontSize: 34, bold: true, fit: 'shrink' });
    kit.text(slide, sub, { x, y: 1.1, w: headW, h: 0.4, fontSize: 16, color: colors.sub, fit: 'shrink' });
    kit.text(slide, b.tagline, { x, y: 1.5, w: headW, h: 0.45, fontSize: 18, color: colors.blue, bold: true, fit: 'shrink' });

    // 段ごとに上から詰める。欠けた段の分だけ下の段を上げ、HTML の grid と同じく空白を残さない。
    let y = 2.25;
    const career = careerOf(p, ctx);
    if (career.length) {
      const bars = [colors.blue, colors.red, colors.yellow, colors.green];
      const inks = ['1967D2', 'C5221F', 'B06000', '137333'];
      const gap = 0.3;
      const w = (kit.w - 1.2 - gap * (career.length - 1)) / career.length;
      const inner = w - 0.24;
      career.forEach((c, i) => {
        const bx = 0.6 + i * (w + gap);
        const a = i % ACCENTS;
        slide.addShape(kit.pres.ShapeType.roundRect, { x: bx, y, w, h: 1.4, rectRadius: 0.08,
          fill: { color: c.highlight ? 'E8F0FE' : colors.soft }, line: { color: c.highlight ? colors.blue : colors.line } });
        // 角丸からはみ出さないよう、アクセントの帯は内側に置く(career-timeline と同じ)。
        slide.addShape(kit.pres.ShapeType.rect, { x: bx + 0.12, y: y + 0.1, w: inner, h: 0.05, fill: { color: c.highlight ? colors.blue : bars[a] }, line: { color: c.highlight ? colors.blue : bars[a] } });
        kit.text(slide, c.period, { x: bx + 0.12, y: y + 0.22, w: inner, h: 0.3, fontSize: 12, bold: true, color: inks[a], fit: 'shrink' });
        kit.text(slide, c.name, { x: bx + 0.12, y: y + 0.52, w: inner, h: 0.42, fontSize: 16, bold: true, color: c.highlight ? colors.blue : colors.text, fit: 'shrink' });
        kit.text(slide, c.keywords.map((k) => ctx.t(k)).join(' · '), { x: bx + 0.12, y: y + 0.95, w: inner, h: 0.4, fontSize: 11, color: colors.sub, fit: 'shrink' });
        if (i < career.length - 1) kit.text(slide, '→', { x: bx + w, y: y + 0.5, w: gap, h: 0.4, fontSize: 16, align: 'center', color: colors.sub });
      });
      y += 1.65;
    }

    const groups = GROUPS.filter((k) => valuesOf(p, k, ctx).length);
    if (groups.length) {
      const gap = 0.2;
      const w = (kit.w - 1.2 - gap * (groups.length - 1)) / groups.length;
      const h = Math.min(2.6, kit.h - y - 1.0);
      groups.forEach((k, i) => {
        const bx = 0.6 + i * (w + gap);
        slide.addShape(kit.pres.ShapeType.roundRect, { x: bx, y, w, h, rectRadius: 0.08, fill: { color: 'FFFFFF' }, line: { color: colors.line } });
        kit.text(slide, labelOf(p, k), { x: bx + 0.2, y: y + 0.13, w: w - 0.4, h: 0.4, fontSize: 14, bold: true, color: colors.blue, fit: 'shrink' });
        kit.text(slide, valuesOf(p, k, ctx).map((v) => ctx.t(v)).join('\n'), { x: bx + 0.2, y: y + 0.57, w: w - 0.4, h: Math.max(MIN, h - 0.7), fontSize: 15, valign: 'top', fit: 'shrink' });
      });
      y += h + 0.2;
    }
    if (ctx.t(p.family)) {
      kit.text(slide, `${ctx.t(labelOf(p, 'family'))}: ${ctx.t(p.family)}`, { x: 0.6, y, w: kit.w - 1.2, h: 0.4, fontSize: 16, color: colors.text, fit: 'shrink' });
    }
  },
};
