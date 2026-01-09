// ============================================================================
// Step 05: Computeの構築
// ============================================================================
// このBicepファイルは、RAGアプリケーションのコンピューティング環境を構築します
// - App Service Plan (App ServiceとFunction Appで共有)
// - App Service (静的フロントエンド)
// - Azure Functions (バックエンドAPI - App Service Plan使用)
// - VNet Integration
// - Private Endpoints
// - CORS設定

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

@description('Storage Account名 (Functions用)')
param storageAccountName string

@description('Azure OpenAI Service名')
param openAIServiceName string

@description('Azure AI Search Service名')
param searchServiceName string

@description('App Service Plan名')
param appServicePlanName string = 'asp-internal-rag-${environmentName}'

@description('App Service名 (フロントエンド)')
param appServiceName string = 'app-internal-rag-${environmentName}'

@description('Function App名 (バックエンドAPI)')
param functionAppName string = 'func-internal-rag-${environmentName}'

@description('App Service SKU')
@allowed([
  'B1'
  'B2'
  'B3'
  'S1'
  'S2'
  'S3'
  'P1v2'
  'P2v2'
  'P3v2'
  'P0v3'
])
param appServiceSku string = 'P0v3'

@description('タグ')
param tags object = {
  Environment: environmentName
  Project: 'Internal RAG'
  ManagedBy: 'Bicep'
}

// ============================================================================
// 既存リソースの参照
// ============================================================================

resource vnet 'Microsoft.Network/virtualNetworks@2023-11-01' existing = {
  name: vnetName
}

resource appIntegrationSubnet 'Microsoft.Network/virtualNetworks/subnets@2023-11-01' existing = {
  parent: vnet
  name: 'snet-app-integration'
}

resource privateEndpointSubnet 'Microsoft.Network/virtualNetworks/subnets@2023-11-01' existing = {
  parent: vnet
  name: 'snet-private-endpoints'
}

resource privateDnsZoneAppService 'Microsoft.Network/privateDnsZones@2020-06-01' existing = {
  name: 'privatelink.azurewebsites.net'
}

resource privateDnsZoneCognitiveServices 'Microsoft.Network/privateDnsZones@2020-06-01' existing = {
  name: 'privatelink.cognitiveservices.azure.com'
}

resource storageAccount 'Microsoft.Storage/storageAccounts@2023-05-01' existing = {
  name: storageAccountName
}

resource openAIService 'Microsoft.CognitiveServices/accounts@2023-05-01' existing = {
  name: openAIServiceName
}

resource searchService 'Microsoft.Search/searchServices@2023-11-01' existing = {
  name: searchServiceName
}

// ============================================================================
// App Service Plan (App Service と Function App で共有)
// ============================================================================

resource appServicePlan 'Microsoft.Web/serverfarms@2023-12-01' = {
  name: appServicePlanName
  location: location
  tags: tags
  sku: {
    name: appServiceSku
  }
  kind: 'linux'
  properties: {
    reserved: true
  }
}

// ============================================================================
// App Service (静的フロントエンド)
// ============================================================================

resource appService 'Microsoft.Web/sites@2023-12-01' = {
  name: appServiceName
  location: location
  tags: tags
  kind: 'app,linux'
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    serverFarmId: appServicePlan.id
    httpsOnly: true
    publicNetworkAccess: 'Disabled'
    virtualNetworkSubnetId: appIntegrationSubnet.id
    vnetRouteAllEnabled: true
    siteConfig: {
      linuxFxVersion: 'NODE|24-lts'
      appCommandLine: ''
      alwaysOn: true
      ftpsState: 'Disabled'
      minTlsVersion: '1.2'
      http20Enabled: true
      cors: {
        allowedOrigins: [
          '*'
        ]
        supportCredentials: false
      }
      appSettings: [
        {
          name: 'WEBSITE_NODE_DEFAULT_VERSION'
          value: '~24'
        }
        {
          name: 'SCM_DO_BUILD_DURING_DEPLOYMENT'
          value: 'false'
        }
        {
          name: 'WEBSITE_DNS_SERVER'
          value: '168.63.129.16'
        }
      ]
    }
  }
}

// ============================================================================
// Private Endpoint for App Service
// ============================================================================

resource appServicePrivateEndpoint 'Microsoft.Network/privateEndpoints@2023-11-01' = {
  name: 'pe-app-${environmentName}'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: privateEndpointSubnet.id
    }
    privateLinkServiceConnections: [
      {
        name: 'pe-app-${environmentName}-connection'
        properties: {
          privateLinkServiceId: appService.id
          groupIds: [
            'sites'
          ]
        }
      }
    ]
  }
}

resource appServicePrivateDnsZoneGroup 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-11-01' = {
  parent: appServicePrivateEndpoint
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'config1'
        properties: {
          privateDnsZoneId: privateDnsZoneAppService.id
        }
      }
    ]
  }
}

// ============================================================================
// Azure Functions (バックエンドAPI - App Service Plan 共有)
// ============================================================================

