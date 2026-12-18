#!/bin/bash

set -e
set -o pipefail

echo "=============================================="
echo " ResortsLite - deploy to AWS EKS"
echo "=============================================="

# Derive the deployment namespace from pom.xml (fall back to resortslite)
PROJECT_NAME=$(sed -n 's:.*<name>\([^<]*\)</name>.*:\1:p' pom.xml | head -1)
PROJECT_NAME=${PROJECT_NAME:-resortslite}
NAME=$(echo "$PROJECT_NAME" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-*//;s/-*$//')

echo "Project: $PROJECT_NAME"

read -p "Enter AWS region: " AWS_REGION || true
read -p "Enter EKS cluster name: " CLUSTER_NAME || true
read -p "Enter full image URI (registry/repo:tag): " IMAGE_URI || true

if [ -z "$AWS_REGION" ] || [ -z "$CLUSTER_NAME" ] || [ -z "$IMAGE_URI" ]; then
    echo "AWS region, cluster name and image URI are required." >&2
    exit 1
fi

read -p "Enter value for SPRING_DATASOURCE_URL (or press Enter to skip): " SPRING_DATASOURCE_URL || true
read -p "Enter value for SPRING_DATASOURCE_USERNAME (or press Enter to skip): " SPRING_DATASOURCE_USERNAME || true
read -p "Enter value for APP_PAYMENT_ENDPOINT (or press Enter to skip): " APP_PAYMENT_ENDPOINT || true
read -p "Enter value for APP_INVENTORY_ENDPOINT (or press Enter to skip): " APP_INVENTORY_ENDPOINT || true
read -p "Enter value for APP_NOTIFICATION_ENDPOINT (or press Enter to skip): " APP_NOTIFICATION_ENDPOINT || true

echo "Enter value for SPRING_DATASOURCE_PASSWORD (or press Enter to skip): "
read -s -r SPRING_DATASOURCE_PASSWORD || true
echo ""

# Keep the application's own defaults for anything left blank
SPRING_DATASOURCE_URL=${SPRING_DATASOURCE_URL:-jdbc:h2:mem:resortdb;DB_CLOSE_DELAY=-1}
SPRING_DATASOURCE_USERNAME=${SPRING_DATASOURCE_USERNAME:-sa}
APP_PAYMENT_ENDPOINT=${APP_PAYMENT_ENDPOINT:-http://payment-svc.internal:9090/charge}
APP_INVENTORY_ENDPOINT=${APP_INVENTORY_ENDPOINT:-http://inventory-svc.internal:8081/rooms}
APP_NOTIFICATION_ENDPOINT=${APP_NOTIFICATION_ENDPOINT:-http://notify.internal:7070/send}

echo ""
echo "Configuring kubectl for cluster $CLUSTER_NAME in region $AWS_REGION ..."
if ! aws eks update-kubeconfig --region "$AWS_REGION" --name "$CLUSTER_NAME"; then
    echo "Failed to configure kubectl for the EKS cluster. Check the AWS region, cluster name and AWS credentials." >&2
    exit 1
fi

echo "Checking kubectl connectivity ..."
if ! kubectl cluster-info; then
    echo "kubectl cannot reach the EKS cluster. Check IAM permissions and network access." >&2
    exit 1
fi

echo "Applying namespace $NAME ..."
if ! kubectl apply -f kubernetes/namespace.yaml; then
    echo "Failed to apply kubernetes/namespace.yaml" >&2
    exit 1
fi

echo "Creating secret $NAME-secrets ..."
if ! kubectl create secret generic "$NAME-secrets" --namespace "$NAME" --from-literal=SPRING_DATASOURCE_PASSWORD="$SPRING_DATASOURCE_PASSWORD" --dry-run=client -o yaml | kubectl apply -f -; then
    echo "Failed to create secret $NAME-secrets" >&2
    exit 1
fi

echo "Substituting placeholders ..."
sed -i.bak "s|{{IMAGE_URI}}|$IMAGE_URI|g" kubernetes/deployment.yaml
sed -i.bak "s|{{NAMESPACE}}|$NAME|g" kubernetes/deployment.yaml kubernetes/service.yaml kubernetes/ingress.yaml
sed -i.bak "s|{{SPRING_DATASOURCE_URL}}|$SPRING_DATASOURCE_URL|g" kubernetes/deployment.yaml
sed -i.bak "s|{{SPRING_DATASOURCE_USERNAME}}|$SPRING_DATASOURCE_USERNAME|g" kubernetes/deployment.yaml
sed -i.bak "s|{{APP_PAYMENT_ENDPOINT}}|$APP_PAYMENT_ENDPOINT|g" kubernetes/deployment.yaml
sed -i.bak "s|{{APP_INVENTORY_ENDPOINT}}|$APP_INVENTORY_ENDPOINT|g" kubernetes/deployment.yaml
sed -i.bak "s|{{APP_NOTIFICATION_ENDPOINT}}|$APP_NOTIFICATION_ENDPOINT|g" kubernetes/deployment.yaml
rm -f kubernetes/deployment.yaml.bak kubernetes/service.yaml.bak kubernetes/ingress.yaml.bak

echo "Applying deployment, service and ingress ..."
if ! kubectl apply -f kubernetes/deployment.yaml; then
    echo "Failed to apply kubernetes/deployment.yaml" >&2
    exit 1
fi
if ! kubectl apply -f kubernetes/service.yaml; then
    echo "Failed to apply kubernetes/service.yaml" >&2
    exit 1
fi
if ! kubectl apply -f kubernetes/ingress.yaml; then
    echo "Failed to apply kubernetes/ingress.yaml" >&2
    exit 1
fi

echo "Waiting for rollout ..."
if ! kubectl rollout status deployment/$NAME --namespace $NAME --timeout=180s; then
    echo "Deployment failed. You can roll back with:"
    echo "  kubectl rollout undo deployment/$NAME --namespace $NAME"
    exit 1
fi

echo "Showing pods, services and ingress ..."
kubectl get pods,svc,ingress --namespace $NAME

INGRESS_HOST=$(kubectl get ingress "$NAME-ingress" --namespace "$NAME" -o jsonpath='{.status.loadBalancer.ingress[0].hostname}{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
if [ -n "$INGRESS_HOST" ]; then
    echo "Application URL: http://$INGRESS_HOST"
else
    echo "Ingress URL is still pending. Check:"
    echo "  kubectl get ingress $NAME-ingress --namespace $NAME"
fi

echo ""
echo "Deployment complete."
