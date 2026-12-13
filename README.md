# block-window-throttle

`BlockWindowRateLimit` throttles calls per address over fixed block windows. Each account consumes one unit from its bucket through `tryAction()`, and the contract emits an event for every allowed or denied attempt. Policies can be overridden per address by the owner; otherwise the default policy applies.

## Quick start

```bash
SOLC_BIN=solc OUT_DIR=build ./scripts/compile.sh
```

The script writes `BlockWindowRateLimit.bin` and `BlockWindowRateLimit.abi` into the output directory.

## Contract interface

| Function | Purpose |
| --- | --- |
| `tryAction()` | Consume one unit for `msg.sender`; returns `(allowed, remaining)` |
| `previewTry(address)` | View-only simulation of the next attempt |
| `policyOf(address)` | Effective policy for an account |
| `setPolicy(...)` | Owner-only per-address override |
| `setPolicies(...)` | Owner-only batch override |
| `setPaused(bool)` | Owner-only global stop |

## Compile flags and environment

| Name | Default | Description |
| --- | --- | --- |
| `SOLC_BIN` | `solc` | Solidity compiler binary |
| `OUT_DIR` | `build` | Directory for `.bin` and `.abi` artifacts |
| `--bin` | fixed | Emit EVM bytecode |
| `--abi` | fixed | Emit contract ABI |
| `--overwrite` | fixed | Replace existing artifacts |

Exit codes from `scripts/compile.sh`:

| Code | Meaning |
| --- | --- |
| `0` | Compilation finished and artifacts were written |
| `1` | Compiler or filesystem error |

## Sample run

Input:

```bash
SOLC_BIN=solc OUT_DIR=build ./scripts/compile.sh
```

Output:

```text
wrote artifacts to /path/to/block-window-throttle/build
```

## Behavior notes

- A window starts on the first allowed action and expires when `block.number >= start + windowBlocks`.
- A denied attempt does not consume capacity.
- A paused contract rejects `tryAction()` before reading the bucket.
- A custom policy with `enabled = false` blocks that account without changing the default policy.

## Verification

```bash
./scripts/compile.sh
```

CI runs the same `solc --bin --abi` check against `src/BlockWindowRateLimit.sol`. See `docs/gas-and-storage.md` for storage layout and `DEPLOYMENT.md` for a deployment checklist.

License: MIT.