resource functionApp 'Microsoft.Web/sites@2023-12-01' = {
  name: functionAppName
  location: location
  tags: tags
  kind: 'functionapp,linux'
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    serverFarmId: appServicePlan.id
    httpsOnly: true
    publicNetworkAccess: 'Disabled'
    virtualNetworkSubnetId: appIntegrationSubnet.id
    vnetRouteAllEnabled: true
    siteConfig: {
      linuxFxVersion: 'Python|3.11'
      alwaysOn: true
      ftpsState: 'Disabled'
      minTlsVersion: '1.2'
      http20Enabled: true
      cors: {
        allowedOrigins: [
          'https://${appService.properties.defaultHostName}'
        ]
        supportCredentials: false
      }
      appSettings: [
        {
          name: 'AzureWebJobsStorage'
          value: 'DefaultEndpointsProtocol=https;AccountName=${storageAccount.name};AccountKey=${storageAccount.listKeys().keys[0].value};EndpointSuffix=${environment().suffixes.storage}'
        }
        {
          name: 'FUNCTIONS_EXTENSION_VERSION'
          value: '~4'
        }
        {
          name: 'FUNCTIONS_WORKER_RUNTIME'
          value: 'python'
        }
        {
          name: 'WEBSITE_RUN_FROM_PACKAGE'
          value: '1'
        }
        {
          name: 'BUILD_FLAGS'
          value: 'UseExpressBuild'
        }
        {
          name: 'ENABLE_ORYX_BUILD'
          value: 'true'
        }
        {
          name: 'SCM_DO_BUILD_DURING_DEPLOYMENT'
          value: 'true'
        }
        {
          name: 'PYTHON_ENABLE_WORKER_EXTENSIONS'
          value: '1'
        }
        {
          name: 'WEBSITE_DNS_SERVER'
          value: '168.63.129.16'
        }
      ]
    }
  }
}

// ============================================================================
// RBAC: Function App に Storage Blob Data Contributor ロールを付与
// ============================================================================

resource storageBlobDataOwnerRoleDefinition 'Microsoft.Authorization/roleDefinitions@2022-04-01' existing = {
  scope: subscription()
  name: 'b7e6dc6d-f1e8-4753-8033-0f276bb0955b' // Storage Blob Data Owner
}

resource functionAppStorageRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: storageAccount
  name: guid(storageAccount.id, functionApp.id, storageBlobDataOwnerRoleDefinition.id)
  properties: {
    roleDefinitionId: storageBlobDataOwnerRoleDefinition.id
    principalId: functionApp.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

// ============================================================================
// RBAC: Function App に Cognitive Services OpenAI User ロールを付与
// ============================================================================

resource cognitiveServicesOpenAIUserRoleDefinition 'Microsoft.Authorization/roleDefinitions@2022-04-01' existing = {
  scope: subscription()
  name: '5e0bd9bd-7b93-4f28-af87-19fc36ad61bd' // Cognitive Services OpenAI User
}

resource functionAppOpenAIRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: openAIService
  name: guid(openAIService.id, functionApp.id, cognitiveServicesOpenAIUserRoleDefinition.id)
  properties: {
    roleDefinitionId: cognitiveServicesOpenAIUserRoleDefinition.id
    principalId: functionApp.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

// ============================================================================
// RBAC: Function App に Search Index Data Reader ロールを付与
// ============================================================================

resource searchIndexDataReaderRoleDefinition 'Microsoft.Authorization/roleDefinitions@2022-04-01' existing = {
  scope: subscription()
  name: '1407120a-92aa-4202-b7e9-c0e197c71c8f' // Search Index Data Reader
}

resource functionAppSearchRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: searchService
  name: guid(searchService.id, functionApp.id, searchIndexDataReaderRoleDefinition.id)
  properties: {
    roleDefinitionId: searchIndexDataReaderRoleDefinition.id
    principalId: functionApp.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

// ============================================================================
// RBAC: Azure OpenAI (Foundry) に Search Index Data Reader ロールを付与
// ============================================================================

resource openAISearchRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: searchService
  name: guid(searchService.id, openAIService.id, searchIndexDataReaderRoleDefinition.id)
  properties: {
    roleDefinitionId: searchIndexDataReaderRoleDefinition.id
    principalId: openAIService.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

// ============================================================================
// Private Endpoint for Function App
// ============================================================================

resource functionAppPrivateEndpoint 'Microsoft.Network/privateEndpoints@2023-11-01' = {
  name: 'pe-func-${environmentName}'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: privateEndpointSubnet.id
    }
    privateLinkServiceConnections: [
      {
        name: 'pe-func-${environmentName}-connection'
        properties: {
          privateLinkServiceId: functionApp.id
          groupIds: [
            'sites'
          ]
        }
      }
    ]
  }
}

resource functionAppPrivateDnsZoneGroup 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-11-01' = {
  parent: functionAppPrivateEndpoint
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'config1'
        properties: {
          privateDnsZoneId: privateDnsZoneAppService.id
        }
      }
    ]
  }
}

// ============================================================================
// 出力
// ============================================================================

@description('App Service PlanのリソースID')
output appServicePlanId string = appServicePlan.id

@description('App Service (フロントエンド) のリソースID')
output appServiceId string = appService.id

@description('App Service名')
output appServiceName string = appService.name

@description('App ServiceのデフォルトURL')
output appServiceDefaultHostName string = appService.properties.defaultHostName

@description('App Service Managed Identity Principal ID')
output appServicePrincipalId string = appService.identity.principalId

@description('Function App (バックエンド) のリソースID')
output functionAppId string = functionApp.id

@description('Function App名')
output functionAppName string = functionApp.name

@description('Function AppのデフォルトURL')
output functionAppDefaultHostName string = functionApp.properties.defaultHostName

@description('Function App Managed Identity Principal ID')
output functionAppPrincipalId string = functionApp.identity.principalId

@description('App Service Private Endpoint のリソースID')
output appServicePrivateEndpointId string = appServicePrivateEndpoint.id

@description('Function App Private Endpoint のリソースID')
output functionAppPrivateEndpointId string = functionAppPrivateEndpoint.id
