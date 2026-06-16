# Step 02: ストレージの構築

このステップでは、RAGシステムで使用するAzure Storage Accountを構築します。

## 学習目標

- Azure Storage Accountの作成
- Private Endpointの設定
- パブリックアクセスの無効化
- Blobコンテナの作成

## 作成されるリソース

| リソース | 種類 | 目的 |
|---------|------|------|
| Storage Account | `Microsoft.Storage/storageAccounts` | ドキュメント・データの保存 |
| Blob Container | `Microsoft.Storage/storageAccounts/blobServices/containers` | RAG用ドキュメント格納 |
| Private Endpoint (Blob) | `Microsoft.Network/privateEndpoints` | Blob Serviceへの閉域接続 |
| Private Endpoint (File) | `Microsoft.Network/privateEndpoints` | File Serviceへの閉域接続 |

## デプロイ手順

### 1. パラメータファイルの編集

`parameters.bicepparam` を環境に合わせて編集します。

**重要**: Storage Account名は**グローバルで一意**である必要があります。
- 3-24文字
- 英数字のみ（ハイフン不可）
- 既定値: `stinternalrag{environmentName}`（例: `stinternalragdev`）
- 既に使用されている名前の場合は変更してください

### 2. デプロイの実行

```powershell
# 環境変数の設定（Step 01で設定済みの場合はスキップ）
$RESOURCE_GROUP = "rg-internal-rag-dev"
$ENV_NAME = "dev"

# Step 01のデプロイが完了していることを確認

# デプロイ
az deployment group create `
  --resource-group $RESOURCE_GROUP `
  --template-file main.bicep `
  --parameters parameters.bicepparam `
  --parameters vnetName="vnet-internal-rag-$ENV_NAME"
```

### 3. デプロイ結果の確認

```powershell
# Storage Accountの確認
az storage account show `
  --resource-group $RESOURCE_GROUP `
  --name "stinternalrag$ENV_NAME" `
  --query "{name:name, publicNetworkAccess:publicNetworkAccess}"

# Private Endpointの確認
az network private-endpoint show `
  --resource-group $RESOURCE_GROUP `
  --name "pe-storage-blob-$ENV_NAME" `
  --query "privateLinkServiceConnections[0].privateLinkServiceConnectionState"
```

## ポイント

### セキュリティ設定

- `publicNetworkAccess: 'Disabled'`: パブリックアクセス無効化
- `allowBlobPublicAccess: false`: Blob匿名アクセス無効化
- `minimumTlsVersion: 'TLS1_2'`: TLS 1.2以上を強制
- `networkAcls.bypass: 'None'`: Trusted Services バイパスを無効化

### Private Endpoint

Private Endpointを使用することで:
- インターネット経由ではなくVNet内の通信で接続
- DNSの自動設定でシームレスなアクセス
- NSGによる通信制御が可能

## 次のステップ

- [Step 03: Microsoft Foundryの構築](../step03-microsoft-foundry/README.md)
