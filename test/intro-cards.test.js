import test from 'node:test';
import assert from 'node:assert/strict';
import PptxGenJS from 'pptxgenjs';
import { buildPptx } from '../src/core/pptx.js';
import { createContext, renderTalk } from '../src/core/render.js';
import { normalizeTalk } from '../src/core/talk.js';
import { profile, registry } from './helpers.js';

const person = {
  ...profile,
  timeline: [
    { id: 'u', period: '2001', org: { ja: '〇〇大学 情報工学科', en: 'X University' }, short: { ja: '〇〇大', en: 'X Univ.' },
      items: [{ ja: '暗号', en: 'Crypto' }, { ja: '符号化', en: 'Coding' }, { ja: '圧縮', en: 'Compression' }] },
    { id: 'n', period: '2010–', org: { ja: '例社', en: 'Example' }, highlight: true, items: [] },
  ],
  interests: [{ ja: 'テスト', en: 'Testing' }, { ja: 'IaC', en: 'IaC' }],
  hobbies: [{ ja: '登山', en: 'Climbing' }],
  family: { ja: '妻、子供2人', en: 'Wife and two kids' },
};

const card = { component: 'profile-card', props: { photo: 'photo', career: '$.timeline', interests: '$.interests', hobbies: '$.hobbies', family: '$.family' } };
const photo = { photo: { slot: 'photo', kind: 'image', file: 'media/face.jpg', aspectRatio: '3:4' } };

function html(sections, { lang = 'ja', media = {}, who = person } = {}) {
  const r = registry();
  const model = normalizeTalk({ id: 'x', sections }, who, r);
  return renderTalk(model, r, createContext({ lang, profile: who, media }));
}

function slides(sections, { lang = 'ja', media = {}, who = person } = {}) {
  const r = registry();
  const model = normalizeTalk({ id: 'x', sections }, who, r);
  return buildPptx(PptxGenJS, model, r, createContext({ lang, profile: who, media }), { resolveMediaPath: (e, f) => `/abs/${e[f]}` }).slides;
}

const textOf = (slide) => slide._slideObjects.filter((o) => o._type === 'text').map((o) => [].concat(o.text ?? []).map((t) => t?.text ?? '').join('')).join('\n');
const imagesOf = (slide) => slide._slideObjects.filter((o) => o._type === 'image');

test('cover は見出しを指定しなければ Introduction を出す', () => {
  assert.match(html([{ component: 'cover' }]), /<h1 class="cover-heading">Introduction<\/h1>/);
});

test('cover の collage は画像スロットを最大6枚まで並べ、素材が無い枠はプレースホルダーにする', () => {
  const images = ['a', '', 'b', 'c', 'd', 'e', 'f', 'g'];
  const out = html([{ component: 'cover', props: { images } }], { media: { a: { slot: 'a', kind: 'image', file: 'media/a.jpg' } } });
  assert.equal([...out.matchAll(/class="cover-tile"/g)].length, 6, '空のスロット名は数えない');
  assert.match(out, /src="\/media\/media\/a\.jpg"/);
  assert.match(out, /class="media-placeholder\b[^"]*" data-slot="b"/);
  assert.doesNotMatch(out, /data-slot="g"/);
  assert.match(out, /class="cover-collage cols-3"/, '6枚は3列×2段');
});

test('cover は画像の枚数で列数を変え、画像が無ければ見出しだけにする', () => {
  assert.match(html([{ component: 'cover', props: { images: ['a'] } }]), /cover-collage cols-1/);
  assert.match(html([{ component: 'cover', props: { images: ['a', 'b', 'c', 'd'] } }]), /cover-collage cols-2/);
  assert.doesNotMatch(html([{ component: 'cover' }]), /cover-collage/);
  const plain = html([{ component: 'cover', variant: 'plain', props: { images: ['a'], heading: { ja: 'はじめに', en: 'Hello' }, lead: { ja: '一言', en: 'One line' } } }]);
  assert.match(plain, /はじめに/);
  assert.match(plain, /<p class="cover-lead">一言<\/p>/);
  assert.doesNotMatch(plain, /cover-collage/);
});

test('profile-card は経歴を短い名前で順に並べ、キーワードは2つまでにする', () => {
  const out = html([card]);
  const names = [...out.matchAll(/<span class="pc-step-name">([^<]+)<\/span>/g)].map((m) => m[1]);
  assert.deepEqual(names, ['〇〇大', '例社'], 'short が無い項目は org を使う');
  assert.match(out, /<span class="pc-step-kw">暗号 · 符号化<\/span>/);
  assert.doesNotMatch(out, /圧縮/);
  assert.match(out, /class="pc-step accent-1 is-highlight"/);
});

test('profile-card は short が空、経歴に空の項目が混ざっていても、所属名で描画する', () => {
  const who = { ...person, timeline: [null, { period: '2001', org: { ja: '大学', en: 'Univ' }, short: { ja: '', en: '' } }] };
  const out = html([card], { who });
  assert.deepEqual([...out.matchAll(/<span class="pc-step-name">([^<]+)<\/span>/g)].map((m) => m[1]), ['大学']);
});

