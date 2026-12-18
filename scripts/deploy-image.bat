@echo off
setlocal enabledelayedexpansion

echo === ResortsLite deploy to AWS EKS ===

rem Derive the deployment name from pom.xml
powershell -NoProfile -Command "([xml](Get-Content -Raw pom.xml)).project.name" > "%TEMP%\di-meta.tmp"
set /p PROJECT_NAME="" < "%TEMP%\di-meta.tmp"
del "%TEMP%\di-meta.tmp" 2>nul
if "!PROJECT_NAME!"=="" set "PROJECT_NAME=resortslite"
powershell -NoProfile -Command "$n='!PROJECT_NAME!'; $n.ToLower() -creplace '[^a-z0-9]+','-' -replace '^-+|-+$',''" > "%TEMP%\di-name.tmp"
set /p NAME="" < "%TEMP%\di-name.tmp"
del "%TEMP%\di-name.tmp" 2>nul
if "!NAME!"=="" set "NAME=resortslite"

echo Project name: !PROJECT_NAME!
echo Namespace: !NAME!

set /p AWS_REGION="Enter AWS region: "
set /p CLUSTER_NAME="Enter EKS cluster name: "
set /p IMAGE_URI="Enter full image URI registry/repo:tag: "

if "!AWS_REGION!"=="" (
    echo AWS region is required
    exit /b 1
)
if "!CLUSTER_NAME!"=="" (
    echo EKS cluster name is required
    exit /b 1
)
if "!IMAGE_URI!"=="" (
    echo Image URI is required
    exit /b 1
)

set /p SPRING_DATASOURCE_URL="Enter value for SPRING_DATASOURCE_URL or press Enter to skip: "
set /p SPRING_DATASOURCE_USERNAME="Enter value for SPRING_DATASOURCE_USERNAME or press Enter to skip: "
set /p APP_PAYMENT_ENDPOINT="Enter value for APP_PAYMENT_ENDPOINT or press Enter to skip: "
set /p APP_INVENTORY_ENDPOINT="Enter value for APP_INVENTORY_ENDPOINT or press Enter to skip: "
set /p APP_NOTIFICATION_ENDPOINT="Enter value for APP_NOTIFICATION_ENDPOINT or press Enter to skip: "
set /p SPRING_DATASOURCE_PASSWORD="Enter value for SPRING_DATASOURCE_PASSWORD or press Enter to skip: "

if "!SPRING_DATASOURCE_URL!"=="" set "SPRING_DATASOURCE_URL=jdbc:h2:mem:resortdb;DB_CLOSE_DELAY=-1"
if "!SPRING_DATASOURCE_USERNAME!"=="" set "SPRING_DATASOURCE_USERNAME=sa"
if "!APP_PAYMENT_ENDPOINT!"=="" set "APP_PAYMENT_ENDPOINT=http://payment-svc.internal:9090/charge"
if "!APP_INVENTORY_ENDPOINT!"=="" set "APP_INVENTORY_ENDPOINT=http://inventory-svc.internal:8081/rooms"
if "!APP_NOTIFICATION_ENDPOINT!"=="" set "APP_NOTIFICATION_ENDPOINT=http://notify.internal:7070/send"

echo Configuring kubectl for cluster !CLUSTER_NAME! in region !AWS_REGION!
aws eks update-kubeconfig --region !AWS_REGION! --name !CLUSTER_NAME!
if !ERRORLEVEL! neq 0 (echo Failed to configure kubectl for the EKS cluster & exit /b 1)

echo Checking kubectl connectivity
kubectl cluster-info
if !ERRORLEVEL! neq 0 (echo kubectl cannot reach the EKS cluster & exit /b 1)

echo Applying namespace !NAME!
kubectl apply -f kubernetes/namespace.yaml
if !ERRORLEVEL! neq 0 (echo Namespace apply failed & exit /b 1)

