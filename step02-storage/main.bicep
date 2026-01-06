// ============================================================================
// Step 02: ストレージの構築
// ============================================================================
// このBicepファイルは、RAGシステムで使用するStorage Accountを構築します
// - Storage Account (パブリックアクセス無効)
// - Blob Container
// - Private Endpoint

targetScope = 'resourceGroup'

// ============================================================================
// パラメータ
// ============================================================================

@description('デプロイ先のリージョン')
param location string = resourceGroup().location

@description('環境名 (例: dev, stg, prod)')
@minLength(3)
@maxLength(10)
param environmentName string

@description('Virtual Network名 (Step 01で作成したVNet)')
param vnetName string

@description('Storage Accountの名前 (グローバルで一意、3-24文字、英数字のみ)')
@minLength(3)
@maxLength(24)
param storageAccountName string = 'stinternalrag${environmentName}'

@description('Storage AccountのSKU')
@allowed([
  'Standard_LRS'
  'Standard_GRS'
  'Standard_RAGRS'
  'Standard_ZRS'
  'Premium_LRS'
])
param storageSku string = 'Standard_LRS'

@description('Blobコンテナ名')
param containerName string = 'documents'

@description('タグ')
param tags object = {
  Environment: environmentName
  Project: 'Internal RAG'
  ManagedBy: 'Bicep'
}

// ============================================================================
// 変数
// ============================================================================

var privateEndpointBlobName = 'pe-storage-blob-${environmentName}'
var privateEndpointFileName = 'pe-storage-file-${environmentName}'
var privateDnsZoneGroupName = 'default'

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

resource privateDnsZoneBlob 'Microsoft.Network/privateDnsZones@2020-06-01' existing = {
  name: 'privatelink.blob.${environment().suffixes.storage}'
}

resource privateDnsZoneFile 'Microsoft.Network/privateDnsZones@2020-06-01' existing = {
  name: 'privatelink.file.${environment().suffixes.storage}'
}

// ============================================================================
// Storage Account
// ============================================================================

resource storageAccount 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: storageAccountName
  location: location
  tags: tags
  sku: {
    name: storageSku
  }
  kind: 'StorageV2'
  properties: {
    accessTier: 'Hot'
    minimumTlsVersion: 'TLS1_2'
    supportsHttpsTrafficOnly: true
    allowBlobPublicAccess: false
    publicNetworkAccess: 'Disabled'
    networkAcls: {
      defaultAction: 'Deny'
      bypass: 'AzureServices'
    }
    encryption: {
      services: {
        blob: {
          enabled: true
          keyType: 'Account'
        }
        file: {
          enabled: true
          keyType: 'Account'
        }
      }
      keySource: 'Microsoft.Storage'
    }
  }
}

// ============================================================================
// Blob Service
// ============================================================================

resource blobService 'Microsoft.Storage/storageAccounts/blobServices@2023-05-01' = {
  parent: storageAccount
  name: 'default'
  properties: {
    deleteRetentionPolicy: {
      enabled: true
      days: 7
    }
    containerDeleteRetentionPolicy: {
      enabled: true
      days: 7
    }
  }
}

// ============================================================================
// Blob Container
// ============================================================================

resource container 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  parent: blobService
  name: containerName
  properties: {
    publicAccess: 'None'
  }
}

// ============================================================================
// Private Endpoint (Blob)
// ============================================================================

resource privateEndpointBlob 'Microsoft.Network/privateEndpoints@2023-11-01' = {
  name: privateEndpointBlobName
  location: location
  tags: tags
  properties: {
    subnet: {
      id: privateEndpointSubnet.id
    }
    privateLinkServiceConnections: [
      {
        name: privateEndpointBlobName
        properties: {
          privateLinkServiceId: storageAccount.id
          groupIds: [
            'blob'
          ]
        }
      }
    ]
  }
}

resource privateDnsZoneGroupBlob 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-11-01' = {
  parent: privateEndpointBlob
  name: privateDnsZoneGroupName
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'config1'
        properties: {
          privateDnsZoneId: privateDnsZoneBlob.id
        }
      }
    ]
  }
}

// ============================================================================
// Private Endpoint (File)
// ============================================================================

resource privateEndpointFile 'Microsoft.Network/privateEndpoints@2023-11-01' = {
  name: privateEndpointFileName
  location: location
  tags: tags
  properties: {
    subnet: {
      id: privateEndpointSubnet.id
    }
    privateLinkServiceConnections: [
      {
        name: privateEndpointFileName
        properties: {
          privateLinkServiceId: storageAccount.id
          groupIds: [
            'file'
          ]
        }
      }
    ]
  }
}

resource privateDnsZoneGroupFile 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-11-01' = {
  parent: privateEndpointFile
  name: privateDnsZoneGroupName
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'config1'
        properties: {
          privateDnsZoneId: privateDnsZoneFile.id
        }
      }
    ]
  }
}

// ============================================================================
// 出力
// ============================================================================

@description('Storage AccountのリソースID')
output storageAccountId string = storageAccount.id

@description('Storage Account名')
output storageAccountName string = storageAccount.name

@description('BlobエンドポイントURL')
output blobEndpoint string = storageAccount.properties.primaryEndpoints.blob

@description('Blobコンテナ名')
output containerName string = container.name

@description('Private Endpoint (Blob) のリソースID')
output privateEndpointBlobId string = privateEndpointBlob.id

@description('Private Endpoint (File) のリソースID')
output privateEndpointFileId string = privateEndpointFile.id
