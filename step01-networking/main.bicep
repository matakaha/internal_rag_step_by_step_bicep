// ============================================================================
// Step 01: ネットワーク基盤の構築
// ============================================================================
// このBicepファイルは、閉域RAGシステムの基盤となるネットワークを構築します
// - Virtual Network
// - サブネット (Private Endpoint用、App Integration用)
// - Network Security Groups
// - Private DNS Zones
// - NAT Gateway (アウトバウンド通信制御)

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

@description('Virtual Networkのアドレスプレフィックス')
param vnetAddressPrefix string = '10.0.0.0/16'

@description('Private Endpointサブネットのアドレスプレフィックス')
param privateEndpointSubnetPrefix string = '10.0.1.0/24'

@description('App Integrationサブネットのアドレスプレフィックス')
param appIntegrationSubnetPrefix string = '10.0.2.0/24'

@description('タグ')
param tags object = {
  Environment: environmentName
  Project: 'Internal RAG'
  ManagedBy: 'Bicep'
}

// ============================================================================
// 変数
// ============================================================================

var vnetName = 'vnet-internal-rag-${environmentName}'
var nsgPrivateEndpointName = 'nsg-private-endpoints-${environmentName}'
var nsgAppIntegrationName = 'nsg-app-integration-${environmentName}'
var natGatewayName = 'natgw-${environmentName}'
var natGatewayPublicIpName = 'pip-natgw-${environmentName}'

// ============================================================================
// Network Security Groups
// ============================================================================

resource nsgPrivateEndpoint 'Microsoft.Network/networkSecurityGroups@2023-11-01' = {
  name: nsgPrivateEndpointName
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'AllowVnetInbound'
        properties: {
          description: 'VNet内からの通信を許可'
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: '*'
          sourceAddressPrefix: 'VirtualNetwork'
          sourcePortRange: '*'
          destinationAddressPrefix: 'VirtualNetwork'
          destinationPortRange: '*'
        }
      }
      {
        name: 'DenyAllInbound'
        properties: {
          description: 'その他のすべてのインバウンド通信を拒否'
          priority: 4096
          direction: 'Inbound'
          access: 'Deny'
          protocol: '*'
          sourceAddressPrefix: '*'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '*'
        }
      }
    ]
  }
}

resource nsgAppIntegration 'Microsoft.Network/networkSecurityGroups@2023-11-01' = {
  name: nsgAppIntegrationName
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'AllowVnetInbound'
        properties: {
          description: 'VNet内からの通信を許可'
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: '*'
          sourceAddressPrefix: 'VirtualNetwork'
          sourcePortRange: '*'
          destinationAddressPrefix: 'VirtualNetwork'
          destinationPortRange: '*'
        }
      }
      {
        name: 'AllowAzureLoadBalancerInbound'
        properties: {
          description: 'Azure Load Balancerからの通信を許可'
          priority: 110
          direction: 'Inbound'
          access: 'Allow'
          protocol: '*'
          sourceAddressPrefix: 'AzureLoadBalancer'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '*'
        }
      }
    ]
  }
}

// ============================================================================
// NAT Gateway
// ============================================================================

// Public IP Address for NAT Gateway
resource natGatewayPublicIp 'Microsoft.Network/publicIPAddresses@2023-11-01' = {
  name: natGatewayPublicIpName
  location: location
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
  }
  tags: tags
}

// NAT Gateway
resource natGateway 'Microsoft.Network/natGateways@2023-11-01' = {
  name: natGatewayName
  location: location
  sku: {
    name: 'Standard'
  }
  properties: {
    idleTimeoutInMinutes: 4  // 必要に応じて4-120分の範囲で調整可能
    publicIpAddresses: [
      {
        id: natGatewayPublicIp.id
      }
    ]
  }
  tags: tags
}

// ============================================================================
// Virtual Network
// ============================================================================

resource vnet 'Microsoft.Network/virtualNetworks@2023-11-01' = {
  name: vnetName
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [
        vnetAddressPrefix
      ]
    }
  }
}

// ============================================================================
// サブネット
// ============================================================================

resource privateEndpointSubnet 'Microsoft.Network/virtualNetworks/subnets@2023-11-01' = {
  parent: vnet
  name: 'snet-private-endpoints'
  properties: {
    addressPrefix: privateEndpointSubnetPrefix
    privateEndpointNetworkPolicies: 'Disabled'
    networkSecurityGroup: {
      id: nsgPrivateEndpoint.id
    }
  }
}

resource appIntegrationSubnet 'Microsoft.Network/virtualNetworks/subnets@2023-11-01' = {
  parent: vnet
  name: 'snet-app-integration'
  dependsOn: [
    privateEndpointSubnet // サブネットの作成順序を保証
  ]
  properties: {
    addressPrefix: appIntegrationSubnetPrefix
    natGateway: {
      id: natGateway.id
    }
    delegations: [
      {
        name: 'delegation'
        properties: {
          serviceName: 'Microsoft.Web/serverFarms'
        }
      }
    ]
    networkSecurityGroup: {
      id: nsgAppIntegration.id
    }
  }
}

// ============================================================================
// Private DNS Zones
// ============================================================================

// Storage Account (Blob)
resource privateDnsZoneBlob 'Microsoft.Network/privateDnsZones@2020-06-01' = {
  name: 'privatelink.blob.${environment().suffixes.storage}'
  location: 'global'
  tags: tags
}

resource privateDnsZoneLinkBlob 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2020-06-01' = {
  parent: privateDnsZoneBlob
  name: '${vnetName}-link'
  location: 'global'
  properties: {
    virtualNetwork: {
      id: vnet.id
    }
    registrationEnabled: false
  }
}

