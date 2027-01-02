# Waddle Wars: 10-Locale App Store Metadata (2027-01-02)

Localized App Store Connect metadata bundle for **Waddle Wars: Penguin Panic** (`app_id: 6818416048`), prepared for international rollout across 10 priority locales.

## Included Locales

| Locale | Language | Title (<=30) | Subtitle (<=30) | Keywords (<=100) | Promo (<=170) |
| :--- | :--- | :---: | :---: | :---: | :---: |
| `en-US` | English (U.S.) | 26 | 26 | 99 | 164 |
| `es-MX` | Spanish (Mexico) | 27 | 26 | 98 | 162 |
| `pt-BR` | Portuguese (Brazil) | 26 | 24 | 96 | 154 |
| `fr-FR` | French (France) | 28 | 26 | 95 | 158 |
| `de-DE` | German (Germany) | 27 | 24 | 99 | 159 |
| `ja` | Japanese | 20 | 14 | 55 | 69 |
| `ko` | Korean | 19 | 13 | 52 | 86 |
| `zh-Hans` | Chinese (Simplified) | 18 | 8 | 46 | 58 |
| `it` | Italian | 26 | 26 | 95 | 154 |
| `nl-NL` | Dutch (Netherlands) | 27 | 27 | 97 | 160 |

## Strict Apple App Store Connect Rules Enforced

1. **Title** (`<= 30` characters) and **Subtitle** (`<= 30` characters) keep brand recognition (`Waddle Wars`) up front while pairing localized core search intent (`penguin`, `avalanche`, `arcade`).
2. **Keywords** (`<= 100` characters):
   - Zero spaces before or after commas so every byte counts toward indexed search terms.
   - Zero duplicate words inside the keyword string.
   - Zero overlap with words already indexed from `title` or `subtitle` (including CJK substring checks for `ja`, `ko`, and `zh-Hans`).
3. **Promotional Text** (`<= 170` characters): highlights the 1,200 m Daily Trail, shareable friend challenge links, offline play, and zero ads.

## Verification

Run the standalone validator or the full challenge + metadata test suite:

```bash
node docs/aso-10-locales-2027-01-02/validate_metadata.mjs
node --test web-challenge/test_challenge_and_sdk.mjs
```
