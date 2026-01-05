# ステップバイステップデプロイガイド

このガイドでは、RAG閉域環境を段階的に構築します。各ステップごとにリソースをデプロイし、動作を確認しながら進めることができます。

## 前提条件

[前提条件ドキュメント](prerequisites.md)を参照し、全ての要件を満たしていることを確認してください。

## 準備

### 1. Azure CLIでログイン

```bash
az login
az account set --subscription <your-subscription-id>
```

### 2. リソースグループの作成

```bash
az group create \
  --name rg-rag-closed-dev \
  --location japaneast
```

### 3. 環境変数の設定

```bash
export RESOURCE_GROUP="rg-rag-closed-dev"
export LOCATION="japaneast"
export ENVIRONMENT="dev"
export PROJECT_NAME="ragclosed"
```

## Step 1: ネットワークのセットアップ

閉域環境のネットワークリソース（VNet、NAT Gateway、Subnets）を作成します。

### デプロイ

```bash
cd bicep/steps

az deployment group create \
  --resource-group $RESOURCE_GROUP \
  --template-file step1-network.bicep \
  --parameters \
    location=$LOCATION \
    environmentName=$ENVIRONMENT \
    projectName=$PROJECT_NAME
```

### 確認

```bash
# VNetの確認
az network vnet show \
  --resource-group $RESOURCE_GROUP \
  --name ${PROJECT_NAME}-${ENVIRONMENT}-vnet

# NAT Gatewayの確認
az network nat gateway show \
  --resource-group $RESOURCE_GROUP \
  --name ${PROJECT_NAME}-${ENVIRONMENT}-nat
```

### 出力の保存

後続のステップで使用するため、出力値を保存します：

```bash
VNET_ID=$(az deployment group show \
  --resource-group $RESOURCE_GROUP \
  --name step1-network \
  --query properties.outputs.vnetId.value -o tsv)

PE_SUBNET_ID=$(az deployment group show \
  --resource-group $RESOURCE_GROUP \
  --name step1-network \
  --query properties.outputs.privateEndpointSubnetId.value -o tsv)

DEFAULT_SUBNET_ID=$(az deployment group show \
  --resource-group $RESOURCE_GROUP \
  --name step1-network \
  --query properties.outputs.defaultSubnetId.value -o tsv)
```

## Step 2: ストレージアカウントのセットアップ

RAGで使用するドキュメント保存用のストレージアカウントを作成します。

### デプロイ

```bash
az deployment group create \
  --resource-group $RESOURCE_GROUP \
  --template-file step2-storage.bicep \
  --parameters \
    location=$LOCATION \
    environmentName=$ENVIRONMENT \
    projectName=$PROJECT_NAME \
    vnetId=$VNET_ID \
    privateEndpointSubnetId=$PE_SUBNET_ID
```

### 確認

```bash
STORAGE_NAME="${PROJECT_NAME}${ENVIRONMENT}st"

# ストレージアカウントの確認
az storage account show \
  --resource-group $RESOURCE_GROUP \
  --name $STORAGE_NAME

# Private Endpointの確認
az network private-endpoint show \
  --resource-group $RESOURCE_GROUP \
  --name ${STORAGE_NAME}-pe
```

### テストデータのアップロード

```bash
# サンプルドキュメントの作成
echo "これはRAGのテスト用ドキュメントです。" > sample.txt

# アップロード（Managed Identityまたはアクセスキーを使用）
az storage blob upload \
  --account-name $STORAGE_NAME \
  --container-name documents \
  --name sample.txt \
  --file sample.txt \
  --auth-mode login
```

## Step 3: Azure AI Foundry (OpenAI) のセットアップ

GPT-4oと埋め込みモデルをデプロイします。

### デプロイ

```bash
az deployment group create \
  --resource-group $RESOURCE_GROUP \
  --template-file step3-foundry.bicep \
  --parameters \
    location=$LOCATION \
    environmentName=$ENVIRONMENT \
    projectName=$PROJECT_NAME \
    vnetId=$VNET_ID \
    privateEndpointSubnetId=$PE_SUBNET_ID \
    modelName="gpt-4o" \
    modelVersion="2024-08-06"
```

### 確認

```bash
OPENAI_NAME="${PROJECT_NAME}-${ENVIRONMENT}-openai"

# OpenAIアカウントの確認
az cognitiveservices account show \
  --resource-group $RESOURCE_GROUP \
  --name $OPENAI_NAME

# デプロイ済みモデルの確認
az cognitiveservices account deployment list \
  --resource-group $RESOURCE_GROUP \
  --name $OPENAI_NAME
```

### 接続テスト

```bash
# エンドポイントとキーの取得
OPENAI_ENDPOINT=$(az cognitiveservices account show \
  --resource-group $RESOURCE_GROUP \
  --name $OPENAI_NAME \
  --query properties.endpoint -o tsv)

OPENAI_KEY=$(az cognitiveservices account keys list \
  --resource-group $RESOURCE_GROUP \
  --name $OPENAI_NAME \
  --query key1 -o tsv)

# ※閉域環境のため、VNet内からのみアクセス可能
```

## Step 4: Azure AI Search のセットアップ

ベクトル検索とインデックス作成のためのAI Searchを作成します。

### デプロイ

