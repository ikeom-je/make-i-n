import test from 'node:test';
import assert from 'node:assert/strict';
import PptxGenJS from 'pptxgenjs';
import { mergeMedia } from '../src/core/media.js';
import { buildPptx } from '../src/core/pptx.js';
import { createContext, renderTalk } from '../src/core/render.js';
import { normalizeTalk } from '../src/core/talk.js';
import { profile as baseProfile, registry } from './helpers.js';

const VARIANTS = ['rows', 'cards', 'axis', 'keywords'];

const profile = {
  ...baseProfile,
  timeline: [
    { id: 'a', period: '2001', org: { ja: '大学', en: 'University' }, image: 'uni', items: [{ ja: '研究', en: 'Research' }] },
    { id: 'b', period: '2005', org: { ja: '放送局', en: 'Broadcaster' }, items: [] },
    { id: 'c', period: '2010–', org: { ja: '例社', en: 'Example' }, image: 'logo', highlight: true, items: [] },
  ],
};
const media = mergeMedia({
  uni: { kind: 'image', file: 'media/uni.jpg' },
  logo: { kind: 'image', file: 'media/logo.png', fit: 'contain' },
});

function render(variant, p = profile, m = media) {
  const r = registry();
  const model = normalizeTalk({ id: 'x', sections: [{ component: 'career-timeline', variant }] }, p, r);
  return renderTalk(model, r, createContext({ lang: 'ja', profile: p, media: m }));
}

function pptxImages(variant, p = profile, m = media) {
  const r = registry();
  const model = normalizeTalk({ id: 'x', sections: [{ component: 'career-timeline', variant }] }, p, r);
  const pres = buildPptx(PptxGenJS, model, r, createContext({ lang: 'ja', profile: p, media: m }),
    { resolveMediaPath: (e, f) => `/abs/${e[f]}` });
  return pres.slides[0]._slideObjects.filter((o) => o._type === 'image');
}

test('経歴項目の image に指定したスロットの画像が、どの variant でも出る', () => {
  for (const variant of VARIANTS) {
    const out = render(variant);
    assert.match(out, /<img[^>]+src="\/media\/media\/uni\.jpg"/, variant);
    assert.match(out, /<img[^>]+src="\/media\/media\/logo\.png"/, variant);
  }
});

test('ロゴのように fit: contain のスロットは切り取らずに収める表示になる', () => {
  const out = render('cards');
  assert.match(out, /class="tl-visual fit-contain"[^>]*><img[^>]+logo\.png/);
  assert.match(out, /class="tl-visual fit-cover"[^>]*><img[^>]+uni\.jpg/);
});

