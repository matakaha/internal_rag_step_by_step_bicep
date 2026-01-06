# Step 01: ネットワーク基盤の構築

このステップでは、閉域RAGシステムの基盤となるネットワークを構築します。

## 学習目標

このステップを完了すると、以下を理解できます:

- Azure Virtual Network (VNet) の設計と作成
- サブネットの用途別分割
- Network Security Group (NSG) の設定
- Private DNS Zone の構成
- Private Endpoint用のネットワーク準備

## 作成されるリソース

| リソース | 種類 | 目的 |
|---------|------|------|
| Virtual Network | `Microsoft.Network/virtualNetworks` | すべてのリソースを配置する閉域ネットワーク |
| Private Endpoint Subnet | サブネット | Private Endpointを配置 |
| App Integration Subnet | サブネット | App ServiceのvNet統合用 |
| NSG (各サブネット用) | `Microsoft.Network/networkSecurityGroups` | トラフィック制御 |
| NAT Gateway | `Microsoft.Network/natGateways` | アウトバウンド通信の制御と固定Public IP提供 |
| Public IP (NAT Gateway用) | `Microsoft.Network/publicIPAddresses` | NAT Gatewayの固定Public IP |
| Private DNS Zones | `Microsoft.Network/privateDnsZones` | Private Endpointの名前解決 |

## ネットワーク設計

### アドレス空間

```
VNet: 10.0.0.0/16 (65,536 アドレス)
├── Private Endpoint Subnet: 10.0.1.0/24 (256 アドレス)
└── App Integration Subnet: 10.0.2.0/24 (256 アドレス) ← NAT Gateway統合
```

### NAT Gateway

NAT Gatewayは、App Integrationサブネットからのアウトバウンド通信を制御します：

- **固定Public IP**: すべてのアウトバウンド通信が同じIPアドレスから送信される
- **完全な閉域環境**: インバウンドは完全にブロック、アウトバウンドのみ許可
- **外部サービス連携**: GitHub Actions などからのアクセスに NAT Gateway の固定 IP を使用可能

**初学者向け補足**: NAT Gatewayは、VNet内のリソースがインターネットにアクセスする際の「出口」を一本化するサービスです。これにより、外部サービスのファイアウォール設定が簡単になります。

```
[App Service / ACI (vNet統合)]
         ↓ アウトバウンド
   [NAT Gateway (固定 Public IP)]
         ↓ 制御されたトラフィック
      インターネット
```

### Private DNS Zones

**Private DNS Zone** (7個):

- `privatelink.blob.core.windows.net` - Storage Account (Blob) 用
- `privatelink.file.core.windows.net` - Storage Account (File Share) 用
- `privatelink.api.azureml.ms` - Microsoft Foundry (AIServices)用
- `privatelink.notebooks.azure.net` - Microsoft Foundry Notebooks用
- `privatelink.openai.azure.com` - Azure OpenAI Service用
- `privatelink.search.windows.net` - AI Search用
- `privatelink.azurewebsites.net` - App Service / Function App用

## デプロイ手順

### 1. パラメータファイルの編集

`parameters.bicepparam` を開いて、環境に合わせて値を設定します:

```bicep
using './main.bicep'

param location = 'japaneast'
param environmentName = 'dev'
param vnetAddressPrefix = '10.0.0.0/16'
param privateEndpointSubnetPrefix = '10.0.1.0/24'
param appIntegrationSubnetPrefix = '10.0.2.0/24'
```

### 2. デプロイの実行

```powershell
# 環境変数の設定
$RESOURCE_GROUP = "rg-internal-rag-dev"
$LOCATION = "japaneast"
$ENV_NAME = "dev"

# リソースグループの作成（まだの場合）
az group create --name $RESOURCE_GROUP --location $LOCATION

# デプロイ
az deployment group create `
  --resource-group $RESOURCE_GROUP `
  --template-file main.bicep `
  --parameters parameters.bicepparam
```

### 3. デプロイ結果の確認

```powershell
# VNetの確認
az network vnet show `
  --resource-group $RESOURCE_GROUP `
  --name "vnet-internal-rag-$ENV_NAME" `
  --query "{name:name, addressSpace:addressSpace.addressPrefixes, subnets:subnets[].name}"

# サブネットの確認
az network vnet subnet list `
  --resource-group $RESOURCE_GROUP `
  --vnet-name "vnet-internal-rag-$ENV_NAME" `
  --output table

