#!/usr/bin/env bash
# Deploys an image to an existing Container App, waits for the new revision to
# become ready, and checks the given HTTP paths on the app's ingress.
set -euo pipefail

if [[ $# -lt 3 ]]; then
  echo "Usage: $0 <app> <resource-group> <image> [health-path...]" >&2
  exit 2
fi

app=$1
resource_group=$2
image=$3
shift 3

az containerapp update --name "$app" --resource-group "$resource_group" --image "$image" --output none

for attempt in $(seq 1 30); do
  app_state=$(az containerapp show --name "$app" --resource-group "$resource_group" \
    --query "{latest: properties.latestRevisionName, ready: properties.latestReadyRevisionName, fqdn: properties.configuration.ingress.fqdn}" \
    --output json)
  latest=$(jq -r '.latest // empty' <<<"$app_state")
  ready=$(jq -r '.ready // empty' <<<"$app_state")
  fqdn=$(jq -r '.fqdn // empty' <<<"$app_state")
  revision_state=$(az containerapp revision show --name "$app" --resource-group "$resource_group" --revision "$latest" \
    --query properties.provisioningState --output tsv)

  if [[ $revision_state == Failed ]]; then
    echo "Revision $latest of $app failed to provision. The previous revision keeps serving traffic." >&2
    exit 1
  fi
  if [[ $latest == "$ready" ]]; then
    break
  fi
  if [[ $attempt == 30 ]]; then
    echo "Revision $latest of $app did not become ready in time." >&2
    exit 1
  fi
  echo "Waiting for revision $latest of $app to become ready ($attempt/30)..."
  sleep 10
done

deployed_image=$(az containerapp revision show --name "$app" --resource-group "$resource_group" --revision "$latest" \
  --query "properties.template.containers[0].image" --output tsv)
if [[ $deployed_image != "$image" ]]; then
  echo "Revision $latest of $app runs $deployed_image instead of $image." >&2
  exit 1
fi

for path in "$@"; do
  echo "Checking https://$fqdn$path"
  curl --fail --silent --show-error --output /dev/null --max-time 30 \
    --retry 6 --retry-delay 10 --retry-all-errors "https://$fqdn$path"
done

echo "$app is serving revision $latest with $image."
