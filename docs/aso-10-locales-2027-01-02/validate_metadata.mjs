/**
 * Apple App Store 10-Locale Metadata Validator for Waddle Wars.
 * Enforces strict Apple Connect limits:
 *  - All 10 required locales present
 *  - title <= 30 chars
 *  - subtitle <= 30 chars
 *  - keywords <= 100 chars, zero spaces around commas, zero duplicate terms,
 *    zero words duplicated from title or subtitle
 *  - promotional_text <= 170 chars
 *  - Zero em-dashes or banned hype words
 */

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const REQUIRED_LOCALES = Object.freeze([
  'en-US',
  'es-MX',
  'pt-BR',
  'fr-FR',
  'de-DE',
  'ja',
  'ko',
  'zh-Hans',
  'it',
  'nl-NL',
]);

const BANNED_WORDS = [
  'delve',
  'elevate',
  'seamless',
  'unlock',
  'game-changer',
  'testament',
  'tapestry',
];

function normalizeToken(token) {
  return String(token || '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .normalize('NFC')
    .toLowerCase()
    .trim();
}

function tokenizeField(text) {
  const raw = String(text || '');
  const parts = raw
    .split(/[\s,:;!?.()[\]{}/・|"'’`-]+/)
    .map(normalizeToken)
    .filter(Boolean);
  return new Set(parts);
}

export function validateMetadataBundle(bundle) {
  const errors = [];
  if (!bundle || typeof bundle !== 'object' || !bundle.locales || typeof bundle.locales !== 'object') {
    return ['Missing top-level locales object'];
  }

  const localeKeys = Object.keys(bundle.locales);
  for (const required of REQUIRED_LOCALES) {
    if (!Object.prototype.hasOwnProperty.call(bundle.locales, required)) {
      errors.push(`Missing required locale: ${required}`);
    }
  }
  if (localeKeys.length !== REQUIRED_LOCALES.length) {
    errors.push(`Expected exactly ${REQUIRED_LOCALES.length} locales, found ${localeKeys.length}`);
  }

  for (const locale of REQUIRED_LOCALES) {
    const entry = bundle.locales[locale];
    if (!entry) continue;

    const { title, subtitle, keywords, promotional_text: promo, description } = entry;

    if (typeof title !== 'string' || title.length === 0 || title.length > 30) {
      errors.push(`${locale}: title length ${title?.length ?? 0} violates 1..30 limit`);
    }
    if (typeof subtitle !== 'string' || subtitle.length === 0 || subtitle.length > 30) {
      errors.push(`${locale}: subtitle length ${subtitle?.length ?? 0} violates 1..30 limit`);
    }
    if (typeof keywords !== 'string' || keywords.length === 0 || keywords.length > 100) {
      errors.push(`${locale}: keywords length ${keywords?.length ?? 0} violates 1..100 limit`);
    }
    if (typeof promo !== 'string' || promo.length === 0 || promo.length > 170) {
      errors.push(`${locale}: promotional_text length ${promo?.length ?? 0} violates 1..170 limit`);
    }

    // Check comma spacing and duplicates in keywords
    if (typeof keywords === 'string') {
      if (/,\s|\s,/.test(keywords)) {
        errors.push(`${locale}: keywords contains spaces next to commas ("${keywords}")`);
      }

      const titleTokens = tokenizeField(title);
      const subtitleTokens = tokenizeField(subtitle);
      const titleSubTokens = new Set([...titleTokens, ...subtitleTokens]);
      const titleSubCompact = normalizeToken(`${title} ${subtitle}`);

      const rawTerms = keywords.split(',');
      const seenTerms = new Set();

      for (const term of rawTerms) {
        if (!term || term !== term.trim()) {
          errors.push(`${locale}: empty or padded keyword term in "${keywords}"`);
          continue;
        }
        const normTerm = normalizeToken(term);
        if (seenTerms.has(normTerm)) {
          errors.push(`${locale}: duplicate keyword term "${term}"`);
        }
        seenTerms.add(normTerm);

        // Check word-level overlap against title + subtitle
        const termTokens = tokenizeField(term);
        for (const tok of termTokens) {
          if (titleSubTokens.has(tok)) {
            errors.push(`${locale}: keyword word "${tok}" duplicates title/subtitle`);
          }
          // CJK overlap check for non-space-delimited scripts
          if (/[\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]/.test(tok) && tok.length >= 1) {
            if (titleSubCompact.includes(tok)) {
              errors.push(`${locale}: CJK keyword "${term}" already appears in title/subtitle`);
            }
          }
        }
      }
    }

    // Check em-dashes and banned hype words across all text fields
    const textFields = [title, subtitle, keywords, promo, description, entry.play_short_description];
    for (const val of textFields) {
      if (typeof val !== 'string') continue;
      if (/[—–]/.test(val)) {
        errors.push(`${locale}: em-dash or en-dash found in "${val}"`);
      }
      const lower = val.toLowerCase();
      for (const banned of BANNED_WORDS) {
        if (new RegExp(`\\b${banned}\\b`, 'i').test(lower)) {
          errors.push(`${locale}: banned hype word "${banned}" found in "${val}"`);
        }
      }
    }
  }

  return errors;
}

const isDirectRun =
  process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);

if (isDirectRun) {
  const dir = path.dirname(fileURLToPath(import.meta.url));
  const jsonPath = path.join(dir, 'metadata-10-locales.json');
  const bundle = JSON.parse(fs.readFileSync(jsonPath, 'utf8'));
  const errors = validateMetadataBundle(bundle);
  if (errors.length > 0) {
    console.error('ASO Metadata Validation FAILED:');
    for (const err of errors) console.error(` - ${err}`);
    process.exit(1);
  }
  console.log(`ASO Metadata Validation PASSED (${REQUIRED_LOCALES.length} locales verified).`);
}