echo Creating secret !NAME!-secrets
kubectl create secret generic !NAME!-secrets -n !NAME! --from-literal=SPRING_DATASOURCE_PASSWORD="!SPRING_DATASOURCE_PASSWORD!" --dry-run=client -o yaml | kubectl apply -f -
if !ERRORLEVEL! neq 0 (echo Secret creation failed & exit /b 1)

set "DY_IMAGE_URI=!IMAGE_URI!"
set "DY_NAMESPACE=!NAME!"
set "DY_SPRING_DATASOURCE_URL=!SPRING_DATASOURCE_URL!"
set "DY_SPRING_DATASOURCE_USERNAME=!SPRING_DATASOURCE_USERNAME!"
set "DY_APP_PAYMENT_ENDPOINT=!APP_PAYMENT_ENDPOINT!"
set "DY_APP_INVENTORY_ENDPOINT=!APP_INVENTORY_ENDPOINT!"
set "DY_APP_NOTIFICATION_ENDPOINT=!APP_NOTIFICATION_ENDPOINT!"

powershell -NoProfile -Command "$files=@('kubernetes\deployment.yaml','kubernetes\service.yaml','kubernetes\ingress.yaml'); foreach($f in $files){ if(Test-Path $f){ $c=[IO.File]::ReadAllText($f); $c=$c.Replace('{{IMAGE_URI}}',$env:DY_IMAGE_URI).Replace('{{NAMESPACE}}',$env:DY_NAMESPACE).Replace('{{SPRING_DATASOURCE_URL}}',$env:DY_SPRING_DATASOURCE_URL).Replace('{{SPRING_DATASOURCE_USERNAME}}',$env:DY_SPRING_DATASOURCE_USERNAME).Replace('{{APP_PAYMENT_ENDPOINT}}',$env:DY_APP_PAYMENT_ENDPOINT).Replace('{{APP_INVENTORY_ENDPOINT}}',$env:DY_APP_INVENTORY_ENDPOINT).Replace('{{APP_NOTIFICATION_ENDPOINT}}',$env:DY_APP_NOTIFICATION_ENDPOINT); [IO.File]::WriteAllText($f,$c) } }"
if !ERRORLEVEL! neq 0 (echo Placeholder substitution failed & exit /b 1)

echo Applying deployment
kubectl apply -f kubernetes/deployment.yaml
if !ERRORLEVEL! neq 0 (echo Deployment apply failed & exit /b 1)

echo Applying service
kubectl apply -f kubernetes/service.yaml
if !ERRORLEVEL! neq 0 (echo Service apply failed & exit /b 1)

echo Applying ingress
kubectl apply -f kubernetes/ingress.yaml
if !ERRORLEVEL! neq 0 (echo Ingress apply failed & exit /b 1)

echo Waiting for rollout
kubectl rollout status deployment/!NAME! -n !NAME! --timeout=180s
if !ERRORLEVEL! neq 0 (
    echo Deployment failed
    echo You can roll back with kubectl rollout undo deployment/!NAME! -n !NAME!
    exit /b 1
)

echo Showing pods services and ingress
kubectl get pods,svc,ingress -n !NAME!
if !ERRORLEVEL! neq 0 (echo Get resources failed & exit /b 1)

kubectl get ingress !NAME!-ingress -n !NAME! -o jsonpath='{.status.loadBalancer.ingress[0].hostname}{.status.loadBalancer.ingress[0].ip}' > "%TEMP%\di-host.tmp" 2>nul
set /p INGRESS_HOST="" < "%TEMP%\di-host.tmp"
del "%TEMP%\di-host.tmp" 2>nul

if "!INGRESS_HOST!"=="" (
    echo Ingress URL is still pending
    echo Check with kubectl get ingress !NAME!-ingress -n !NAME!
) else (
    echo Application URL
    echo   http://!INGRESS_HOST!
)

echo Deployment complete
endlocal
