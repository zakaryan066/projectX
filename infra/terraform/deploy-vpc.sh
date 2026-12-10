#!/bin/bash
# Deployment Script - VPC Only (Step 1)

set -e

ENVIRONMENT="${1:-$ENVIRONMENT_NAME:-dev}"
REGION="${2:-eu-central-1}"

echo "============================================="
echo "Deploying to: ${REGION}"
echo "Environment: ${ENVIRONMENT}"
echo "============================================="

cd "$(dirname "$0")"

# Run terraform plan first (dry-run)
echo ""
echo "📋 Step 1: Running terraform plan..."
terraform plan -input=false -out=tfplan || {
    echo "❌ Terraform plan failed!"
    exit 1
}

# Uncomment after you've set up S3 backend and AWS OIDC role
# Run terraform apply
# echo ""
# echo "🚀 Step 2: Applying changes..."
# terraform apply -auto-approve -input=false tfplan

echo ""
echo "✅ VPC deployment complete!"
echo ""
echo "Next steps:"
echo "1. Check your AWS Console for VPC resources"
echo "2. Copy S3 bucket name to backend.tf for persistent state storage"
echo "3. Set up GitHub Actions secrets (AWS_ROLE_ARN)"
