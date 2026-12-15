#!/usr/bin/env bash
# Builds an image with ACR Tasks and prints its digest-pinned reference.
# Only control-plane access is needed, so this also works for a private-only
# registry when an agent pool in the registry's virtual network is provided.
set -euo pipefail

if [[ $# -lt 4 || $# -gt 5 ]]; then
  echo "Usage: $0 <registry> <resource-group> <repository:tag> <context-dir> [agent-pool]" >&2
  exit 2
fi

registry=$1
resource_group=$2
image=$3
context=$4
agent_pool=${5:-}

repository=${image%:*}
tag=${image##*:}
if [[ $repository == "$image" || -z $tag || $tag == */* ]]; then
  echo "Image must be in repository:tag form: $image" >&2
  exit 2
fi

args=(
  --registry "$registry"
  --resource-group "$resource_group"
  --image "$image"
  --platform linux
  --no-logs
  --output json
)
if [[ -n $agent_pool ]]; then
  args+=(--agent-pool "$agent_pool")
fi

run=$(az acr build "${args[@]}" "$context")
run_id=$(jq -r '.runId' <<<"$run")
status=$(jq -r '.status' <<<"$run")

# Logs go to stderr so stdout carries only the image reference.
az acr task logs --registry "$registry" --resource-group "$resource_group" --run-id "$run_id" >&2 || true

if [[ $status != Succeeded ]]; then
  echo "ACR run $run_id finished with status $status." >&2
  exit 1
fi

digest=$(jq -r --arg repository "$repository" --arg tag "$tag" \
  'first(.outputImages[]? | select(.repository == $repository and .tag == $tag) | .digest) // empty' <<<"$run")
if [[ -z $digest ]]; then
  echo "ACR run $run_id did not report a digest for $image." >&2
  exit 1
fi

login_server=$(az acr show --name "$registry" --resource-group "$resource_group" --query loginServer --output tsv)
echo "$login_server/$repository@$digest"
