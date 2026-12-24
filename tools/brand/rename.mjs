// Puts this app's name in the string catalogs where they mean this app and not Kettu's own services:
// its accounts, cloud, relay, Marketplace and website keep theirs. The keys stay the original's, so
// fixes from Kettu still apply: after merging them, run it again. The rules are the desktop app's, in
// `src/common/shared/product.ts` of wxyhgk/retain-code.
//
//   node tools/brand/rename.mjs [--list]

import { readFileSync, writeFileSync } from 'node:fs'

const NAME = 'RetainCode'
const CATALOGS = [
  'Kettu/Resources/Localizable.xcstrings',
  'KettuShare/Localizable.xcstrings',
  'KettuWidgets/Localizable.xcstrings',
  'Packages/KettuKit/Sources/KettuKit/Resources/Localizable.xcstrings',
]
const SERVICE = [
  ' (?:[Aa]ccounts?|[Cc]loud|[Rr]elays?|[Mm]arketplace|[Oo]fficial|Pro|services)\\b',
  "['\u2019]s (?:official|account|cloud|relay|[Mm]arketplace|services?|download service)\\b",
  ' ?(?:\u8d26\u53f7|\u4e91|\u4e2d\u7ee7|(?:\u63d2\u4ef6)?\u5e02\u573a|\u5b98\u65b9|\u670d\u52a1(?!\u5668))',
  ' \u7684(?:\u670d\u52a1(?!\u5668)|\u4e2d\u7ee7|\u4e91)',
]
const OURS = new RegExp(`(?<![\\w/@.-])Kettu(?![\\w/@]|${SERVICE.join('|')})`, 'g')
const OFFICIAL = /\b(?:official|Official) $|\u5b98\u65b9 ?$/
// Keys about Kettu's people, services and releases in other words.
const THEIRS = [
  /Kettu (?:team|support team|review|website)\b/,
  /Kettu took (?:it|this page) down/,
  /Kettu couldn't finish signing you in/,
  /Kettu for (?:Android|HarmonyOS)/,
  /(?:Star|like) Kettu\b/,
  /[Pp]ublish\w* .*to Kettu\b/,
  /[Ss]ign in to Kettu\b.*publish/,
  /(?:send directly|problem report) to Kettu/,
  /(?:pages on|signed in to|people who use) Kettu\b/,
  /[Cc]ouldn't reach Kettu\./,
  /Kettu's push service/,
  /modified version of Kettu/,
  /(?:through|to) Kettu's servers\.|Kettu's servers (?:cannot|never)\b/,
  /^Send (?:%@ )?to Kettu$/,
  /ready to send or export/,
  /^Sign in to Kettu under You/,
  /^Run by Kettu\b/,
  /Kettu doesn\u2019t tell you who installed it/,
  /Kettu can\u2019t read it/,
  /from Kettu's list/,
  /cannot be named Kettu/,
  /^Allow Kettu Remote Desktop/,
]

// Keys about the account signed in to, which may be on the user's own server: "Kettu account" there
// is just "account".
const ANY_ACCOUNT = [
  /^Sign (?:out of Kettu\?|in to Kettu (?:first|to reach))/,
  /^(?:%@|This computer) belongs to another Kettu account|^They belong to another Kettu account/,
  /^Another Kettu account$/,
  /^Switch Kettu account\?/,
  /^Sign in with (?:your computer's|the) Kettu account/,
  /^Sign that computer in to the same Kettu account/,
  /^Sign in to your Kettu account to pair/,
  /^Kettu account$/,
  /^Your Kettu account, its plan/,
  /(?:to|on) the same Kettu account\b/,
]

// What says something else here: the icons are drawn in other colors instead of folded paper, and an
// account may be on a server of one's own.
const OTHER = {
  'Origami Kettu': ['Rust', '\u9508\u6a59'],
  'Origami Warm': ['Sand', '\u6696\u674f'],
  'Origami Orange': ['Amber', '\u7425\u73c0'],
  'Origami Ink': ['Graphite', '\u77f3\u58a8'],
  'Origami Paper': ['Snow', '\u96ea\u767d'],
  'Origami Night': ['Night', '\u591c\u84dd'],
  'Origami Sage': ['Pine', '\u677e\u9752'],
  'Origami Indigo': ['Indigo', '\u975b\u84dd'],
  'Origami Rose': ['Rose', '\u73ab\u7ea2'],
  'Ink Sheets': ['Ink and Orange', '\u58a8\u9ed1\u6a59'],
  'Paper Sheets': ['Black on Paper', '\u7d20\u7eb8\u9ed1'],
  "Kettu follows the Home Screen's dark and tinted icon styles. The plain and origami ones stay as they are.": [
    "RetainCode follows the Home Screen's dark and tinted icon styles. The others stay as they are.",
    'RetainCode \u56fe\u6807\u4f1a\u8ddf\u968f\u4e3b\u5c4f\u5e55\u7684\u6df1\u8272\u548c\u7740\u8272\u6837\u5f0f\uff0c\u5176\u4ed6\u56fe\u6807\u4fdd\u6301\u4e0d\u53d8\u3002',
  ],
  'This account is disabled. Contact hello@kettu.sh.': [
    'This account is disabled. Contact whoever runs its server.',
    '\u8fd9\u4e2a\u8d26\u53f7\u5df2\u88ab\u505c\u7528\u3002\u8bf7\u8054\u7cfb\u5b83\u6240\u5728\u670d\u52a1\u5668\u7684\u7ba1\u7406\u5458\u3002',
  ],
}

const neutral = (key, text) =>
  ANY_ACCOUNT.some((any) => any.test(key))
    ? text
        .replace(/^Kettu account$/, 'Account')
        .replace(/Kettu (?=account\b)| ?Kettu (?=\u8d26\u53f7)/g, '')
    : text

const renamed = (key, text) =>
  neutral(key, text).replace(OURS, (name, at) => (OFFICIAL.test(neutral(key, text).slice(0, at)) ? name : NAME))

function renameValues(key, node) {
  if (node === null || typeof node !== 'object') return
  if (typeof node.value === 'string') node.value = renamed(key, node.value)
  for (const child of Object.values(node)) renameValues(key, child)
}

const list = process.argv.includes('--list')
for (const path of CATALOGS) {
  const catalog = JSON.parse(readFileSync(path, 'utf8'))
  for (const [key, entry] of Object.entries(catalog.strings)) {
    if (key in OTHER) {
      const [en, zh] = OTHER[key].map((value) => ({ stringUnit: { state: 'translated', value } }))
      entry.localizations = { en, 'zh-Hans': zh }
      continue
    }
    if (THEIRS.some((theirs) => theirs.test(key))) continue
    const before = JSON.stringify(entry)
    renameValues(key, entry.localizations)
    if (!entry.localizations?.en && renamed(key, key) !== key) {
      const en = { stringUnit: { state: 'translated', value: renamed(key, key) } }
      entry.localizations = { en, ...entry.localizations }
    }
    if (list && (JSON.stringify(entry) !== before || key.includes('Kettu'))) {
      const zh = entry.localizations?.['zh-Hans']?.stringUnit?.value ?? '(variations)'
      console.log(`${JSON.stringify(entry) === before ? '=' : '*'} ${renamed(key, key)} | ${zh}`)
    }
  }
  if (!list) writeFileSync(path, `${JSON.stringify(catalog, null, 2)}\n`)
}
