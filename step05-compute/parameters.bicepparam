using './main.bicep'

// ============================================================================
// Computeのパラメータファイル
// ============================================================================

// デプロイ先のリージョン
param location = 'japaneast'

// 環境名
param environmentName = 'dev'

// Step 01で作成したVNet名
param vnetName = 'vnet-internal-rag-dev'

// Step 02で作成したStorage Account名 (Functions用)
param storageAccountName = 'stinternalragdev'

// Step 03で作成したAzure OpenAI Service名
param openAIServiceName = 'aoai-internal-rag-dev'

// Step 04で作成したAzure AI Search Service名
param searchServiceName = 'srch-internal-rag-dev'

// App Service Plan名
param appServicePlanName = 'asp-internal-rag-dev'

// App Service名 (フロントエンド)
param appServiceName = 'app-internal-rag-dev'

// Function App名 (バックエンドAPI)
param functionAppName = 'func-internal-rag-dev'

// App Service SKU
param appServiceSku = 'P0v3'

// タグ
param tags = {
  Environment: 'Development'
  Project: 'Internal RAG'
  ManagedBy: 'Bicep'
  CostCenter: 'IT'
  Step: '05-Compute'
}