# Private DNS Zoneの確認
az network private-dns zone list `
  --resource-group $RESOURCE_GROUP `
  --output table

# NAT GatewayのPublic IP確認
az network public-ip show `
  --resource-group $RESOURCE_GROUP `
  --name "pip-natgw-$ENV_NAME" `
  --query "{name:name, ipAddress:ipAddress, allocationMethod:publicIPAllocationMethod}"
```



## 詳細解説

### Virtual Network

```bicep
resource vnet 'Microsoft.Network/virtualNetworks@2023-11-01' = {
  name: vnetName
  location: location
  properties: {
    addressSpace: {
      addressPrefixes: [vnetAddressPrefix]
    }
  }
}
```

**ポイント**:
- アドレス空間は将来の拡張を考慮して `/16` を使用
- Azure推奨のプライベートIPレンジ (10.x.x.x) を使用

### サブネット

#### Private Endpoint Subnet

```bicep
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
```

**ポイント**:
- `privateEndpointNetworkPolicies: 'Disabled'` が必須
  - **理由**: Private Endpointを配置するには、このポリシーを無効化する必要があります
- Private Endpointごとに1つのプライベートIPを消費
  - **補足**: 256アドレス（/24）あれば、約250個のPrivate Endpointを配置可能です

#### App Integration Subnet

```bicep
resource appIntegrationSubnet 'Microsoft.Network/virtualNetworks/subnets@2023-11-01' = {
  parent: vnet
  name: 'snet-app-integration'
  properties: {
    addressPrefix: appIntegrationSubnetPrefix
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
```

**ポイント**:
- App ServiceのvNet統合には委任（delegation）が必要
  - **理由**: Azureサービスがサブネットを専有するため、明示的な許可が必要です
- `Microsoft.Web/serverFarms` への委任を設定
  - **補足**: App Service Planに対してサブネットを委任することで、App ServiceやFunction AppがVNet内のリソースにアクセスできます

### Network Security Group (NSG)

```bicep
resource nsgPrivateEndpoint 'Microsoft.Network/networkSecurityGroups@2023-11-01' = {
  name: 'nsg-private-endpoints-${environmentName}'
  location: location
  properties: {
    securityRules: [
      {
        name: 'AllowVnetInbound'
        properties: {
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
    ]
  }
}
```

**ポイント**:
- デフォルトでVNet内の通信を許可
- 必要に応じてより厳密なルールを追加可能

### Private DNS Zone

```bicep
resource privateDnsZoneBlob 'Microsoft.Network/privateDnsZones@2020-06-01' = {
  name: 'privatelink.blob.core.windows.net'
  location: 'global'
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
```

**ポイント**:
- Private DNS ZoneはGlobalリソース
- VNetとリンクすることで自動的に名前解決が有効化
- Private Endpoint作成時に自動的にAレコードが追加される

### NAT Gateway

```bicep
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
    idleTimeoutInMinutes: 4  // 4-120分の範囲で設定可能。短時間接続に最適化
    publicIpAddresses: [
      {
        id: natGatewayPublicIp.id
      }
    ]
  }
  tags: tags
}

// サブネットへのNAT Gateway関連付け
resource appIntegrationSubnet 'Microsoft.Network/virtualNetworks/subnets@2023-11-01' = {
  parent: vnet
  name: 'snet-app-integration'
  properties: {
    addressPrefix: appIntegrationSubnetPrefix
    natGateway: {
      id: natGateway.id  // NAT Gatewayを関連付け
    }
    delegations: [...]
  }
}
```

**ポイント**:
- **Standard SKU Public IP**: NAT Gateway用のPublic IPは必ずStandard SKUを使用
- **固定IP割り当て**: `publicIPAllocationMethod: 'Static'` で固定IPを確保
- **アイドルタイムアウト**: デフォルト4分。長時間接続が必要な場合は10-120分の範囲で調整可能
- **アウトバウンド専用**: NAT Gatewayはアウトバウンドトラフィックのみをルーティング
- **サブネット関連付け**: `natGateway` プロパティでサブネットに関連付け
- **完全な閉域化**: Private EndpointサブネットにはNAT Gatewayを関連付けない（インバウンドのみ）

