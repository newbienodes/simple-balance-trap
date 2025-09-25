// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IERC20 {
    function balanceOf(address account) external view returns (uint256);
    function allowance(address owner, address spender) external view returns (uint256);
    function transferFrom(address from, address to, uint256 value) external returns (bool);
    function transfer(address to, uint256 value) external returns (bool);
}

contract SimpleBalanceTrap {
    address public owner;
    IERC20 public protectedToken;
    address public target;
    address public rescue;

    uint256 public lastSnapshot;
    uint256 public thresholdPercent; // e.g. 20 == 20%
    uint256 public cooldownBlocks;
    uint256 public lastTriggeredBlock;

    bool public onlyOperator;
    mapping(address => bool) public operators;

    event SnapshotUpdated(uint256 balance);
    event Triggered(address caller, uint256 oldBalance, uint256 newBalance, uint256 recovered);
    event OperatorSet(address op, bool enabled);
    event OwnerChanged(address oldOwner, address newOwner);

    modifier onlyOwner() { require(msg.sender == owner, "only owner"); _; }
    modifier operatorOrOwner() {
        if (onlyOperator) {
            require(operators[msg.sender] || msg.sender == owner, "not operator/owner");
        }
        _;
    }

    constructor(
        address _protectedToken,
        address _target,
        address _rescue,
        uint256 _thresholdPercent,
        uint256 _cooldownBlocks,
        bool _onlyOperator
    ) {
        owner = msg.sender;
        protectedToken = IERC20(_protectedToken);
        target = _target;
        rescue = _rescue;
        thresholdPercent = _thresholdPercent;
        cooldownBlocks = _cooldownBlocks;
        onlyOperator = _onlyOperator;
        lastSnapshot = protectedToken.balanceOf(_target);
        lastTriggeredBlock = 0;
    }

    // Owner / operator management
    function setOwner(address newOwner) external onlyOwner {
        emit OwnerChanged(owner, newOwner);
        owner = newOwner;
    }

    function setOperator(address op, bool enabled) external onlyOwner {
        operators[op] = enabled;
        emit OperatorSet(op, enabled);
    }

    function setOnlyOperator(bool v) external onlyOwner { onlyOperator = v; }

    function updateParams(uint256 _thresholdPercent, uint256 _cooldownBlocks, address _rescue) external onlyOwner {
        thresholdPercent = _thresholdPercent;
        cooldownBlocks = _cooldownBlocks;
        rescue = _rescue;
    }

    // snapshot the current target balance (owner/operator)
    function snapshot() external operatorOrOwner {
        uint256 bal = protectedToken.balanceOf(target);
        lastSnapshot = bal;
        emit SnapshotUpdated(bal);
    }

    // internal safe ERC20 transferFrom attempt (best effort)
    function _safeTransferFrom(address tokenAddr, address from, address to, uint256 amount) internal returns (uint256) {
        if (amount == 0) return 0;
        uint256 allowed = IERC20(tokenAddr).allowance(from, address(this));
        if (allowed == 0) return 0;
        uint256 toTransfer = allowed;
        uint256 curBal = IERC20(tokenAddr).balanceOf(from);
        if (toTransfer > curBal) toTransfer = curBal;
        if (toTransfer == 0) return 0;
        (bool ok, bytes memory ret) = address(tokenAddr).call(abi.encodeWithSelector(IERC20.transferFrom.selector, from, to, toTransfer));
        if (!ok) return 0;
        if (ret.length > 0) {
            // decode as bool if possible
            bool succ;
            assembly {
                succ := mload(add(ret, 32))
            }
            if (!succ) return 0;
        }
        return toTransfer;
    }

    // public check and rescue — anyone or operator can call (based on onlyOperator flag)
    function checkAndRescue() external operatorOrOwner {
        require(block.number >= lastTriggeredBlock + cooldownBlocks, "cooldown");

        uint256 current = protectedToken.balanceOf(target);
        uint256 previous = lastSnapshot;

        if (previous == 0) {
            lastSnapshot = current;
            emit SnapshotUpdated(current);
            return;
        }

        if (current < previous) {
            uint256 diff = previous - current;
            uint256 percent = (diff * 100) / previous;
            if (percent >= thresholdPercent) {
                uint256 recovered = _safeTransferFrom(address(protectedToken), target, rescue, type(uint256).max);
                lastSnapshot = protectedToken.balanceOf(target);
                lastTriggeredBlock = block.number;
                emit Triggered(msg.sender, previous, current, recovered);
                return;
            }
        }

        lastSnapshot = current;
        emit SnapshotUpdated(current);
    }

    // owner emergency sweep (not for protected token)
    function sweepToken(address tokenAddr, address to, uint256 amount) external onlyOwner {
        require(tokenAddr != address(protectedToken), "no sweep protected token");
        (bool ok, bytes memory ret) = tokenAddr.call(abi.encodeWithSelector(IERC20.transfer.selector, to, amount));
        require(ok, "transfer failed");
        if (ret.length > 0) {
            bool r = abi.decode(ret, (bool));
            require(r, "transfer returned false");
        }
    }
}
