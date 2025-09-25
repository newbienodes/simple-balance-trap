#!/usr/bin/env bash
set -euo pipefail

# Usage: source .env first or export RPC_URL and PRIVATE_KEY
RPC=${RPC_URL:-http://127.0.0.1:8545}
PK=${PRIVATE_KEY:-}
if [ -z "$PK" ]; then echo "Export PRIVATE_KEY first"; exit 1; fi

echo "[*] building"
forge build

# deploy MockERC20 protected token
echo "[*] deploy ProtectedToken (PROT)"
PROT_ADDR=$(forge create src/MockERC20.sol:MockERC20 --rpc-url $RPC --private-key $PK --constructor-args "ProtectedToken" "PROT" --broadcast --legacy --json | jq -r .contractAddress)
echo "ProtectedToken: $PROT_ADDR"

# deploy MockERC20 honey token (optional)
echo "[*] deploy HoneyToken (HNY)"
HNY_ADDR=$(forge create src/MockERC20.sol:MockERC20 --rpc-url $RPC --private-key $PK --constructor-args "HoneyToken" "HNY" --broadcast --legacy --json | jq -r .contractAddress)
echo "HoneyToken: $HNY_ADDR"

# deploy trap: args = protectedToken, target, rescue, thresholdPercent, cooldownBlocks, onlyOperator
TARGET_ADDR=${TARGET:-}
RESCUE_ADDR=${RESCUE:-}
if [ -z "$TARGET_ADDR" ] || [ -z "$RESCUE_ADDR" ]; then echo "Set TARGET and RESCUE env vars"; exit 1; fi

echo "[*] deploy SimpleBalanceTrap"
TRAP_ADDR=$(forge create src/SimpleBalanceTrap.sol:SimpleBalanceTrap --rpc-url $RPC --private-key $PK --constructor-args $PROT_ADDR $TARGET_ADDR $RESCUE_ADDR 20 8 true --broadcast --legacy --json | jq -r .contractAddress)

echo "Trap deployed at: $TRAP_ADDR"

echo "Write values to .env"
cat > .env <<EOF
RPC_URL=$RPC
PRIVATE_KEY=$PK
OPERATOR=$PK # replace with operator address if different
TARGET=$TARGET_ADDR
RESCUE=$RESCUE_ADDR
PROTECTED_TOKEN=$PROT_ADDR
TRAP_ADDRESS=$TRAP_ADDR
EOF

echo "[*] minting PROT to target"
cast send $PROT_ADDR "mint(address,uint256)" $TARGET_ADDR 10000000000000000000000 --rpc-url $RPC --private-key $PK

# have target approve trap (we need TARGET private key for this step in local test)
if [ -n "${TARGET_PK:-}" ]; then
  echo "[*] approve trap allowance from TARGET"
  cast send $PROT_ADDR "approve(address,uint256)" $TRAP_ADDR 0xffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff --rpc-url $RPC --private-key $TARGET_PK
else
  echo "[*] WARNING: TARGET_PK not set; please approve trap from the target account manually"
fi

# snapshot
echo "[*] snapshot from operator"
cast send $TRAP_ADDR "snapshot()" --rpc-url $RPC --private-key $PK

# simulate drain: if TARGET_PK present
if [ -n "${TARGET_PK:-}" ]; then
  echo "[*] simulate drain (transfer 25% from target)"
  # get balance
  BAL=$(cast call $PROT_ADDR "balanceOf(address)(uint256)" $TARGET_ADDR --rpc-url $RPC)
  # compute 25%
  DRAIN=$(python3 - <<PY
bal=$BAL
print(int(int(bal)*25/100))
PY
)
  cast send $PROT_ADDR "transfer(address,uint256)" 0x1111111111111111111111111111111111111111 $DRAIN --rpc-url $RPC --private-key $TARGET_PK
  echo "[*] call checkAndRescue()"
  cast send $TRAP_ADDR "checkAndRescue()" --rpc-url $RPC --private-key $PK
  echo "[*] done. check rescue balance:"
  cast call $PROT_ADDR "balanceOf(address)(uint256)" $RESCUE_ADDR --rpc-url $RPC
else
  echo "[*] No TARGET_PK provided. Manual simulate steps needed."
fi