```bash
STORAGE_ID=$(az storage account show \
  --resource-group $RESOURCE_GROUP \
  --name $STORAGE_NAME \
  --query id -o tsv)

OPENAI_ID=$(az cognitiveservices account show \
  --resource-group $RESOURCE_GROUP \
  --name $OPENAI_NAME \
  --query id -o tsv)

az deployment group create \
  --resource-group $RESOURCE_GROUP \
  --template-file step4-search.bicep \
  --parameters \
    location=$LOCATION \
    environmentName=$ENVIRONMENT \
    projectName=$PROJECT_NAME \
    vnetId=$VNET_ID \
    privateEndpointSubnetId=$PE_SUBNET_ID \
    storageAccountId=$STORAGE_ID \
    storageAccountName=$STORAGE_NAME \
    openAiAccountId=$OPENAI_ID
```

### Shared Private Linkの承認

Shared Private Linkは手動で承認が必要です：

```bash
SEARCH_NAME="${PROJECT_NAME}-${ENVIRONMENT}-search"

# Shared Private Link接続の確認
az search shared-private-link-resource list \
  --resource-group $RESOURCE_GROUP \
  --service-name $SEARCH_NAME

# ストレージ側でShared Private Linkを承認
# Azure Portalから: Storage Account > Networking > Private endpoint connections
```

詳細は[プライベートインデックス構成ガイド](private-indexing.md)を参照してください。

### 確認

```bash
# Search Serviceの確認
az search service show \
  --resource-group $RESOURCE_GROUP \
  --name $SEARCH_NAME
```

## Step 5: Compute リソース (Container Apps) のセットアップ

RAGアプリケーションを実行するContainer Appsを作成します。

### デプロイ

```bash
az deployment group create \
  --resource-group $RESOURCE_GROUP \
  --template-file step5-compute.bicep \
  --parameters \
    location=$LOCATION \
    environmentName=$ENVIRONMENT \
    projectName=$PROJECT_NAME \
    vnetId=$VNET_ID \
    defaultSubnetId=$DEFAULT_SUBNET_ID \
    openAiAccountName=$OPENAI_NAME \
    searchServiceName=$SEARCH_NAME \
    storageAccountName=$STORAGE_NAME
```

### 確認

```bash
APP_NAME="${PROJECT_NAME}-${ENVIRONMENT}-app"

# Container Appの確認
az containerapp show \
  --resource-group $RESOURCE_GROUP \
  --name $APP_NAME

# ログの確認
az containerapp logs show \
  --resource-group $RESOURCE_GROUP \
  --name $APP_NAME
```

## Step 6: VM Runner (GitHub Actions) のセットアップ

GitHub Actions用のセルフホストランナーVMを作成します。

### デプロイ

```bash
az deployment group create \
  --resource-group $RESOURCE_GROUP \
  --template-file step6-runner.bicep \
  --parameters \
    location=$LOCATION \
    environmentName=$ENVIRONMENT \
    projectName=$PROJECT_NAME \
    defaultSubnetId=$DEFAULT_SUBNET_ID \
    adminUsername="azureuser" \
    adminPassword="YourSecurePassword123!@#"
```

### GitHub Runnerの設定

VMにログインしてGitHub Runnerを設定します：

```bash
VM_NAME="${PROJECT_NAME}-${ENVIRONMENT}-runner"

# VMへの接続（Azure Bastionまたはシリアルコンソールを使用）
az vm run-command invoke \
  --resource-group $RESOURCE_GROUP \
  --name $VM_NAME \
  --command-id RunShellScript \
  --scripts "cd /actions-runner && sudo -u azureuser ./config.sh --url https://github.com/YOUR_ORG/YOUR_REPO --token YOUR_GITHUB_TOKEN"
```

詳細は[GitHub OIDC統合ガイド](github-oidc.md)を参照してください。

## デプロイ完了後の確認

全てのステップが完了したら、以下を確認してください：

### 1. リソースの一覧

```bash
az resource list \
  --resource-group $RESOURCE_GROUP \
  --output table
```

### 2. Private Endpointの接続状態

```bash
az network private-endpoint list \
  --resource-group $RESOURCE_GROUP \
  --query "[].{Name:name, State:privateLinkServiceConnections[0].privateLinkServiceConnectionState.status}" \
  --output table
```

### 3. Managed Identityのロール割り当て

```bash
# Container AppのManaaged Identity
APP_IDENTITY=$(az containerapp show \
  --resource-group $RESOURCE_GROUP \
  --name $APP_NAME \
  --query identity.principalId -o tsv)

az role assignment list \
  --assignee $APP_IDENTITY \
  --all \
  --output table
```

## トラブルシューティング

### Private Endpoint接続が失敗する

- Private DNS Zoneが正しく設定されているか確認
- NSGルールが接続をブロックしていないか確認

### Shared Private Link承認が必要

- Azure Portalでストレージアカウントのネットワーク設定から手動承認

### Container Appが起動しない

- ログを確認: `az containerapp logs show`
- Managed Identityのロール割り当てを確認

## 次のステップ

- [プライベートインデックス構成](private-indexing.md) - AI Searchのインデックス作成
- [GitHub OIDC統合](github-oidc.md) - CI/CDパイプラインの構築
- RAGアプリケーションのデプロイ

## クリーンアップ

全てのリソースを削除する場合：

```bash
az group delete --name $RESOURCE_GROUP --yes --no-wait
```
