// Step 4: Azure AI Search Setup
// Azure AI Search with Shared Private Linkを作成します

targetScope = 'resourceGroup'

@description('リソースグループの場所')
param location string = resourceGroup().location

@description('環境名 (dev, stg, prod等)')
param environmentName string = 'dev'

@description('プロジェクト名')
param projectName string = 'ragclosed'

@description('VNetのリソースID')
param vnetId string

@description('Private EndpointサブネットのリソースID')
param privateEndpointSubnetId string

@description('Storage AccountのリソースID')
param storageAccountId string

@description('Storage Account名')
param storageAccountName string

@description('OpenAI AccountのリソースID')
param openAiAccountId string

var searchServiceName = '${projectName}-${environmentName}-search'
var privateEndpointName = '${searchServiceName}-pe'
var privateDnsZoneName = 'privatelink.search.windows.net'

// Azure AI Search Service
resource searchService 'Microsoft.Search/searchServices@2023-11-01' = {
  name: searchServiceName
  location: location
  sku: {
    name: 'standard'
  }
  properties: {
    replicaCount: 1
    partitionCount: 1
    hostingMode: 'default'
    publicNetworkAccess: 'disabled'
    networkRuleSet: {
      ipRules: []
    }
    disableLocalAuth: false
  }
  identity: {
    type: 'SystemAssigned'
  }
}

// Shared Private Link to Storage Account (for indexing)
resource sharedPrivateLinkToStorage 'Microsoft.Search/searchServices/sharedPrivateLinkResources@2023-11-01' = {
  parent: searchService
  name: 'storage-spl'
  properties: {
    privateLinkResourceId: storageAccountId
    groupId: 'blob'
    requestMessage: 'Shared Private Link for AI Search indexing'
  }
}

// Shared Private Link to OpenAI (for semantic search/vectorization)
resource sharedPrivateLinkToOpenAI 'Microsoft.Search/searchServices/sharedPrivateLinkResources@2023-11-01' = {
  parent: searchService
  name: 'openai-spl'
  properties: {
    privateLinkResourceId: openAiAccountId
    groupId: 'account'
    requestMessage: 'Shared Private Link for AI Search to OpenAI'
  }
}

// Private DNS Zone for Search
resource privateDnsZone 'Microsoft.Network/privateDnsZones@2020-06-01' = {
  name: privateDnsZoneName
  location: 'global'
}

// Link Private DNS Zone to VNet
resource privateDnsZoneLink 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2020-06-01' = {
  parent: privateDnsZone
  name: '${searchServiceName}-link'
  location: 'global'
  properties: {
    registrationEnabled: false
    virtualNetwork: {
      id: vnetId
    }
  }
}

// Private Endpoint for Search
resource privateEndpoint 'Microsoft.Network/privateEndpoints@2023-05-01' = {
  name: privateEndpointName
  location: location
  properties: {
    subnet: {
      id: privateEndpointSubnetId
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

// Private DNS Zone Group
resource privateDnsZoneGroup 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-05-01' = {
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

// RBAC: Grant Search Service access to Storage Account
resource searchToStorageRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(searchService.id, storageAccountId, 'StorageBlobDataReader')
  scope: resourceGroup()
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '2a2b9908-6ea1-4ae2-8e65-a410df84e7d1') // Storage Blob Data Reader
    principalId: searchService.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

// Outputs
output searchServiceId string = searchService.id
output searchServiceName string = searchService.name
output searchServiceEndpoint string = 'https://${searchService.name}.search.windows.net'
output searchServiceIdentityPrincipalId string = searchService.identity.principalId
