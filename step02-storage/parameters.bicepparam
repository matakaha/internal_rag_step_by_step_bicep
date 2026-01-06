using './main.bicep'

// ============================================================================
// ストレージのパラメータファイル
// ============================================================================

// デプロイ先のリージョン
param location = 'japaneast'

// 環境名
param environmentName = 'dev'

// Step 01で作成したVNet名
// Step 01のデプロイ結果から取得するか、同じ値を指定してください
param vnetName = 'vnet-internal-rag-dev'

// Storage Account名 (グローバルで一意、3-24文字、英数字のみ)
// 既定値: stinternalrag{environmentName}
// 必要に応じて変更してください
param storageAccountName = 'stinternalragdev'

// Storage AccountのSKU
// 開発環境: Standard_LRS
// 本番環境: Standard_GRS または Standard_RAGRS を推奨
param storageSku = 'Standard_LRS'

// RAGドキュメント用のBlobコンテナ名
param containerName = 'documents'

// タグ
param tags = {
  Environment: 'Development'
  Project: 'Internal RAG'
  ManagedBy: 'Bicep'
  CostCenter: 'IT'
  Step: '02-Storage'
}