test('profile-card は渡された項目だけを見出し付きで出し、家族は1行で添える', () => {
  const out = html([card]);
  assert.match(out, /<h3 class="pc-label">好きな領域<\/h3>\s*<ul class="pc-chips"><li>テスト<\/li><li>IaC<\/li><\/ul>/);
  assert.match(out, /<h3 class="pc-label">趣味<\/h3>/);
  assert.doesNotMatch(out, /いまのはやり/, 'trends を渡していないので出さない');
  assert.match(out, /<p class="pc-family"><span class="pc-label">家族<\/span>妻、子供2人<\/p>/);
  assert.match(out, /class="pc-photo is-empty" data-slot="photo"><span>顔写真<\/span>/, '写真が無くても枠を出す');
  assert.match(html([card], { media: photo }), /<div class="pc-photo"><img src="\/media\/media\/face\.jpg" alt="山田 太郎">/);
});

test('profile-card は名前だけの profile でも描画でき、所属などは profile にあれば補う', () => {
  const minimal = { name: { ja: '佐藤', en: 'Sato' } };
  const out = html([{ component: 'profile-card' }], { who: minimal });
  assert.match(out, /<h2 class="pc-name">佐藤<\/h2>/);
  assert.doesNotMatch(out, /pc-role|pc-career|pc-groups|pc-family/);
  assert.match(html([{ component: 'profile-card' }]), /<p class="pc-role">例社 <span class="sep">／<\/span> エンジニア<\/p>/);
});

test('profile-card は英語に切り替えると英語の見出しと値を出し、見出しは差し替えられる', () => {
  const en = html([card], { lang: 'en' });
  assert.match(en, /<h3 class="pc-label">Into<\/h3>/);
  assert.match(en, /X Univ\./);
  const custom = html([{ ...card, props: { ...card.props, labels: { hobbies: { ja: '休日', en: 'Off days' } } } }]);
  assert.match(custom, /<h3 class="pc-label">休日<\/h3>/);
});

test('cover と profile-card は、利用者が書いた文字列を HTML としてエスケープする', () => {
  const evil = '<img src=x onerror=alert(1)>';
  const who = { ...person, family: evil, hobbies: [evil], timeline: [{ period: '1', org: 'x', short: evil }] };
  const out = html([{ component: 'cover', props: { heading: evil, lead: evil } }, card], { who });
  assert.doesNotMatch(out, /<img src=x/);
  assert.match(out, /&lt;img src=x onerror=alert\(1\)&gt;/);
});

test('PPTX: cover と profile-card は1枚ずつのスライドになり、人物カードの中身が日英で入る', () => {
  for (const [lang, expected] of [['ja', ['山田 太郎', '〇〇大', '暗号 · 符号化', '好きな領域', '登山', '家族: 妻、子供2人']],
    ['en', ['Taro Yamada', 'X Univ.', 'Into', 'Climbing', 'Family: Wife and two kids']]]) {
    const ss = slides([{ component: 'cover', props: { images: ['a', 'b', 'c'] } }, card], { lang });
    assert.equal(ss.length, 2);
    const text = textOf(ss[1]);
    for (const e of expected) assert.ok(text.includes(e), `${lang}: ${e}`);
    assert.ok(!text.includes('圧縮'), 'キーワードは2つまで');
  }
});

test('PPTX: 画像は media の aspectRatio を元の比率として切り抜き、縦長の写真も歪めない', () => {
  const media = { ...photo, a: { slot: 'a', kind: 'image', file: 'media/a.jpg', aspectRatio: '4:3' } };
  const [cover, pc] = slides([{ component: 'cover', props: { images: ['a', 'missing'] } }, card], { media });
  const [tile] = imagesOf(cover);
  assert.ok(Math.abs(tile.options.w / tile.options.h - 4 / 3) < 1e-9);
  assert.equal(tile.options.sizing.type, 'cover');
  const [face] = imagesOf(pc);
  assert.ok(Math.abs(face.options.w / face.options.h - 3 / 4) < 1e-9);
  assert.equal(imagesOf(cover).length, 1, '素材の無い枠は画像を貼らない');
});

test('経歴が多くても先頭6件だけを並べ、PPTX ではすべてスライドの内側に収める', () => {
  const who = { ...person, timeline: Array.from({ length: 40 }, (_, i) => ({ period: `p${i}`, org: 'X', items: ['a'] })) };
  assert.equal([...html([card], { who }).matchAll(/class="pc-step /g)].length, 6);
  const [s] = slides([card], { who });
  const text = textOf(s);
  assert.ok(text.includes('p5') && !text.includes('p6'));
  for (const o of s._slideObjects) {
    const { x = 0, y = 0, w, h } = o.options ?? {};
    for (const [k, v] of [['w', w], ['h', h]]) if (v !== undefined) assert.ok(v > 0, `${o._type} ${k}=${v}`);
    if (w !== undefined && o._type !== 'image') assert.ok(x + w <= 13.334 && y + (h ?? 0) <= 7.5, `${o._type} はみ出し x=${x} w=${w} y=${y} h=${h}`);
  }
});

test('PPTX: 扉の見出しは、長くても1行に収まる文字サイズにする', () => {
  const fontOf = (heading, images) => slides([{ component: 'cover', props: { heading, images } }])[0]._slideObjects
    .find((o) => o._type === 'text' && o.text?.[0]?.text === heading).options.fontSize;
  assert.equal(fontOf('Hi', ['a']), 54, '短ければ最大の 54pt');
  assert.ok(fontOf('Introduction', ['a']) < 54);
  assert.ok(fontOf('自己紹介とこれまでの歩み', ['a']) < fontOf('自己紹介', ['a']));
  assert.ok(fontOf('Introduction', []) > fontOf('Introduction', ['a']), '画像が無ければ横幅いっぱいに使う');
});
