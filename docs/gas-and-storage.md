# Gas and storage notes

## Storage layout

- `owner` and `paused` occupy separate slots.
- `_defaultPolicy` packs `limit`, `windowBlocks`, and `enabled` into one slot.
- `_policies` stores overrides; `_hasCustomPolicy` distinguishes an override from an unset entry.
- `_buckets` stores `windowStart` and `used` for each address.

## Window math

`BlockWindowMath.isExpired` resets a bucket when `block.number >= windowStart + windowBlocks`. The first accepted action starts a window at the current block. A denied action leaves `windowStart` and `used` unchanged.

## Gas observations

- `tryAction()` performs one warm bucket read and one warm bucket write on the accepted path.
- Denials read the policy and bucket but do not write storage.
- `setPolicies()` amortizes transaction overhead across multiple accounts.
- `clearBucket()` is an administrative escape hatch; it should be rare and logged.

## Event log

`ActionAllowed` and `ActionThrottled` both include the account, window start, used count, and limit. Indexers can reconstruct capacity without calling view functions.

## Limits

`MAX_LIMIT` and `MAX_WINDOW_BLOCKS` bound policy values so a mistaken admin call cannot create impractical windows. These limits are compile-time constants and do not consume storage.
