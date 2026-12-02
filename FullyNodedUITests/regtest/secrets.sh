#!/bin/zsh
# Sourced by node.sh and run.sh: where the harness keeps its secrets.
#
#   fntest.secret    the regtest RPC user's password (node.sh makes it on first use)
#   rpcauth.fntest   the matching rpcauth= line for bitcoin.conf
#   applock.secret   optional: the app password, for a simulator whose Fully Noded has a lock
#
# Not in $FNUI_WORK: that defaults to $TMPDIR, which macOS purges of files it hasn't seen used
# for a few days. A purged secret meant a new password, and every simulator that had saved the
# Regtest node with the old one then failed to connect ("rpc credentials are incorrect").
# Chains, builds and logs stay in $FNUI_WORK, where losing them only costs a rebuild.
SECRETS=${FNUI_SECRETS:-$HOME/Library/Application Support/FullyNoded-UITests}
mkdir -p "$SECRETS"; chmod 700 "$SECRETS"

# Secrets an earlier version left in $FNUI_WORK: moved, not remade, so the simulators' saved
# Regtest node keeps working. Only as a pair, so the password always matches its rpcauth line.
() {
  local work=${FNUI_WORK:-${TMPDIR%/}/fnui}
  if [[ -f $work/fntest.secret && -f $work/rpcauth.fntest && ! -f "$SECRETS/fntest.secret" ]]; then
    mv $work/fntest.secret $work/rpcauth.fntest "$SECRETS/"
  fi
  if [[ -f $work/applock.secret && ! -f "$SECRETS/applock.secret" ]]; then
    mv $work/applock.secret "$SECRETS/"
  fi
}
