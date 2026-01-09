// ============================================================================
// Step 03: Microsoft Foundryの構築（AIServices + Projects）
// ============================================================================
// このBicepファイルは、Microsoft Foundry環境を構築します
// - Microsoft Foundry resource (Microsoft.CognitiveServices/accounts kind=AIServices)
// - Microsoft Foundry project (Microsoft.CognitiveServices/accounts/projects)
// - モデルデプロイメント (gpt-4o-mini / text-embedding-ada-002)
// - Private Endpoint (Foundry resource用)
// - Application Insights

targetScope = 'resourceGroup'

// ============================================================================
// パラメータ
// ============================================================================

@description('デプロイ先のリージョン')
param location string = resourceGroup().location

@description('環境名')
@minLength(3)
@maxLength(10)
param environmentName string

@description('Virtual Network名')
param vnetName string

@description('Microsoft Foundry resource名（Azure portal上では "AIServices" と表示されます）')
param foundryName string = 'ai-internal-rag-${environmentName}'

@description('Microsoft Foundry Project名')
param projectName string = 'aiproj-internal-rag-${environmentName}'

@description('Application Insights名')
param appInsightsName string = 'appi-internal-rag-${environmentName}'

@description('GPTモデルのデプロイメント名')
param gpt4DeploymentName string = 'gpt-4o-mini'

@description('GPTモデル名')
param gpt4ModelName string = 'gpt-4o-mini'

@description('GPTモデルバージョン')
param gpt4ModelVersion string = '2024-07-18'

@description('Embeddingモデルのデプロイメント名')
param embeddingDeploymentName string = 'text-embedding-ada-002'

@description('Embeddingモデル名')
param embeddingModelName string = 'text-embedding-ada-002'

@description('Embeddingモデルバージョン')
param embeddingModelVersion string = '2'

@description('タグ')
param tags object = {
  Environment: environmentName
  Project: 'Internal RAG'
  ManagedBy: 'Bicep'
}

@description('既にソフト削除された Cognitive Services アカウントを復元する場合は true を指定してください（デフォルト: false）')
param openAiRestore bool = false

// ============================================================================
// 変数
// ============================================================================

var privateEndpointFoundryName = 'pe-foundry-${environmentName}'

var foundryProperties = openAiRestore ? {
  // Foundry resource として Projects を持つために必要
  allowProjectManagement: true

  // Private Endpoint 利用時の DNS 名（OpenAI API 用）
  customSubDomainName: foundryName

  // このサンプルは Entra ID / Managed Identity での利用を想定
  disableLocalAuth: true

  publicNetworkAccess: 'Disabled'
  networkAcls: {
    defaultAction: 'Deny'
  }

  restore: true
} : {
  allowProjectManagement: true
  customSubDomainName: foundryName
  disableLocalAuth: true
  publicNetworkAccess: 'Disabled'
  networkAcls: {
    defaultAction: 'Deny'
  }
}

// ============================================================================
// 既存リソースの参照
// ============================================================================

resource vnet 'Microsoft.Network/virtualNetworks@2023-11-01' existing = {
  name: vnetName
}

resource privateEndpointSubnet 'Microsoft.Network/virtualNetworks/subnets@2023-11-01' existing = {
  parent: vnet
  name: 'snet-private-endpoints'
}

resource privateDnsZoneOpenAi 'Microsoft.Network/privateDnsZones@2020-06-01' existing = {
  name: 'privatelink.openai.azure.com'
}

resource privateDnsZoneCognitiveServices 'Microsoft.Network/privateDnsZones@2020-06-01' existing = {
  name: 'privatelink.cognitiveservices.azure.com'
}

// ============================================================================
// Application Insights
// ============================================================================

resource appInsights 'Microsoft.Insights/components@2020-02-02' = {
  name: appInsightsName
  location: location
  tags: tags
  kind: 'web'
  properties: {
    Application_Type: 'web'
    publicNetworkAccessForIngestion: 'Enabled'
    publicNetworkAccessForQuery: 'Enabled'
  }
}

