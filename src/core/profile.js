// profile(人物データ)の検証。

import { LANGS } from './i18n.js';
import { collectBrokenRefs } from './resolve.js';

// YAML のフローマップ { ja: a, b, en: c } で値にカンマを書くと余分なキーに化けるため、
// ja/en 以外のキーが混ざった多言語オブジェクトを検出する。
export function validateProfile(profile) {
  const errors = [];
  if (!profile || typeof profile !== 'object') return { ok: false, errors: ['profile が空です'] };
  if (!profile.name) errors.push('name が必要です');
  const walk = (v, where) => {
    if (Array.isArray(v)) return v.forEach((x, i) => walk(x, `${where}[${i}]`));
    if (v === null || typeof v !== 'object') return;
    const keys = Object.keys(v);
    if (keys.some((k) => LANGS.includes(k))) {
      const extra = keys.filter((k) => !LANGS.includes(k));
      if (extra.length) errors.push(`${where}: 多言語テキストに不明なキー ${extra.join(', ')}(値のカンマは "..." で囲む)`);
      return;
    }
    keys.forEach((k) => walk(v[k], where ? `${where}.${k}` : k));
  };
  walk(profile, '');
  for (const ref of collectBrokenRefs(profile.media ?? {}, profile)) errors.push(`media: profile に参照先がありません ${ref}`);
  // PPTX は元画像の縦横比を aspectRatio から取るため、無いと 16:9 とみなされてロゴが歪む。
  const media = profile.media ?? {};
  const noRatio = new Set();
  for (const [i, it] of (Array.isArray(profile.timeline) ? profile.timeline : []).entries()) {
    if (!it?.image) continue;
    const slot = Object.hasOwn(media, it.image) ? media[it.image] : null;
    if (!slot) errors.push(`timeline[${i}].image: media に "${it.image}" がありません`);
    else if (slot.kind !== 'video' && !slot.aspectRatio && !noRatio.has(it.image)) {
      noRatio.add(it.image);
      errors.push(`media.${it.image}: 経歴の画像には aspectRatio(元画像の縦横比 例 "1280:720")が必要です(PPTX で歪まないように)`);
    }
  }
  return { ok: errors.length === 0, errors };
}
