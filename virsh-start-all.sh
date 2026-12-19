#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail
set -o errtrace

# VMs deliberately NOT started by this script -- i.e. not part of the set that
# normally runs. Start them by hand with `virsh start <vm>` when needed.
# Since 2026-12-19 the six legacy quant VMs (Kafka migrated to the per-env
# clusters; quant decommissioned): kept shut down, disks kept for a few weeks
# until they are deliberately deleted. Do NOT remove them from here before the
# disks are gone.
# 2026-11-15: nuke-boss, nuke-workspace, nuke-k3s-agent-0, nuke-k3s-dev-0 and
# nuke-k3s-prod-0 were undefined and their LVs removed.
EXCLUDE=(
  nuke-k3s-kafka-0
  nuke-k3s-kafka-1
  nuke-k3s-kafka-2
  nuke-k3s-master-0
  nuke-k3s-master-1
  nuke-k3s-master-2
)

for vm in $(virsh list --state-shutoff --name); do
  skip=0
  for ex in "${EXCLUDE[@]+"${EXCLUDE[@]}"}"; do
    if [[ "$vm" == "$ex" ]]; then
      skip=1
      break
    fi
  done
  if [[ $skip -eq 1 ]]; then
    echo "skip $vm (excluded)"
    continue
  fi
  virsh start "$vm"
done
