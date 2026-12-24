// Writes the self-hosted account's key fixture KettuKit's tests check against, by running the
// hosts' own key derivation from a checkout of the desktop repository that has it:
//
//   node --import ./tools/channel-fixtures/register.mjs \
//     tools/channel-fixtures/account.mjs <path to the desktop checkout>

import { writeFileSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { pathToFileURL } from 'node:url'

const repo = resolve(process.argv[2] ?? '')
const out = resolve(
  import.meta.dirname,
  '../../Packages/KettuKit/Tests/KettuKitTests/Resources/account-vectors.json',
)
const load = (file) => import(pathToFileURL(join(repo, 'src/common/shared', file)).href)
const { accountKeys, accountProof, passwordKeys, sealAccountKey } = await load('account-key.ts')

const hex = (bytes) => Buffer.from(bytes).toString('hex')
const filled = (value) => new Uint8Array(32).fill(value)
const text = (value) => Buffer.from(filled(value)).toString('base64url')

const accountKey = filled(9)
const { pairing } = accountKeys(accountKey)
const sealed = []
for (const [email, password] of [
  [' Ada@Example.com ', 'correct horse battery'],
  // Written with a combining accent and full-width letters, which must come out as one form.
  ['zoe\u0301@\uff45xample.com', 'pass\u0065\u0301 \uff11\uff12\uff13 \u5bc6\u7801'],
]) {
  const keys = await passwordKeys(email, password)
  sealed.push({
    email,
    password,
    signInKey: keys.signInKey,
    sealingKey: hex(keys.sealingKey),
    sealedKey: await sealAccountKey(accountKey, keys.sealingKey, email),
  })
}
const transcript = { hash: text(1), hostNonce: text(2), deviceNonce: text(3) }
writeFileSync(
  out,
  `${JSON.stringify(
    {
      accountKey: hex(accountKey),
      pairing: hex(pairing),
      passwords: sealed,
      proofs: {
        device: accountProof(pairing, 'device', transcript),
        host: accountProof(pairing, 'host', transcript),
      },
    },
    null,
    2,
  )}\n`,
)
