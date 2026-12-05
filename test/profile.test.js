import test from 'node:test';
import assert from 'node:assert/strict';
import YAML from 'yaml';
import { validateProfile } from '../src/core/profile.js';

test('YAML の値にカンマを裸で書いて多言語テキストが壊れたら検出する', () => {
  const broken = YAML.parse('role: { ja: エンジニア, en: Engineer, Media }');
  const { ok, errors } = validateProfile({ name: 'x', ...broken });
  assert.equal(ok, false);
  assert.match(errors[0], /role: 多言語テキストに不明なキー Media/);
});

test('引用符で囲めば正しい多言語テキストとして通る', () => {
  const fixed = YAML.parse('role: { ja: エンジニア, en: "Engineer, Media" }');
  assert.equal(validateProfile({ name: 'x', ...fixed }).ok, true);
});

test('name の無い profile は不正', () => {
  assert.equal(validateProfile({}).ok, false);
});

test('media 定義の壊れた profile 参照を検出する', () => {
  const { errors } = validateProfile({ name: 'x', media: { n: { kind: 'tts', text: '$.narration.fr' } } });
  assert.match(errors.join(), /\$\.narration\.fr/);
});

test('経歴の image が存在しないスロットや aspectRatio の無いスロットを指すと検出する(PPTX で歪まないように)', () => {
  const base = { name: 'x', media: { ok: { kind: 'image', file: 'media/a.png', aspectRatio: '4:3' }, noratio: { kind: 'image', file: 'media/b.png' } } };
  assert.deepEqual(validateProfile({ ...base, timeline: [{ org: 'A', image: 'ok' }] }).errors, []);
  const { errors } = validateProfile({ ...base, timeline: [{ org: 'A', image: 'missing' }, { org: 'B', image: 'noratio' }] });
  assert.match(errors[0], /timeline\[0\]\.image: media に "missing"/);
  assert.match(errors[1], /media\.noratio: .*aspectRatio/);
});

test('経歴画像の検証: 組み込みの名前(toString など)は存在しないスロットとして扱い、同じスロットの指摘は1回だけ出す', () => {
  const base = { name: 'x', media: { noratio: { kind: 'image', file: 'media/b.png' } } };
  const { errors } = validateProfile({ ...base, timeline: [{ image: 'toString' }, { image: 'noratio' }, { image: 'noratio' }] });
  assert.match(errors[0], /media に "toString" がありません/);
  assert.equal(errors.filter((e) => e.startsWith('media.noratio')).length, 1);
});
