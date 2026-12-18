@echo off
setlocal enabledelayedexpansion

echo === ResortsLite build and push ===

rem Derive project name from pom.xml
powershell -NoProfile -Command "([xml](Get-Content -Raw pom.xml)).project.name" > "%TEMP%\pl-meta.tmp"
set /p PROJECT_NAME="" < "%TEMP%\pl-meta.tmp"
del "%TEMP%\pl-meta.tmp" 2>nul
if "!PROJECT_NAME!"=="" set "PROJECT_NAME=resortslite"

powershell -NoProfile -Command "$n='!PROJECT_NAME!'; $n.ToLower() -creplace '[^a-z0-9]+','-' -replace '^-+|-+$',''" > "%TEMP%\pl-image.tmp"
set /p IMAGE_NAME="" < "%TEMP%\pl-image.tmp"
del "%TEMP%\pl-image.tmp" 2>nul
if "!IMAGE_NAME!"=="" set "IMAGE_NAME=resortslite"

echo Project name: !PROJECT_NAME!
echo Image name: !IMAGE_NAME!

echo Select the registry
echo   1 AWS ECR
echo   2 Docker Hub
set /p REGISTRY_CHOICE="Enter choice (1/2): "

set "TARGET_REGISTRY="
if "!REGISTRY_CHOICE!"=="1" (
    set "TARGET_REGISTRY=ecr"
) else (
    if "!REGISTRY_CHOICE!"=="2" (
        set "TARGET_REGISTRY=hub"
    )
)

if "!TARGET_REGISTRY!"=="" (
    echo Invalid registry choice
    echo Choose 1 for AWS ECR or 2 for Docker Hub
    exit /b 1
)

set /p IMAGE_TAG="Enter IMAGE_TAG default latest: "

if "!TARGET_REGISTRY!"=="ecr" (
    set /p AWS_REGION="Enter AWS region default us-east-1"
    if "!AWS_REGION!"=="" set "AWS_REGION=us-east-1"
    set /p ECR_REPO="Enter ECR repository name default !IMAGE_NAME!"
    if "!ECR_REPO!"=="" set "ECR_REPO=!IMAGE_NAME!"
    aws sts get-caller-identity --query Account --output text > "%TEMP%\pl-acct.tmp"
    if !ERRORLEVEL! neq 0 (
        echo AWS CLI failed to resolve the account
        exit /b 1
    )
    set /p ACCOUNT_ID="" < "%TEMP%\pl-acct.tmp"
    del "%TEMP%\pl-acct.tmp" 2>nul
    set "REGISTRY_URL=!ACCOUNT_ID!.dkr.ecr.!AWS_REGION!.amazonaws.com"
    set "FULL_IMAGE_NAME=!REGISTRY_URL!/!ECR_REPO!:!IMAGE_TAG!"
) else (
    set /p DOCKER_USERNAME="Enter Docker Hub username"
    set /p DOCKER_PASSWORD="Enter Docker Hub password token"
    set "FULL_IMAGE_NAME=!DOCKER_USERNAME!/!IMAGE_NAME!:!IMAGE_TAG!"
)

powershell -NoProfile -Command "$t='!IMAGE_TAG!'; $t=$t.ToLower() -creplace '[^a-z0-9._-]+','-' -replace '^-+|-+$',''; if ([string]::IsNullOrWhiteSpace($t)) { 'latest' } else { $t }" > "%TEMP%\pl-tag.tmp"
set /p IMAGE_TAG="" < "%TEMP%\pl-tag.tmp"
del "%TEMP%\pl-tag.tmp" 2>nul
if "!IMAGE_TAG!"=="" set "IMAGE_TAG=latest"

if "!TARGET_REGISTRY!"=="ecr" (
    set "FULL_IMAGE_NAME=!REGISTRY_URL!/!ECR_REPO!:!IMAGE_TAG!"
) else (
    set "FULL_IMAGE_NAME=!DOCKER_USERNAME!/!IMAGE_NAME!:!IMAGE_TAG!"
)

echo Image: !FULL_IMAGE_NAME!
echo Building image
docker build -f Dockerfile -t "!FULL_IMAGE_NAME!" .
if !ERRORLEVEL! neq 0 (echo Docker build failed & exit /b 1)

if "!TARGET_REGISTRY!"=="ecr" (
    echo Logging in to AWS ECR
    aws ecr get-login-password --region !AWS_REGION! | docker login --username AWS --password-stdin !REGISTRY_URL!
    if !ERRORLEVEL! neq 0 (echo ECR login failed & exit /b 1)
    aws ecr describe-repositories --repository-names !ECR_REPO! --region !AWS_REGION! >nul 2>&1
    if !ERRORLEVEL! neq 0 (echo Creating ECR repository... & aws ecr create-repository --repository-name !ECR_REPO! --region !AWS_REGION!)
) else (
    echo Logging in to Docker Hub
    echo !DOCKER_PASSWORD! | docker login --username !DOCKER_USERNAME! --password-stdin
    if !ERRORLEVEL! neq 0 (echo Docker Hub login failed & exit /b 1)
)

echo Pushing !FULL_IMAGE_NAME!
docker push "!FULL_IMAGE_NAME!"
if !ERRORLEVEL! neq 0 (echo Docker push failed & exit /b 1)

echo Done
endlocal
