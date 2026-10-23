#!/bin/zsh
# Uploads content/ (manifest + remote-only tracks) to the RF-206 bucket and refreshes the manifest.
# Usage: scripts/upload-content.sh <stack-name>
# Deploy the stack first:
#   aws cloudformation deploy --stack-name rainfall-content --template-file infra/content-delivery.yaml
set -euo pipefail
cd "$(dirname "$0")/.."
stack=${1:?usage: scripts/upload-content.sh <stack-name>}

output() {
  aws cloudformation describe-stacks --stack-name "$stack" \
    --query "Stacks[0].Outputs[?OutputKey=='$1'].OutputValue" --output text
}
bucket=$(output BucketName)
distribution=$(output DistributionId)

# Tracks never change once published (new audio = new id), so they cache for a year.
aws s3 sync content/tracks "s3://$bucket/tracks" --exclude ".*" \
  --content-type audio/mp4 --cache-control "public, max-age=31536000, immutable"
# The manifest is the only thing that changes; keep it short-lived.
aws s3 cp content/manifest.json "s3://$bucket/manifest.json" \
  --content-type application/json --cache-control "public, max-age=300"
aws cloudfront create-invalidation --distribution-id "$distribution" --paths /manifest.json >/dev/null

echo "Uploaded. Set RF_CONTENT_BASE_URL to: $(output ContentBaseURL)"
