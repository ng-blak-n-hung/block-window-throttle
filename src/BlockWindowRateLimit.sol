// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title Block window rate limit math
/// @notice Pure helpers for block-number windows and remaining capacity.
library BlockWindowMath {
    /// @notice Returns true when a bucket should reset at the current block.
    /// @param windowStart First block of the current window, or zero for an unused bucket.
    /// @param currentBlock Current block number.
    /// @param windowBlocks Width of the policy window.
    function isExpired(uint64 windowStart, uint64 currentBlock, uint32 windowBlocks) internal pure returns (bool) {
        if (windowStart == 0) {
            return true;
        }
        return currentBlock >= windowStart + uint64(windowBlocks);
    }

    /// @notice Returns the capacity left after `used` units.
    /// @param limit Maximum units in a window.
    /// @param used Units already consumed in the window.
    function remaining(uint32 limit, uint32 used) internal pure returns (uint32) {
        if (used >= limit) {
            return 0;
        }
        return limit - used;
    }
}

/// @title BlockWindowRateLimit
/// @notice Throttles calls per address using block-based windows.
/// @dev The contract is self-contained and uses only Solidity standard language features.
contract BlockWindowRateLimit {
    /// @notice Largest per-address limit accepted by policy setters.
    uint32 public constant MAX_LIMIT = 1_000;
    /// @notice Largest window width accepted by policy setters.
    uint32 public constant MAX_WINDOW_BLOCKS = 1_000_000;

    /// @notice Per-address or default rate limit policy.
    struct Policy {
        uint32 limit;
        uint32 windowBlocks;
        bool enabled;
    }

    /// @notice Rolling state for one address.
    struct Bucket {
        uint64 windowStart;
        uint32 used;
    }

    /// @notice Contract administrator.
    address public owner;
    /// @notice Global stop switch for tryAction.
    bool public paused;

    Policy private _defaultPolicy;
    mapping(address => Policy) private _policies;
    mapping(address => bool) private _hasCustomPolicy;
    mapping(address => Bucket) private _buckets;

    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    event PausedSet(bool paused);
    event DefaultPolicyUpdated(uint32 limit, uint32 windowBlocks);
    event PolicyUpdated(address indexed account, uint32 limit, uint32 windowBlocks, bool enabled);
    event PolicyCleared(address indexed account);
    event BucketCleared(address indexed account);
    event ActionAllowed(address indexed account, uint64 windowStart, uint32 used, uint32 limit);
    event ActionThrottled(address indexed account, uint64 windowStart, uint32 used, uint32 limit);

    error NotOwner();
    error ContractPaused();
    error InvalidLimit();
    error InvalidWindow();
    error InvalidPolicy();
    error ArrayLengthMismatch();

    modifier onlyOwner() {
        if (msg.sender != owner) {
            revert NotOwner();
        }
        _;
    }

    /// @notice Deploys the contract with an enabled default policy.
    /// @param defaultLimit Maximum actions per window.
    /// @param defaultWindowBlocks Window width in blocks.
    constructor(uint32 defaultLimit, uint32 defaultWindowBlocks) {
        _validatePolicy(defaultLimit, defaultWindowBlocks, true);
        owner = msg.sender;
        _defaultPolicy = Policy({limit: defaultLimit, windowBlocks: defaultWindowBlocks, enabled: true});
        emit OwnershipTransferred(address(0), msg.sender);
        emit DefaultPolicyUpdated(defaultLimit, defaultWindowBlocks);
    }

    /// @notice Consumes one unit from the caller's current window.
    /// @return allowed True when the action was accepted.
    /// @return remaining Capacity left after an accepted action, or zero on denial.
    function tryAction() external returns (bool allowed, uint32 remaining) {
        if (paused) {
            revert ContractPaused();
        }

        Policy memory policy = _effectivePolicy(msg.sender);
        if (!policy.enabled) {
            emit ActionThrottled(msg.sender, 0, 0, 0);
            return (false, 0);
        }

        Bucket storage bucket = _buckets[msg.sender];
        uint64 current = uint64(block.number);
        if (BlockWindowMath.isExpired(bucket.windowStart, current, policy.windowBlocks)) {
            bucket.windowStart = current;
            bucket.used = 0;
        }

        uint32 used = bucket.used;
        if (used >= policy.limit) {
            emit ActionThrottled(msg.sender, bucket.windowStart, used, policy.limit);
            return (false, 0);
        }

        bucket.used = used + 1;
        remaining = BlockWindowMath.remaining(policy.limit, bucket.used);
        emit ActionAllowed(msg.sender, bucket.windowStart, bucket.used, policy.limit);
        return (true, remaining);
    }

    /// @notice Simulates tryAction for an address without changing state.
    /// @param account Address to preview.
    function previewTry(address account) external view returns (bool allowed, uint32 remaining) {
        if (paused) {
            return (false, 0);
        }

        Policy memory policy = _effectivePolicy(account);
        if (!policy.enabled) {
            return (false, 0);
        }

        Bucket storage bucket = _buckets[account];
        uint64 current = uint64(block.number);
        uint32 used = BlockWindowMath.isExpired(bucket.windowStart, current, policy.windowBlocks) ? 0 : bucket.used;
        if (used >= policy.limit) {
            return (false, 0);
        }
        return (true, BlockWindowMath.remaining(policy.limit, used));
    }

    /// @notice Updates the fallback policy used when an address has no override.
    /// @param limit Maximum actions per window.
    /// @param windowBlocks Window width in blocks.
    function setDefaultPolicy(uint32 limit, uint32 windowBlocks) external onlyOwner {
        _validatePolicy(limit, windowBlocks, true);
        _defaultPolicy = Policy({limit: limit, windowBlocks: windowBlocks, enabled: true});
        emit DefaultPolicyUpdated(limit, windowBlocks);
    }

    /// @notice Sets a per-address policy. Disabled policies block the account.
    /// @param account Address receiving the override.
    /// @param limit Maximum actions per window.
    /// @param windowBlocks Window width in blocks.
    /// @param enabled Whether the override allows actions.
    function setPolicy(address account, uint32 limit, uint32 windowBlocks, bool enabled) external onlyOwner {
        if (account == address(0)) {
            revert InvalidPolicy();
        }
        _validatePolicy(limit, windowBlocks, enabled);
        _hasCustomPolicy[account] = true;
        _policies[account] = Policy({limit: limit, windowBlocks: windowBlocks, enabled: enabled});
        emit PolicyUpdated(account, limit, windowBlocks, enabled);
    }

    /// @notice Sets multiple per-address policies in one call.
    /// @param accounts Addresses receiving overrides.
    /// @param limits Maximum actions per window for each address.
    /// @param windowBlocks Window width in blocks for each address.
    /// @param enabled Whether each override allows actions.
    function setPolicies(
        address[] calldata accounts,
        uint32[] calldata limits,
        uint32[] calldata windowBlocks,
        bool[] calldata enabled
    ) external onlyOwner {
        uint256 length = accounts.length;
        if (length != limits.length || length != windowBlocks.length || length != enabled.length) {
            revert ArrayLengthMismatch();
        }
        for (uint256 i = 0; i < length; i++) {
            address account = accounts[i];
            if (account == address(0)) {
                revert InvalidPolicy();
            }
            _validatePolicy(limits[i], windowBlocks[i], enabled[i]);
            _hasCustomPolicy[account] = true;
            _policies[account] = Policy({limit: limits[i], windowBlocks: windowBlocks[i], enabled: enabled[i]});
            emit PolicyUpdated(account, limits[i], windowBlocks[i], enabled[i]);
        }
    }

    /// @notice Removes an override so the account uses the default policy again.
    /// @param account Address whose override is removed.
    function clearPolicy(address account) external onlyOwner {
        delete _policies[account];
        delete _hasCustomPolicy[account];
        emit PolicyCleared(account);
    }

    /// @notice Clears the rolling bucket for an account.
    /// @param account Address whose bucket is cleared.
    function clearBucket(address account) external onlyOwner {
        delete _buckets[account];
        emit BucketCleared(account);
    }

    /// @notice Pauses or unpauses tryAction.
    /// @param value New pause state.
    function setPaused(bool value) external onlyOwner {
        paused = value;
        emit PausedSet(value);
    }

    /// @notice Transfers administration to a new address.
    /// @param newOwner Address receiving administration.
    function transferOwnership(address newOwner) external onlyOwner {
        if (newOwner == address(0)) {
            revert InvalidPolicy();
        }
        address previous = owner;
        owner = newOwner;
        emit OwnershipTransferred(previous, newOwner);
    }

    /// @notice Returns the effective policy for an account.
    /// @param account Address to inspect.
    function policyOf(address account) external view returns (Policy memory) {
        return _effectivePolicy(account);
    }

    /// @notice Returns the raw override policy for an account.
    /// @param account Address to inspect.
    function rawPolicyOf(address account) external view returns (Policy memory) {
        return _policies[account];
    }

    /// @notice Returns the rolling bucket for an account.
    /// @param account Address to inspect.
    function bucketOf(address account) external view returns (Bucket memory) {
        return _buckets[account];
    }

    /// @notice Returns the effective policy for multiple accounts.
    /// @param accounts Addresses to inspect.
    function policiesOf(address[] calldata accounts) external view returns (Policy[] memory result) {
        result = new Policy[](accounts.length);
        for (uint256 i = 0; i < accounts.length; i++) {
            result[i] = _effectivePolicy(accounts[i]);
        }
    }

    /// @notice Returns the capacity left for an account without consuming it.
    /// @param account Address to inspect.
    function remainingFor(address account) external view returns (uint32) {
        if (paused) {
            return 0;
        }
        Policy memory policy = _effectivePolicy(account);
        if (!policy.enabled) {
            return 0;
        }
        Bucket storage bucket = _buckets[account];
        uint64 current = uint64(block.number);
        uint32 used = BlockWindowMath.isExpired(bucket.windowStart, current, policy.windowBlocks) ? 0 : bucket.used;
        return BlockWindowMath.remaining(policy.limit, used);
    }

    function _effectivePolicy(address account) internal view returns (Policy memory) {
        if (_hasCustomPolicy[account]) {
            return _policies[account];
        }
        return _defaultPolicy;
    }

    function _validatePolicy(uint32 limit, uint32 windowBlocks, bool enabled) internal pure {
        if (!enabled) {
            if (limit != 0 || windowBlocks != 0) {
                revert InvalidPolicy();
            }
            return;
        }
        if (limit == 0 || limit > MAX_LIMIT) {
            revert InvalidLimit();
        }
        if (windowBlocks == 0 || windowBlocks > MAX_WINDOW_BLOCKS) {
            revert InvalidWindow();
        }
    }
}
