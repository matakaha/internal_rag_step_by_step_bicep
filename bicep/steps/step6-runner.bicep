// Step 6: VM Runner for GitHub Actions
// GitHub Actions用のセルフホストランナーVMを作成します

targetScope = 'resourceGroup'

@description('リソースグループの場所')
param location string = resourceGroup().location

@description('環境名 (dev, stg, prod等)')
param environmentName string = 'dev'

@description('プロジェクト名')
param projectName string = 'ragclosed'

@description('デフォルトサブネットのリソースID')
param defaultSubnetId string

@description('VM管理者ユーザー名')
@secure()
param adminUsername string

@description('VM管理者パスワード')
@secure()
param adminPassword string

@description('VMサイズ')
param vmSize string = 'Standard_D2s_v3'

var vmName = '${projectName}-${environmentName}-runner'
var nicName = '${vmName}-nic'
var osDiskName = '${vmName}-osdisk'

// Network Interface
resource nic 'Microsoft.Network/networkInterfaces@2023-05-01' = {
  name: nicName
  location: location
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          subnet: {
            id: defaultSubnetId
          }
          privateIPAllocationMethod: 'Dynamic'
        }
      }
    ]
  }
}

// Virtual Machine
resource vm 'Microsoft.Compute/virtualMachines@2023-03-01' = {
  name: vmName
  location: location
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    hardwareProfile: {
      vmSize: vmSize
    }
    osProfile: {
      computerName: vmName
      adminUsername: adminUsername
      adminPassword: adminPassword
      linuxConfiguration: {
        disablePasswordAuthentication: false
        provisionVMAgent: true
      }
    }
    storageProfile: {
      imageReference: {
        publisher: 'Canonical'
        offer: '0001-com-ubuntu-server-jammy'
        sku: '22_04-lts-gen2'
        version: 'latest'
      }
      osDisk: {
        name: osDiskName
        createOption: 'FromImage'
        managedDisk: {
          storageAccountType: 'Premium_LRS'
        }
        diskSizeGB: 128
      }
    }
    networkProfile: {
      networkInterfaces: [
        {
          id: nic.id
        }
      ]
    }
  }
}

// VM Extension: Install GitHub Actions Runner
resource vmExtension 'Microsoft.Compute/virtualMachines/extensions@2023-03-01' = {
  parent: vm
  name: 'install-github-runner'
  location: location
  properties: {
    publisher: 'Microsoft.Azure.Extensions'
    type: 'CustomScript'
    typeHandlerVersion: '2.1'
    autoUpgradeMinorVersion: true
    settings: {
      skipDos2Unix: false
    }
    protectedSettings: {
      commandToExecute: '''
        #!/bin/bash
        set -e
        
        # Install Docker
        curl -fsSL https://get.docker.com -o get-docker.sh
        sh get-docker.sh
        usermod -aG docker ${adminUsername}
        
        # Install Azure CLI
        curl -sL https://aka.ms/InstallAzureCLIDeb | bash
        
        # Install GitHub Actions Runner (準備のみ - 実際の登録は手動で実施)
        mkdir -p /actions-runner && cd /actions-runner
        curl -o actions-runner-linux-x64-2.311.0.tar.gz -L https://github.com/actions/runner/releases/download/v2.311.0/actions-runner-linux-x64-2.311.0.tar.gz
        tar xzf ./actions-runner-linux-x64-2.311.0.tar.gz
        chown -R ${adminUsername}:${adminUsername} /actions-runner
        
        # Note: Runner registration requires GitHub token
        # Run these commands manually:
        # cd /actions-runner
        # ./config.sh --url https://github.com/YOUR_ORG/YOUR_REPO --token YOUR_TOKEN
        # sudo ./svc.sh install
        # sudo ./svc.sh start
        
        echo "GitHub Actions Runner installed. Manual configuration required."
      '''
    }
  }
}

// Outputs
output vmId string = vm.id
output vmName string = vm.name
output vmIdentityPrincipalId string = vm.identity.principalId
output privateIpAddress string = nic.properties.ipConfigurations[0].properties.privateIPAddress
