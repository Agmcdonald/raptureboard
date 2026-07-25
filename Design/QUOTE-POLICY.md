# Quote catalog: provenance and attribution policy

The bundled catalog lives at
`RaptureBoardCore/Sources/RaptureBoardCore/Resources/QuoteCatalog.json` and is
validated on every build by `QuoteCatalogTests`.

## Rights classification

Every entry declares a `rights` value. The validation test fails the build on
any value outside this set, so a quote cannot be added without classifying it.

| Value | Meaning | Risk |
|---|---|---|
| `public-domain` | Author died long enough ago, or the work was published early enough, that copyright has expired. Shakespeare, Austen, Dickens, Poe, Thoreau, Marcus Aurelius, Twain, Wilde. | None |
| `traditional` | Folk proverbs and sayings with no identifiable author. | None |
| `original` | Written for RaptureBoard. | None — we own it |
| `short-quotation` | A brief attributed quotation from a modern figure. | Low, but not zero — see below |

## Why `short-quotation` entries are considered acceptable

They are short (well under the board's 132-cell ceiling by construction),
always attributed to the speaker, presented for display rather than as part of a
larger competing work, and factual attributions of who said what. This is the
ordinary basis on which quotation apps and printed quote collections operate.

That is a judgement, not a legal opinion. If the catalog ever grows toward
longer excerpts, get review first.

## Deliberate exclusions

- **Song lyrics — never.** Music publishers enforce aggressively, lyrics are
  short enough that any excerpt is a large proportion of the work, and there is
  no de minimis comfort. No entry may be a lyric.
- **Film and television lines.** The schema supports `movies` and `tv`
  categories, and the iPhone settings screen will offer them, but **the shipped
  catalog contains no entries in those categories**. Memorable lines are the
  most franchise-identifying and trademark-adjacent content available, and the
  benefit does not justify the exposure. The categories exist so the structure
  is ready if rights are ever cleared; until then they resolve to an empty pool,
  which the scheduler handles.
- **Anything implying endorsement or affiliation.** Attributions name a person
  or work; they never suggest a relationship with RaptureBoard.

## Marketing constraint

Per Milestone 11, App Store copy and screenshots must not imply affiliation
with any quoted person, estate, publisher, or franchise — nor with Vestaboard.
Quoting someone is not a partnership with them.

## Adding a quote

1. Keep it short. The board is 22×6 including a blank row and the attribution
   line; roughly 80 characters of quote is the practical ceiling. The build
   tells you if you exceed it.
2. Attribute it, and verify the attribution — a misattributed quote on a screen
   in someone's living room is how misattribution spreads. Several very popular
   "quotes" are misattributed; check before adding.
3. Classify `rights` honestly.
4. Use only supported glyphs. Smart quotes and dashes are normalised
   automatically; anything the board cannot render fails the build.
5. Run `swift test` — `QuoteCatalogTests` is the gate.
