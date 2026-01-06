using './main.bicep'

// ============================================================================
// ネットワーク基盤のパラメータファイル
// ============================================================================
// このファイルの値を環境に合わせて編集してください

// デプロイ先のリージョン
param location = 'japaneast'

// 環境名 (dev, stg, prodなど)
// リソース名のサフィックスとして使用されます
param environmentName = 'dev'

// Virtual Networkのアドレス空間
// 将来の拡張を考慮して /16 を推奨
param vnetAddressPrefix = '10.0.0.0/16'

// Private Endpointサブネットのアドレス範囲
// Private Endpointごとに1つのIPアドレスを消費します
// 複数のPrivate Endpointをデプロイする予定の場合は十分な範囲を確保してください
param privateEndpointSubnetPrefix = '10.0.1.0/24'

// App Service vNet統合用サブネットのアドレス範囲
// App ServiceのvNet統合にはサブネット委任が必要です
param appIntegrationSubnetPrefix = '10.0.2.0/24'

// タグ
// すべてのリソースに適用されます
param tags = {
  Environment: 'Development'
  Project: 'Internal RAG'
  ManagedBy: 'Bicep'
  CostCenter: 'IT'
  Step: '01-Networking'
}