**メリット**:
1. **固定Public IP**: すべてのアウトバウンド通信が同じIPアドレスから送信される
2. **外部サービス連携**: GitHub Actions などのアクセス元を NAT Gateway の固定 IP に揃え、許可リストで制御可能
3. **セキュリティ**: NSGやAzure Firewallと組み合わせた細かい制御が可能
4. **監査**: すべてのアウトバウンド通信が固定IPから送信されるため、ログ・監査が容易

## 検証

### 1. VNetの作成確認

```powershell
az network vnet show `
  --resource-group $RESOURCE_GROUP `
  --name "vnet-internal-rag-$ENV_NAME"
```

### 2. サブネット設定の確認

```powershell
# Private Endpoint Subnetの確認
az network vnet subnet show `
  --resource-group $RESOURCE_GROUP `
  --vnet-name "vnet-internal-rag-$ENV_NAME" `
  --name snet-private-endpoints `
  --query "{name:name, addressPrefix:addressPrefix, privateEndpointNetworkPolicies:privateEndpointNetworkPolicies}"
```

### 3. NSGルールの確認

```powershell
az network nsg rule list `
  --resource-group $RESOURCE_GROUP `
  --nsg-name "nsg-private-endpoints-$ENV_NAME" `
  --output table
```

### 4. Private DNS Zoneのリンク確認

```powershell
az network private-dns link vnet list `
  --resource-group $RESOURCE_GROUP `
  --zone-name privatelink.blob.core.windows.net `
  --output table
```

### 5. NAT Gatewayの確認

```powershell
# NAT Gatewayの確認
az network nat gateway show `
  --resource-group $RESOURCE_GROUP `
  --name "natgw-$ENV_NAME" `
  --query "{name:name, publicIpAddresses:publicIpAddresses[].id, subnets:subnets[].id}"

# NAT GatewayのPublic IP確認
az network public-ip show `
  --resource-group $RESOURCE_GROUP `
  --name "pip-natgw-$ENV_NAME" `
  --query "{name:name, ipAddress:ipAddress, sku:sku.name}"
```

## トラブルシューティング

### エラー: サブネットが既に存在する

**原因**: 同じ名前のサブネットが既に存在
**対処法**: 既存のサブネットを削除するか、別の名前を使用

### エラー: アドレス空間が重複

**原因**: サブネットのアドレスプレフィックスが重複
**対処法**: `parameters.bicepparam` でアドレス範囲を調整

### エラー: NSGの割り当てに失敗

**原因**: NSGリソースの作成前にサブネットに割り当てようとした
**対処法**: Bicepの依存関係が正しく設定されているか確認（`parent` プロパティの使用）

## ベストプラクティス

### アドレス空間の設計
- ✅ 将来の拡張を考慮して十分な空間を確保
- ✅ オンプレミスネットワークと重複しないアドレスを使用
- ✅ サブネットは用途別に分割

### NSGの設定
- ✅ 最小権限の原則を適用
- ✅ ログを有効化して通信を監視
- ✅ 定期的にルールを見直し

### Private DNS Zone
- ✅ 各Azureサービスに対応するゾーンを作成
- ✅ VNetリンクを忘れずに設定
- ✅ カスタムDNSサーバーを使用する場合は条件付きフォワーダーを設定

### NAT Gateway
- ✅ アウトバウンド通信が必要なサブネットにのみ関連付け
- ✅ Private EndpointサブネットにはNAT Gatewayを関連付けない
- ✅ 外部サービスへのアクセス制御には、NAT Gateway の Public IP を許可リストに追加
- ✅ コスト最適化: トラフィック量を監視し、必要に応じてタイムアウト設定を調整

## 次のステップ

ネットワーク基盤が完成したら、次のステップに進みましょう:

- [Step 02: ストレージの構築](../step02-storage/README.md)
- [デプロイガイドに戻る](../../docs/deployment-guide.md)

## 参考リンク

- [Azure Virtual Network のドキュメント](https://learn.microsoft.com/ja-jp/azure/virtual-network/)
- [Private Endpoint のドキュメント](https://learn.microsoft.com/ja-jp/azure/private-link/private-endpoint-overview)
- [Azure Private DNS のドキュメント](https://learn.microsoft.com/ja-jp/azure/dns/private-dns-overview)
- [Azure NAT Gateway のドキュメント](https://learn.microsoft.com/ja-jp/azure/nat-gateway/nat-overview)
- [NAT Gateway と仮想ネットワーク](https://learn.microsoft.com/ja-jp/azure/nat-gateway/nat-gateway-resource)
