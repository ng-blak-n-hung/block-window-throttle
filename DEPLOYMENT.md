# Deployment checklist

1. Compile with `./scripts/compile.sh` and confirm `solc` reports no errors.
2. Choose a default limit and window in blocks. A window of 7,200 blocks is roughly one day on a 12-second chain.
3. Deploy `BlockWindowRateLimit` with the chosen default policy.
4. Verify `owner()`, `paused()`, and `policyOf(deployer)` after deployment.
5. Set per-address overrides with `setPolicy` or `setPolicies` where needed.
6. Keep `paused` set to `true` until integrations are ready, then call `setPaused(false)`.
7. Test `previewTry` and `tryAction` against a staging deployment before enabling production traffic.
8. Record the deployment block and constructor arguments for block explorers and incident review.

## Operational notes

- A disabled custom policy blocks the account even when the default policy is enabled.
- `clearBucket` resets rolling state; use it only for incident recovery.
- `transferOwnership` emits the previous and next owner for audit trails.
