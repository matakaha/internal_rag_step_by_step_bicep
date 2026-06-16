// ============================================================================
// Step 04: AI Searchの構築
// ============================================================================
// このBicepファイルは、AI Search環境を構築します
// - AI Search Service
// - Private Endpoint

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

@description('AI Search名')
param searchServiceName string = 'srch-internal-rag-${environmentName}'

@description('AI Search SKU')
@allowed([
  'basic'
  'standard'
  'standard2'
  'standard3'
])
param searchSku string = 'basic'

@description('Storage Account名 (Step 02で作成)')
param storageAccountName string

@description('タグ')
param tags object = {
  Environment: environmentName
  Project: 'Internal RAG'
  ManagedBy: 'Bicep'
}

// ============================================================================
// 変数
// ============================================================================

var privateEndpointName = 'pe-search-${environmentName}'

// Storage Blob Data Reader ロールID
var storageBlobDataReaderRoleId = '2a2b9908-6ea1-4ae2-8e65-a410df84e7d1'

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

resource privateDnsZone 'Microsoft.Network/privateDnsZones@2020-06-01' existing = {
  name: 'privatelink.search.windows.net'
}

resource storageAccount 'Microsoft.Storage/storageAccounts@2023-05-01' existing = {
  name: storageAccountName
}

// ============================================================================
// AI Search Service
// ============================================================================

resource searchService 'Microsoft.Search/searchServices@2024-06-01-preview' = {
  name: searchServiceName
  location: location
  tags: tags
  sku: {
    name: searchSku
  }
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    publicNetworkAccess: 'disabled'
    replicaCount: 1
    partitionCount: 1
    hostingMode: 'default'
    semanticSearch: 'free'
    disableLocalAuth: true
    authOptions: {
      aadOrApiKey: {
        aadAuthFailureMode: 'http401WithBearerChallenge'
      }
    }
    networkRuleSet: {
      bypass: 'None'
      ipRules: []
    }
  }
}

// ============================================================================
// RBAC: AI SearchにStorage Blob Data Reader権限を付与
// ============================================================================

resource searchToStorageRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(storageAccount.id, searchService.id, storageBlobDataReaderRoleId)
  scope: storageAccount
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', storageBlobDataReaderRoleId)
    principalId: searchService.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

// ============================================================================
// Private Endpoint
// ============================================================================

resource privateEndpoint 'Microsoft.Network/privateEndpoints@2023-11-01' = {
  name: privateEndpointName
  location: location
  tags: tags
  properties: {
    subnet: {
      id: privateEndpointSubnet.id
    }
    privateLinkServiceConnections: [
      {
        name: privateEndpointName
        properties: {
          privateLinkServiceId: searchService.id
          groupIds: [
            'searchService'
          ]
        }
      }
    ]
  }
}

resource privateDnsZoneGroup 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-11-01' = {
  parent: privateEndpoint
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'config1'
        properties: {
          privateDnsZoneId: privateDnsZone.id
        }
      }
    ]
  }
}

// ============================================================================
// 出力
// ============================================================================

@description('AI SearchのリソースID')
output searchServiceId string = searchService.id

@description('AI Search名')
output searchServiceName string = searchService.name

@description('AI Search Endpoint')
output searchServiceEndpoint string = 'https://${searchService.name}.search.windows.net'

@description('Managed Identity Principal ID')
output searchPrincipalId string = searchService.identity.principalId
