# Step 04: AI Searchの構築

このステップでは、Azure AI Searchを使用したベクトル検索環境を構築します。

## 学習目標

- AI Searchサービスの作成
- ベクトル検索の有効化
- Private Endpointの設定
- マネージドIDの設定

## 作成されるリソース

| リソース | 種類 | 目的 |
|---------|------|------|
| AI Search Service | `Microsoft.Search/searchServices` | ベクトル検索 |
| Private Endpoint | `Microsoft.Network/privateEndpoints` | 閉域接続 |

## デプロイ手順

### 1. パラメータファイルの編集

`parameters.bicepparam` を環境に合わせて編集します。

### 2. デプロイの実行

```powershell
# 環境変数の設定（Step 01で設定済みの場合はスキップ）
$RESOURCE_GROUP = "rg-internal-rag-dev"
$ENV_NAME = "dev"

# Step 01 のデプロイが完了していることを確認

# デプロイ (約5-10分)
az deployment group create `
  --resource-group $RESOURCE_GROUP `
  --template-file main.bicep `
  --parameters parameters.bicepparam `
  --parameters vnetName="vnet-internal-rag-$ENV_NAME"
```

### 3. デプロイ結果の確認

```powershell
# AI Searchの確認
az search service show `
  --resource-group $RESOURCE_GROUP `
  --name "srch-internal-rag-$ENV_NAME"

# Private Endpointの確認
az network private-endpoint list `
  --resource-group $RESOURCE_GROUP `
  --query "[?contains(name, 'search')].{Name:name, State:privateLinkServiceConnections[0].privateLinkServiceConnectionState.status}" `
  --output table
```

## ポイント

### AI Search
- Basic SKU: 学習・開発用
- ベクトル検索対応
- セマンティック検索対応

### セキュリティ
- パブリックネットワークアクセス無効化
- Private Endpoint経由の接続
- マネージドIDによる認証（RBAC）
  - `authOptions.aadOrApiKey`: Azure AD認証とAPIキー認証の両方を有効化
  - `aadAuthFailureMode: http401WithBearerChallenge`: Azure AD認証失敗時に適切なチャレンジを返す
- **Trusted Service設定**: `networkRuleSet.bypass: 'AzureServices'`
  - Azure OpenAI (Cognitive Services)など信頼されたAzureサービスがプライベートネットワーク経由でアクセス可能
  - Private Endpoint構成でもAzure OpenAIの「On Your Data」機能が動作

### ベクトル検索
- Azure OpenAIのEmbeddingモデルと連携
- 高速な類似度検索
- ハイブリッド検索対応

## 次のステップ

- [Step 05: Computeの構築](../step05-compute/README.md)
