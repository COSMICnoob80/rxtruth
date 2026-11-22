#!/bin/bash
# oracle-capacity-poll.sh -- auto-grab an Oracle Always Free A1.Flex instance.
#
# Oracle A1 (ARM) capacity opens and closes all day. This rotates through every
# availability domain in the home region and retries until a launch succeeds.
#
# As of June 2026 the Always Free A1 allowance is 2 OCPU / 12 GB TOTAL (it was
# 4 / 24). Requesting more than that fails with a limit error, not a capacity one.
#
# Prereqs (one-time, in the Oracle console):
#   1. Profile (top-right) -> My profile -> API keys -> Add API key -> Generate key pair
#      Download the private key, note the fingerprint / tenancy OCID / user OCID.
#   2. Install OCI CLI and run: oci setup config  (writes ~/.oci/config)
#
# Usage:
#   OCI_COMPARTMENT_ID=ocid1.compartment.oc1..xxxx \
#   OCI_SUBNET_ID=ocid1.subnet.oc1..xxxx \
#   OCI_SSH_KEY_FILE=$HOME/.ssh/id_ed25519.pub \
#   bash scripts/oracle-capacity-poll.sh
#
# Ctrl-C to stop. Leaves the instance running once created.
set -uo pipefail

OCI="${OCI:-oci}"
COMPARTMENT="${OCI_COMPARTMENT_ID:-}"
SUBNET="${OCI_SUBNET_ID:-}"
SSH_KEY_FILE="${OCI_SSH_KEY_FILE:-$HOME/.ssh/id_ed25519.pub}"
SHAPE="${OCI_SHAPE:-VM.Standard.A1.Flex}"
# Defaults sit at the full Always Free allowance (2 OCPU / 12 GB). Drop to
# OCI_OCPUS=1 OCI_MEM_GB=6 when capacity is tight -- smaller shapes are easier
# to place, and you can resize up once the instance is RUNNING.
OCPUS="${OCI_OCPUS:-2}"
MEM_GB="${OCI_MEM_GB:-12}"
IMAGE="${OCI_IMAGE_ID:-}"
DISPLAY_NAME="${OCI_INSTANCE_NAME:-rxtruth}"
INTERVAL="${OCI_POLL_INTERVAL:-60}"
# Comma-separated AD list override; otherwise all ADs are discovered.
ADS="${OCI_ADS:-}"

if [ -z "$COMPARTMENT" ] || [ -z "$SUBNET" ]; then
  echo "ERROR: set OCI_COMPARTMENT_ID and OCI_SUBNET_ID" >&2
  echo "  Find them: Console -> Identity -> Compartments, and Networking -> VCN -> Subnets" >&2
  exit 2
fi
if ! command -v "$OCI" >/dev/null 2>&1; then
  echo "ERROR: OCI CLI not found at '$OCI'." >&2
  exit 2
fi
if ! [ -f "$SSH_KEY_FILE" ]; then
  echo "ERROR: SSH public key not found: $SSH_KEY_FILE" >&2
  exit 2
fi

# Preflight auth. The CLI prints "Could not find config file ... [Y/n]:" to
# stdout, so a naive capture would treat that text as a real ID or AD name.
# Fail here, before anything is resolved, instead of launching with garbage.
if ! "$OCI" iam availability-domain list \
      --compartment-id "$COMPARTMENT" \
      --query 'data[0].name' --raw-output 2>/dev/null | grep -qE '^.+:AD-'; then
  echo "ERROR: OCI CLI is not authenticated for this tenancy." >&2
  echo "  Run: oci setup config      (or export OCI_CLI_* vars)" >&2
  echo "  Config must be at ~/.oci/config" >&2
  exit 1
fi

# Resolve Ubuntu image. Oracle renamed/rotated the Canonical images, so try a
# descending list of display names instead of betting on one exact string.
if [ -z "$IMAGE" ]; then
  echo "==> Resolving Ubuntu image"
  IMAGE=""
  for OS_NAME in "Canonical Ubuntu" "Ubuntu" "Canonical Ubuntu Minimal" \
                 "Oracle Linux" "Oracle Linux 8"; do
    IMAGE=$("$OCI" compute image list \
      --compartment-id "$COMPARTMENT" \
      --operating-system "$OS_NAME" \
      --shape "$SHAPE" \
      --sort-by TIMECREATED --sort-order DESC \
      --query 'data[0].id' --raw-output 2>/dev/null || true)
    if [ -n "$IMAGE" ] && [ "$IMAGE" != "null" ]; then
      echo "    using OS='$OS_NAME'"
      break
    fi
    IMAGE=""
  done
  if [ -z "$IMAGE" ] || [ "$IMAGE" = "null" ]; then
    # Last resort: any image the console would offer for this shape.
    IMAGE=$("$OCI" compute image list \
      --compartment-id "$COMPARTMENT" \
      --shape "$SHAPE" \
      --sort-by TIMECREATED --sort-order DESC \
      --query 'data[0].id' --raw-output 2>/dev/null || true)
  fi
  # Only a real OCID may reach --image-id.
  if ! printf '%s' "$IMAGE" | grep -qE '^ocid1\.image\.'; then
    echo "ERROR: could not resolve a valid image OCID for $SHAPE (got: ${IMAGE:-empty})." >&2
    echo "  Set OCI_IMAGE_ID manually, or check the console lists images." >&2
    exit 2
  fi
