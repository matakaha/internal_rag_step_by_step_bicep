// Step 1: Network Setup
// 閉域環境のネットワークリソースを作成します

targetScope = 'resourceGroup'

@description('リソースグループの場所')
param location string = resourceGroup().location

@description('環境名 (dev, stg, prod等)')
param environmentName string = 'dev'

@description('プロジェクト名')
param projectName string = 'ragclosed'

@description('VNetのアドレス空間')
param vnetAddressPrefix string = '10.0.0.0/16'

@description('デフォルトサブネットのアドレス空間')
param defaultSubnetPrefix string = '10.0.0.0/24'

@description('Private Endpointサブネットのアドレス空間')
param privateEndpointSubnetPrefix string = '10.0.1.0/24'

var vnetName = '${projectName}-${environmentName}-vnet'
var natGatewayName = '${projectName}-${environmentName}-nat'
var publicIpName = '${projectName}-${environmentName}-natpip'
var nsgName = '${projectName}-${environmentName}-nsg'
var defaultSubnetName = 'default'
var privateEndpointSubnetName = 'private-endpoints'

// NSG for default subnet
resource nsg 'Microsoft.Network/networkSecurityGroups@2023-05-01' = {
  name: nsgName
  location: location
  properties: {
    securityRules: [
      {
        name: 'DenyAllInbound'
        properties: {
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
      {
        name: 'AllowVNetOutbound'
        properties: {
          priority: 100
          direction: 'Outbound'
          access: 'Allow'
          protocol: '*'
          sourceAddressPrefix: 'VirtualNetwork'
          sourcePortRange: '*'
          destinationAddressPrefix: 'VirtualNetwork'
          destinationPortRange: '*'
        }
      }
      {
        name: 'AllowInternetOutboundViaNAT'
        properties: {
          priority: 110
          direction: 'Outbound'
          access: 'Allow'
          protocol: '*'
          sourceAddressPrefix: '*'
          sourcePortRange: '*'
          destinationAddressPrefix: 'Internet'
          destinationPortRange: '*'
        }
      }
    ]
  }
}

// Public IP for NAT Gateway
resource publicIp 'Microsoft.Network/publicIPAddresses@2023-05-01' = {
  name: publicIpName
  location: location
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
    publicIPAddressVersion: 'IPv4'
  }
}

// NAT Gateway for outbound connectivity
resource natGateway 'Microsoft.Network/natGateways@2023-05-01' = {
  name: natGatewayName
  location: location
  sku: {
    name: 'Standard'
  }
  properties: {
    idleTimeoutInMinutes: 4
    publicIpAddresses: [
      {
        id: publicIp.id
      }
    ]
  }
}

// Virtual Network
resource vnet 'Microsoft.Network/virtualNetworks@2023-05-01' = {
  name: vnetName
  location: location
  properties: {
    addressSpace: {
      addressPrefixes: [
        vnetAddressPrefix
      ]
    }
    subnets: [
      {
        name: defaultSubnetName
        properties: {
          addressPrefix: defaultSubnetPrefix
          networkSecurityGroup: {
            id: nsg.id
          }
          natGateway: {
            id: natGateway.id
          }
          privateEndpointNetworkPolicies: 'Enabled'
          privateLinkServiceNetworkPolicies: 'Enabled'
        }
      }
      {
        name: privateEndpointSubnetName
        properties: {
          addressPrefix: privateEndpointSubnetPrefix
          privateEndpointNetworkPolicies: 'Disabled'
          privateLinkServiceNetworkPolicies: 'Enabled'
        }
      }
    ]
  }
}

// Outputs
output vnetId string = vnet.id
output vnetName string = vnet.name
output defaultSubnetId string = '${vnet.id}/subnets/${defaultSubnetName}'
output privateEndpointSubnetId string = '${vnet.id}/subnets/${privateEndpointSubnetName}'
output natGatewayId string = natGateway.id
output publicIpAddress string = publicIp.properties.ipAddress
