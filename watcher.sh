#!/usr/bin/env bash
set -euo pipefail
set -a; source .env; set +a

THRESHOLD_PERCENT=${THRESHOLD_PERCENT:-20}
SLEEP=${SLEEP:-10}

while true; do
  CUR=$(cast call $PROTECTED_TOKEN "balanceOf(address)(uint256)" $TARGET --rpc-url $RPC_URL)
  SNAP=$(cast call $TRAP_ADDRESS "lastSnapshot()(uint256)" --rpc-url $RPC_URL)
  if [ "$SNAP" = "0" ]; then
    echo "snapshot empty -> calling snapshot()"
    cast send $TRAP_ADDRESS "snapshot()" --rpc-url $RPC_URL --private-key $PRIVATE_KEY
  else
    DIFF=$(( (SNAP - CUR) > 0 ? (SNAP - CUR) : 0 ))
    PCT=$(( DIFF * 100 / ( SNAP > 0 ? SNAP : 1 ) ))
    echo "snapshot=$SNAP cur=$CUR pct_drop=$PCT"
    if [ $PCT -ge $THRESHOLD_PERCENT ]; then
      echo "Triggering rescue"
      cast send $TRAP_ADDRESS "checkAndRescue()" --rpc-url $RPC_URL --private-key $PRIVATE_KEY
    fi
  fi
  sleep $SLEEP
done