fi

# Resolve availability domains. Oracle's own guidance is to retry a different AD
# on OUT_OF_HOST_CAPACITY, so we cycle through all of them rather than one.
if [ -z "$ADS" ]; then
  ADS=$("$OCI" iam availability-domain list \
    --compartment-id "$COMPARTMENT" \
    --query 'data[].name' --raw-output 2>/dev/null \
    | tr '\n' ',' | sed 's/,$//' || true)
fi
if [ -z "$ADS" ]; then
  echo "ERROR: no availability domains found for this tenancy." >&2
  echo "  Set OCI_ADS explicitly, or check the home region is provisioned." >&2
  exit 2
fi
IFS=',' read -r -a AD_LIST <<< "$ADS"

echo "==> ADs to cycle: ${AD_LIST[*]}"
echo "==> Shape: $SHAPE  ${OCPUS} OCPU / ${MEM_GB} GB"
echo "==> Polling every ${INTERVAL}s. Ctrl-C to stop."
echo ""

attempt=0
while true; do
  attempt=$((attempt + 1))
  # Round-robin: try every AD before repeating any.
  AD="${AD_LIST[$(( (attempt - 1) % ${#AD_LIST[@]} ))]}"
  printf '[%s] attempt %d (AD: %s) ... ' "$(date +%H:%M:%S)" "$attempt" "$AD"

  OUT=$("$OCI" compute instance launch \
    --compartment-id "$COMPARTMENT" \
    --availability-domain "$AD" \
    --shape "$SHAPE" \
    --shape-config "{\"ocpus\": $OCPUS, \"memoryInGBs\": $MEM_GB}" \
    --image-id "$IMAGE" \
    --subnet-id "$SUBNET" \
    --assign-public-ip true \
    --display-name "$DISPLAY_NAME" \
    --metadata "{\"ssh_authorized_keys\": \"$(cat "$SSH_KEY_FILE")\"}" \
    --wait-for-state RUNNING \
    --query 'data.id' --raw-output 2>&1)

  if echo "$OUT" | grep -q '^ocid1.instance'; then
    echo "SUCCESS"
    INSTANCE_ID="$OUT"
    echo ""
    echo "======================================================"
    echo "  INSTANCE CREATED: $INSTANCE_ID"
    echo "======================================================"
    sleep 5
    IP=$("$OCI" compute instance list-vnics \
      --instance-id "$INSTANCE_ID" \
      --query 'data[0]."public-ip"' --raw-output 2>/dev/null || echo "")
    echo "  PUBLIC IP: ${IP:-<check console>}"
    echo "  SSH:       ssh ubuntu@${IP:-<ip>}"
    echo ""
    echo "  NEXT: open port 3001 (VCN security list), then run scripts/oracle-deploy-remote.sh"
    exit 0
  fi

  if echo "$OUT" | grep -qi 'out of host capacity\|OutOfCapacity\|out of capacity'; then
    echo "no capacity - next AD"
  else
    echo "error:"
    echo "$OUT" | head -5
    # Non-capacity errors won't fix themselves; stop so the user can correct config
    if echo "$OUT" | grep -qi 'NotAuthorized\|not authorized\|CannotAuthenticate\|config file'; then
      echo "" >&2
      echo "!! Auth error - run 'oci setup config' and confirm ~/.oci/config." >&2
      exit 1
    fi
    if echo "$OUT" | grep -qi 'limit\|LimitExceeded'; then
      echo "" >&2
      echo "!! Service limit hit - Always Free A1 allows 2 OCPU / 12 GB TOTAL." >&2
      echo "   Lower OCI_OCPUS / OCI_MEM_GB, or free an existing instance." >&2
      exit 1
    fi
  fi

  sleep "$INTERVAL"
done