// Storage Account (File)
resource privateDnsZoneFile 'Microsoft.Network/privateDnsZones@2020-06-01' = {
  name: 'privatelink.file.${environment().suffixes.storage}'
  location: 'global'
  tags: tags
}

resource privateDnsZoneLinkFile 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2020-06-01' = {
  parent: privateDnsZoneFile
  name: '${vnetName}-link'
  location: 'global'
  properties: {
    virtualNetwork: {
      id: vnet.id
    }
    registrationEnabled: false
  }
}

// Microsoft Foundry (AIServices)
resource privateDnsZoneAIFoundry 'Microsoft.Network/privateDnsZones@2020-06-01' = {
  name: 'privatelink.api.azureml.ms'
  location: 'global'
  tags: tags
}

resource privateDnsZoneLinkAIFoundry 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2020-06-01' = {
  parent: privateDnsZoneAIFoundry
  name: '${vnetName}-link'
  location: 'global'
  properties: {
    virtualNetwork: {
      id: vnet.id
    }
    registrationEnabled: false
  }
}

// Microsoft Foundry Notebooks
resource privateDnsZoneNotebooks 'Microsoft.Network/privateDnsZones@2020-06-01' = {
  name: 'privatelink.notebooks.azure.net'
  location: 'global'
  tags: tags
}

resource privateDnsZoneLinkNotebooks 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2020-06-01' = {
  parent: privateDnsZoneNotebooks
  name: '${vnetName}-link'
  location: 'global'
  properties: {
    virtualNetwork: {
      id: vnet.id
    }
    registrationEnabled: false
  }
}

// AI Search
resource privateDnsZoneSearch 'Microsoft.Network/privateDnsZones@2020-06-01' = {
  name: 'privatelink.search.windows.net'
  location: 'global'
  tags: tags
}

resource privateDnsZoneLinkSearch 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2020-06-01' = {
  parent: privateDnsZoneSearch
  name: '${vnetName}-link'
  location: 'global'
  properties: {
    virtualNetwork: {
      id: vnet.id
    }
    registrationEnabled: false
  }
}

// Azure OpenAI
resource privateDnsZoneOpenAi 'Microsoft.Network/privateDnsZones@2020-06-01' = {
  name: 'privatelink.openai.azure.com'
  location: 'global'
  tags: tags
}

resource privateDnsZoneLinkOpenAi 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2020-06-01' = {
  parent: privateDnsZoneOpenAi
  name: '${vnetName}-link'
  location: 'global'
  properties: {
    virtualNetwork: {
      id: vnet.id
    }
    registrationEnabled: false
  }
}

// Cognitive Services (Azure OpenAI含む)
resource privateDnsZoneCognitiveServices 'Microsoft.Network/privateDnsZones@2020-06-01' = {
  name: 'privatelink.cognitiveservices.azure.com'
  location: 'global'
  tags: tags
}

resource privateDnsZoneLinkCognitiveServices 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2020-06-01' = {
  parent: privateDnsZoneCognitiveServices
  name: '${vnetName}-link'
  location: 'global'
  properties: {
    virtualNetwork: {
      id: vnet.id
    }
    registrationEnabled: false
  }
}

// App Service
resource privateDnsZoneAppService 'Microsoft.Network/privateDnsZones@2020-06-01' = {
  name: 'privatelink.azurewebsites.net'
  location: 'global'
  tags: tags
}

resource privateDnsZoneLinkAppService 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2020-06-01' = {
  parent: privateDnsZoneAppService
  name: '${vnetName}-link'
  location: 'global'
  properties: {
    virtualNetwork: {
      id: vnet.id
    }
    registrationEnabled: false
  }
}

// ============================================================================
// 出力
// ============================================================================

@description('Virtual NetworkのリソースID')
output vnetId string = vnet.id

@description('Virtual Network名')
output vnetName string = vnet.name

@description('Private EndpointサブネットのリソースID')
output privateEndpointSubnetId string = privateEndpointSubnet.id

@description('App IntegrationサブネットのリソースID')
output appIntegrationSubnetId string = appIntegrationSubnet.id

@description('Storage Blob Private DNS ZoneのリソースID')
output privateDnsZoneBlobId string = privateDnsZoneBlob.id

@description('Storage File Private DNS ZoneのリソースID')
output privateDnsZoneFileId string = privateDnsZoneFile.id

@description('Microsoft Foundry Private DNS ZoneのリソースID')
output privateDnsZoneAIFoundryId string = privateDnsZoneAIFoundry.id

@description('Notebooks Private DNS ZoneのリソースID')
output privateDnsZoneNotebooksId string = privateDnsZoneNotebooks.id

@description('Search Private DNS ZoneのリソースID')
output privateDnsZoneSearchId string = privateDnsZoneSearch.id

@description('OpenAI Private DNS ZoneのリソースID')
output privateDnsZoneOpenAiId string = privateDnsZoneOpenAi.id

@description('Cognitive Services Private DNS ZoneのリソースID')
output privateDnsZoneCognitiveServicesId string = privateDnsZoneCognitiveServices.id

@description('App Service Private DNS ZoneのリソースID')
output privateDnsZoneAppServiceId string = privateDnsZoneAppService.id

@description('NAT GatewayのPublic IPアドレス')
output natGatewayPublicIp string = natGatewayPublicIp.properties.ipAddress

@description('NAT GatewayのPublic IPリソースID')
output natGatewayPublicIpId string = natGatewayPublicIp.id

@description('NAT GatewayのリソースID')
output natGatewayId string = natGateway.id