// ============================================================================
// Microsoft Foundry resource (AIServices)
// ============================================================================

resource foundryAccount 'Microsoft.CognitiveServices/accounts@2025-06-01' = {
  name: foundryName
  location: location
  tags: tags
  sku: {
    name: 'S0'
  }
  kind: 'AIServices'
  identity: {
    type: 'SystemAssigned'
  }
  properties: foundryProperties
}

// ============================================================================
// Microsoft Foundry project
// ============================================================================

resource foundryProject 'Microsoft.CognitiveServices/accounts/projects@2025-06-01' = {
  parent: foundryAccount
  name: projectName
  location: location
  tags: tags
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    displayName: projectName
    description: 'Internal RAG project'
  }
}

// ============================================================================
// モデルデプロイメント (Foundry resource 配下)
// ============================================================================

resource gpt4Deployment 'Microsoft.CognitiveServices/accounts/deployments@2023-05-01' = {
  parent: foundryAccount
  name: gpt4DeploymentName
  sku: {
    name: 'GlobalStandard'
    capacity: 10
  }
  properties: {
    model: {
      format: 'OpenAI'
      name: gpt4ModelName
      version: gpt4ModelVersion
    }
  }
  dependsOn: [
    foundryProject
  ]
}

resource embeddingDeployment 'Microsoft.CognitiveServices/accounts/deployments@2023-05-01' = {
  parent: foundryAccount
  name: embeddingDeploymentName
  sku: {
    name: 'GlobalStandard'
    capacity: 10
  }
  properties: {
    model: {
      format: 'OpenAI'
      name: embeddingModelName
      version: embeddingModelVersion
    }
  }
  dependsOn: [
    gpt4Deployment
  ]
}

// ============================================================================
// Private Endpoint for Microsoft Foundry resource
// ============================================================================

resource privateEndpointFoundry 'Microsoft.Network/privateEndpoints@2023-11-01' = {
  name: privateEndpointFoundryName
  location: location
  tags: tags
  properties: {
    subnet: {
      id: privateEndpointSubnet.id
    }
    privateLinkServiceConnections: [
      {
        name: privateEndpointFoundryName
        properties: {
          privateLinkServiceId: foundryAccount.id
          groupIds: [
            'account'
          ]
        }
      }
    ]
  }
  dependsOn: [
    embeddingDeployment
  ]
}

resource privateDnsZoneGroupFoundry 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-11-01' = {
  parent: privateEndpointFoundry
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'openai-config'
        properties: {
          privateDnsZoneId: privateDnsZoneOpenAi.id
        }
      }
      {
        name: 'cognitiveservices-config'
        properties: {
          privateDnsZoneId: privateDnsZoneCognitiveServices.id
        }
      }
    ]
  }
}

// ============================================================================
// 出力
// ============================================================================

@description('Microsoft Foundry resource (AIServices) のリソースID')
output foundryId string = foundryAccount.id

@description('Microsoft Foundry resource名')
output foundryName string = foundryAccount.name

@description('Microsoft Foundry project のリソースID')
output projectId string = foundryProject.id

@description('Microsoft Foundry project 名')
output projectName string = foundryProject.name

@description('Application InsightsのリソースID')
output appInsightsId string = appInsights.id

@description('Azure OpenAI互換: リソース名（Foundry resource を返します）')
output openAiName string = foundryAccount.name

@description('Azure OpenAI互換: リソースID（Foundry resource を返します）')
output openAiId string = foundryAccount.id

@description('Azure OpenAI互換: Endpoint（Foundry resource の endpoint を返します）')
output openAiEndpoint string = foundryAccount.properties.endpoint

@description('gpt-4o-miniデプロイメント名')
output gpt4DeploymentName string = gpt4Deployment.name

@description('Embeddingデプロイメント名')
output embeddingDeploymentName string = embeddingDeployment.name
