using './main.bicep'

// ============================================================================
// Microsoft Foundryのパラメータファイル
// ============================================================================

// デプロイ先のリージョン
param location = 'japaneast'

// 環境名
param environmentName = 'dev'

// Step 01で作成したVNet名
param vnetName = 'vnet-internal-rag-dev'

// Microsoft Foundry resource名（Azure portal上では "AIServices" と表示されます）
param foundryName = 'ai-internal-rag-dev'

// Microsoft Foundry Project名
param projectName = 'aiproj-internal-rag-dev'

// Application Insights名
param appInsightsName = 'appi-internal-rag-dev'

// GPTモデルのデプロイメント名
param gpt4DeploymentName = 'gpt-4o-mini'

// GPTモデル名とバージョン
param gpt4ModelName = 'gpt-4o-mini'
param gpt4ModelVersion = '2024-07-18'

// Embeddingモデルのデプロイメント名
param embeddingDeploymentName = 'text-embedding-ada-002'

// Embeddingモデル名とバージョン
param embeddingModelName = 'text-embedding-ada-002'
param embeddingModelVersion = '2'

// タグ
param tags = {
  Environment: 'Development'
  Project: 'Internal RAG'
  ManagedBy: 'Bicep'
  CostCenter: 'IT'
  Step: '03-Microsoft-Foundry'
}
