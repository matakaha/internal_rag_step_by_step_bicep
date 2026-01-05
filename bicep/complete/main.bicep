// Complete Deployment: RAG Closed Environment
// 全てのリソースを一括デプロイします

targetScope = 'subscription'

@description('リソースグループ名')
param resourceGroupName string = 'rg-rag-closed'

@description('リソースグループの場所')
param location string = 'japaneast'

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

@description('OpenAI モデル名')
param openAiModelName string = 'gpt-4o'

@description('OpenAI モデルバージョン')
param openAiModelVersion string = '2024-08-06'

@description('VM管理者ユーザー名')
@secure()
param vmAdminUsername string

@description('VM管理者パスワード')
@secure()
param vmAdminPassword string

// Resource Group
resource rg 'Microsoft.Resources/resourceGroups@2021-04-01' = {
  name: resourceGroupName
  location: location
}

// Step 1: Network
module network '../steps/step1-network.bicep' = {
  scope: rg
  name: 'deploy-network'
  params: {
    location: location
    environmentName: environmentName
    projectName: projectName
    vnetAddressPrefix: vnetAddressPrefix
    defaultSubnetPrefix: defaultSubnetPrefix
    privateEndpointSubnetPrefix: privateEndpointSubnetPrefix
  }
}

// Step 2: Storage
module storage '../steps/step2-storage.bicep' = {
  scope: rg
  name: 'deploy-storage'
  params: {
    location: location
    environmentName: environmentName
    projectName: projectName
    vnetId: network.outputs.vnetId
    privateEndpointSubnetId: network.outputs.privateEndpointSubnetId
  }
  dependsOn: [
    network
  ]
}

// Step 3: Azure AI Foundry (OpenAI)
module foundry '../steps/step3-foundry.bicep' = {
  scope: rg
  name: 'deploy-foundry'
  params: {
    location: location
    environmentName: environmentName
    projectName: projectName
    vnetId: network.outputs.vnetId
    privateEndpointSubnetId: network.outputs.privateEndpointSubnetId
    modelName: openAiModelName
    modelVersion: openAiModelVersion
  }
  dependsOn: [
    network
  ]
}

// Step 4: Azure AI Search
module search '../steps/step4-search.bicep' = {
  scope: rg
  name: 'deploy-search'
  params: {
    location: location
    environmentName: environmentName
    projectName: projectName
    vnetId: network.outputs.vnetId
    privateEndpointSubnetId: network.outputs.privateEndpointSubnetId
    storageAccountId: storage.outputs.storageAccountId
    storageAccountName: storage.outputs.storageAccountName
    openAiAccountId: foundry.outputs.openAiAccountId
  }
  dependsOn: [
    storage
    foundry
  ]
}

// Step 5: Compute (Container Apps)
module compute '../steps/step5-compute.bicep' = {
  scope: rg
  name: 'deploy-compute'
  params: {
    location: location
    environmentName: environmentName
    projectName: projectName
    vnetId: network.outputs.vnetId
    defaultSubnetId: network.outputs.defaultSubnetId
    openAiAccountName: foundry.outputs.openAiAccountName
    searchServiceName: search.outputs.searchServiceName
    storageAccountName: storage.outputs.storageAccountName
  }
  dependsOn: [
    network
    foundry
    search
  ]
}

// Step 6: VM Runner for GitHub Actions
module runner '../steps/step6-runner.bicep' = {
  scope: rg
  name: 'deploy-runner'
  params: {
    location: location
    environmentName: environmentName
    projectName: projectName
    defaultSubnetId: network.outputs.defaultSubnetId
    adminUsername: vmAdminUsername
    adminPassword: vmAdminPassword
  }
  dependsOn: [
    network
  ]
}

// Outputs
output resourceGroupName string = rg.name
output vnetName string = network.outputs.vnetName
output storageAccountName string = storage.outputs.storageAccountName
output openAiAccountName string = foundry.outputs.openAiAccountName
output openAiEndpoint string = foundry.outputs.openAiEndpoint
output searchServiceName string = search.outputs.searchServiceName
output searchServiceEndpoint string = search.outputs.searchServiceEndpoint
output containerAppName string = compute.outputs.containerAppName
output containerAppFqdn string = compute.outputs.containerAppFqdn
output vmRunnerName string = runner.outputs.vmName
output vmRunnerPrivateIp string = runner.outputs.privateIpAddress
