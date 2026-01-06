using './main.bicep'

// Basic Configuration
param location = 'japaneast'
param environmentName = 'dev'

// Networking
param vnetName = 'vnet-internal-rag-dev'
param natGatewayName = 'nat-internal-rag-dev'

// VM Configuration
param vmName = 'vm-runner-dev'
param vmSize = 'Standard_DS2_v2'
param adminUsername = 'azureuser'

// SSH Configuration
// ⚠️ 以下に生成したSSH公開鍵を貼り付けてください
param sshPublicKey = 'ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQ... your-email@example.com'
// タグ
param tags = {
  Environment: 'Development'
  Project: 'Internal RAG'
  ManagedBy: 'Bicep'
  CostCenter: 'IT'
  Step: '06-Runner'
}
