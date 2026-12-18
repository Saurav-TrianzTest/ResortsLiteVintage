#!/bin/bash

set -e

echo "=============================================="
echo " ResortsLite - build and push"
echo "=============================================="

# Derive the project name from pom.xml (fall back to resortslite)
PROJECT_NAME=$(sed -n 's:.*<name>\([^<]*\)</name>.*:\1:p' pom.xml | head -1)
PROJECT_NAME=${PROJECT_NAME:-resortslite}

echo "Project: $PROJECT_NAME"
IMAGE_NAME=$(echo "$PROJECT_NAME" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-*//;s/-*$//')

echo ""
echo "Select the registry:"
echo "  1) AWS ECR"
echo "  2) Docker Hub"
read -p "Enter choice (1/2): " REGISTRY_CHOICE

FULL_IMAGE_NAME=""

if [ "$REGISTRY_CHOICE" = "1" ]; then
    echo ""
    echo "--- AWS ECR registry details ---"
    read -p "Enter AWS region (default: us-east-1): " AWS_REGION
    AWS_REGION=${AWS_REGION:-us-east-1}
    read -p "Enter ECR repository name (default: $IMAGE_NAME): " ECR_REPO
    ECR_REPO=${ECR_REPO:-$IMAGE_NAME}
    echo "Resolving AWS account for REGISTRY_URL ..."
    ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
    REGISTRY_URL="$ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com"
    echo "Registry URL: $REGISTRY_URL"
    read -p "Enter IMAGE_TAG (default: latest): " IMAGE_TAG
    IMAGE_TAG=${IMAGE_TAG:-latest}
    IMAGE_TAG=$(echo "$IMAGE_TAG" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9._-' '-' | sed 's/^-*//;s/-*$//')
    IMAGE_TAG=${IMAGE_TAG:-latest}
    FULL_IMAGE_NAME="$REGISTRY_URL/$ECR_REPO:$IMAGE_TAG"
elif [ "$REGISTRY_CHOICE" = "2" ]; then
    echo ""
    echo "--- Docker Hub details ---"
    read -p "Enter Docker Hub username: " DOCKER_USERNAME
    read -s -p "Enter Docker Hub password (or token): " DOCKER_PASSWORD
    echo ""
    read -p "Enter IMAGE_TAG (default: latest): " IMAGE_TAG
    IMAGE_TAG=${IMAGE_TAG:-latest}
    IMAGE_TAG=$(echo "$IMAGE_TAG" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9._-' '-' | sed 's/^-*//;s/-*$//')
    IMAGE_TAG=${IMAGE_TAG:-latest}
    FULL_IMAGE_NAME="$DOCKER_USERNAME/$IMAGE_NAME:$IMAGE_TAG"
else
    echo "Invalid choice: $REGISTRY_CHOICE" >&2
    exit 1
fi

echo ""
echo "Image: $FULL_IMAGE_NAME"
echo "Building image ..."
docker build -f Dockerfile -t "$FULL_IMAGE_NAME" .

echo ""
if [ "$REGISTRY_CHOICE" = "1" ]; then
    echo "Logging in to AWS ECR (region: $AWS_REGION) ..."
    aws ecr get-login-password --region "$AWS_REGION" | docker login --username AWS --password-stdin "$REGISTRY_URL"
    aws ecr describe-repositories --repository-names "$ECR_REPO" --region "$AWS_REGION" >/dev/null 2>&1 || aws ecr create-repository --repository-name "$ECR_REPO" --region "$AWS_REGION"
else
    echo "Logging in to Docker Hub ..."
    echo "$DOCKER_PASSWORD" | docker login --username "$DOCKER_USERNAME" --password-stdin
fi

echo ""
echo "Pushing $FULL_IMAGE_NAME ..."
docker push "$FULL_IMAGE_NAME"

echo ""
echo "Done. Image pushed: $FULL_IMAGE_NAME"
