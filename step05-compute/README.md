# Step 05: Computeの構築

このステップでは、RAG アプリケーションの実行基盤として App Service（フロントエンド）と Azure Functions（バックエンド API）を、同一の App Service Plan 上にデプロイします。

## 学習目標

- App Service Plan（Linux）の作成
- App Service / Function App の作成と VNet 統合
- Private Endpoint + Private DNS による閉域アクセス

## 作成されるリソース

| リソース | 種類 | 目的 |
|---|---|---|
| App Service Plan | `Microsoft.Web/serverfarms` | App Service / Function App の共通基盤 |
| App Service | `Microsoft.Web/sites` | フロントエンド（Linux / Node.js） |
| Function App | `Microsoft.Web/sites` | バックエンド API（Linux / Python Functions） |
| Private Endpoint (App) | `Microsoft.Network/privateEndpoints` | App Service への閉域アクセス |
| Private Endpoint (Func) | `Microsoft.Network/privateEndpoints` | Function App への閉域アクセス |
| Role Assignment (Storage) | `Microsoft.Authorization/roleAssignments` | Function App に Storage Blob Data Owner を付与 |
| Role Assignment (OpenAI) | `Microsoft.Authorization/roleAssignments` | Function App に Cognitive Services OpenAI User を付与 |
| Role Assignment (Search - Function) | `Microsoft.Authorization/roleAssignments` | Function App に Search Index Data Reader を付与 |
| Role Assignment (Search - Foundry) | `Microsoft.Authorization/roleAssignments` | Azure OpenAI (Foundry) に Search Index Data Reader を付与 |

## 前提条件

- ✅ Step 01: ネットワーキング（VNet と `snet-app-integration` / `snet-private-endpoints` / Private DNS Zone `privatelink.azurewebsites.net`）
- ✅ Step 02: ストレージ（Functions 用 Storage Account）
- ✅ Step 03: Azure OpenAI Service
- ✅ Step 04: Azure AI Search Service

## デプロイ手順

### 1. パラメータファイルの編集

`parameters.bicepparam` を環境に合わせて編集します。

### 2. デプロイの実行

```powershell
$RESOURCE_GROUP = "rg-internal-rag-dev"
$ENV_NAME = "dev"

cd step05-compute

az deployment group create `
  --resource-group $RESOURCE_GROUP `
  --template-file main.bicep `
  --parameters parameters.bicepparam `
  --parameters vnetName="vnet-internal-rag-$ENV_NAME" `
  --parameters storageAccountName="stinternalrag$ENV_NAME" `
  --parameters openAIServiceName="aoai-internal-rag-$ENV_NAME" `
  --parameters searchServiceName="srch-internal-rag-$ENV_NAME"
```

### 3. デプロイ結果の確認

```powershell
# App Service
az webapp show `
  --resource-group $RESOURCE_GROUP `
  --name "app-internal-rag-$ENV_NAME" `
  --query "{name:name, state:state, httpsOnly:httpsOnly, publicNetworkAccess:publicNetworkAccess, linuxFxVersion:siteConfig.linuxFxVersion}" `
  --output table

# Function App
az functionapp show `
  --resource-group $RESOURCE_GROUP `
  --name "func-internal-rag-$ENV_NAME" `
  --query "{name:name, state:state, httpsOnly:httpsOnly, publicNetworkAccess:publicNetworkAccess, linuxFxVersion:siteConfig.linuxFxVersion}" `
  --output table

# Private Endpoint
az network private-endpoint list `
  --resource-group $RESOURCE_GROUP `
  --query "[?starts_with(name,'pe-app-') || starts_with(name,'pe-func-')].{name:name, status:privateLinkServiceConnections[0].privateLinkServiceConnectionState.status}" `
  --output table
```

## 実装上のポイント（Bicep の設定）

- App Service ランタイム: `NODE|24-lts`（`WEBSITE_NODE_DEFAULT_VERSION=~24`）
- Function App ランタイム: `Python|3.11`（Functions v4）
- 両方とも `publicNetworkAccess: 'Disabled'` で、Private Endpoint 経由のアクセスを前提
- Function App の `AzureWebJobsStorage` は Storage Account の接続文字列（アカウントキー）を設定
- CORS は両方とも `allowedOrigins: ['*']`
- `WEBSITE_DNS_SERVER=168.63.129.16` でAzure内部DNSを指定し、Private DNS Zone経由でプライベートエンドポイントにアクセス

### RBAC設定
- **Function App**:
  - Storage Blob Data Owner：Functionsのストレージアクセス用
  - Cognitive Services OpenAI User：Azure OpenAIアクセス用
  - Search Index Data Reader：Azure AI Searchアクセス用
- **Azure OpenAI (Foundry resource)**:
  - Search Index Data Reader：On Your Data機能でAzure AI Searchを利用する場合に必要

## 次のステップ

- [Step 06: Key Vault のデプロイ](../step06-keyvault/README.md)
