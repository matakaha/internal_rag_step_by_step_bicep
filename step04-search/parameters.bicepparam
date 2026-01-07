using './main.bicep'

// ============================================================================
// AI Searchのパラメータファイル
// ============================================================================

// デプロイ先のリージョン
param location = 'japaneast'

// 環境名
param environmentName = 'dev'

// Step 01で作成したVNet名
param vnetName = 'vnet-internal-rag-dev'

// Step 02で作成したStorage Account名
param storageAccountName = 'stinternalragdev'

// AI Search名
param searchServiceName = 'srch-internal-rag-dev'

// AI Search SKU (学習用はbasic、本番はstandard以上を推奨)
param searchSku = 'basic'

// タグ
param tags = {
  Environment: 'Development'
  Project: 'Internal RAG'
  ManagedBy: 'Bicep'
  CostCenter: 'IT'
  Step: '04-Search'
}