test('画像を持つ項目が1つでもあれば、画像の無い項目にも同じ枠が出て列の高さが揃う', () => {
  const out = render('cards');
  assert.equal((out.match(/class="tl-visual/g) ?? []).length, 3);
  assert.equal((out.match(/tl-visual is-empty/g) ?? []).length, 1);
});

test('どの項目にも画像が無ければ画像枠は出さない(従来どおりの文字だけの表示)', () => {
  const p = { ...profile, timeline: profile.timeline.map(({ image, ...it }) => it) };
  for (const variant of VARIANTS) assert.doesNotMatch(render(variant, p), /tl-visual/, variant);
});

test('ファイルが未配置のスロットは画像の無い項目と同じ空の枠になる', () => {
  const out = render('cards', profile, mergeMedia({ uni: { kind: 'image', file: 'media/uni.jpg' } }, {}, () => false));
  assert.doesNotMatch(out, /<img/);
  assert.equal((out.match(/tl-visual is-empty/g) ?? []).length, 3);
});

test('項目ごとに4色のアクセントが順に割り当てられる(流れを色で追えるように)', () => {
  const accents = [...render('axis').matchAll(/tl-item[^"]*accent-(\d)/g)].map((m) => m[1]);
  assert.deepEqual(accents, ['0', '1', '2']);
});

test('PPTX でも全 variant で経歴画像が配置され、contain のスロットは縦横比を保って収める', () => {
  for (const variant of VARIANTS) {
    const images = pptxImages(variant);
    assert.equal(images.length, 2, variant);
    const logo = images.find((o) => o.image === '/abs/media/logo.png');
    assert.equal(logo.options.sizing.type, 'contain', variant);
  }
});

test('rows ではキーワードを箇条書きではなく横並びのチップで出す(1画面に収めるため)', () => {
  const out = render('rows');
  assert.match(out, /<ul class="tl-keywords"><li>研究<\/li>/);
  assert.doesNotMatch(out, /tl-points/);
});

test('PPTX: 元画像の縦横比として media の aspectRatio を使う(正方形ロゴが横長に歪まない)', () => {
  for (const [aspectRatio, expected] of [['1:1', 1], ['4:3', 4 / 3], ['1280:199', 1280 / 199]]) {
    const m = mergeMedia({ logo: { kind: 'image', file: 'media/logo.png', fit: 'contain', aspectRatio } });
    const p = { ...profile, timeline: [{ period: '2001', org: 'X', image: 'logo' }] };
    for (const variant of VARIANTS) {
      const [img] = pptxImages(variant, p, m);
      assert.ok(Math.abs(img.options.w / img.options.h - expected) < 1e-9, `${aspectRatio} ${variant}`);
    }
  }
});

test('PPTX: aspectRatio が不正でも画像の寸法は有限の値になり、不正な XML を作らない', () => {
  for (const aspectRatio of ['Infinity:1', '1e308:1e-308', '0:0', 'wide', '-4:3']) {
    const m = mergeMedia({ logo: { kind: 'image', file: 'media/logo.png', fit: 'contain', aspectRatio } });
    const p = { ...profile, timeline: [{ period: '2001', org: 'X', image: 'logo' }] };
    for (const variant of VARIANTS) {
      const [img] = pptxImages(variant, p, m);
      const nums = [img.options.w, img.options.h, img.options.sizing.w, img.options.sizing.h];
      assert.ok(nums.every((v) => Number.isFinite(v) && v > 0), `${aspectRatio} ${variant}: ${nums}`);
    }
  }
});

test('PPTX: 項目が多い rows でも図形とテキストの寸法が負にならない', () => {
  const p = { ...profile, timeline: Array.from({ length: 20 }, (_, i) => ({ period: String(i), org: 'X', image: 'logo', items: ['a'] })) };
  const r = registry();
  const model = normalizeTalk({ id: 'x', sections: [{ component: 'career-timeline', variant: 'rows' }] }, p, r);
  const pres = buildPptx(PptxGenJS, model, r, createContext({ lang: 'ja', profile: p, media }), { resolveMediaPath: (e, f) => `/abs/${e[f]}` });
  for (const o of pres.slides[0]._slideObjects) {
    for (const k of ['w', 'h']) if (o.options?.[k] !== undefined) assert.ok(o.options[k] > 0, `${o._type} ${k}=${o.options[k]}`);
  }
});

test('動画スロットを経歴の image に指定しても、HTML と同じく PPTX でも空の枠になる', () => {
  const m = mergeMedia({ uni: { kind: 'video', file: 'media/v.mp4', poster: 'media/v.jpg' } });
  assert.doesNotMatch(render('cards', profile, m), /v\.jpg|v\.mp4/);
  assert.equal(pptxImages('cards', profile, m).length, 0);
});

test('mergeMedia は fit を cover / contain に正規化して渡す', () => {
  const m = mergeMedia({ a: { file: 'x', fit: 'contain' }, b: { file: 'y' }, c: { file: 'z', fit: 'stretch' } });
  assert.deepEqual([m.a.fit, m.b.fit, m.c.fit], ['contain', 'cover', 'cover']);
});
