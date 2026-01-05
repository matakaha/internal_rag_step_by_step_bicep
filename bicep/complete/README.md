# 一括デプロイガイド

このディレクトリには、RAG閉域環境の全てのリソースを一括でデプロイするためのBicepテンプレートが含まれています。

## 概要

`main.bicep` は以下の全ステップを自動的に実行します：

1. ネットワーク（VNet, NAT Gateway, Subnets）
2. ストレージアカウント（Private Endpoint付き）
3. Azure AI Foundry / OpenAI（Private Endpoint付き）
4. Azure AI Search（Shared Private Link付き）
5. Container Apps（RAGアプリケーション実行環境）
6. VM Runner（GitHub Actions用セルフホストランナー）

## 前提条件

- Azure CLI (最新版)
- Bicep CLI (最新版)
- 適切なAzure権限（Owner or Contributor + User Access Administrator）
- [前提条件ドキュメント](../../docs/prerequisites.md)の要件を全て満たしていること

## デプロイ方法

### 1. パラメータファイルの編集

`parameters.json` を編集して、環境に合わせた値を設定します：

```json
{
  "resourceGroupName": {
    "value": "rg-rag-closed-dev"  // リソースグループ名
  },
  "location": {
    "value": "japaneast"  // デプロイ先リージョン
  },
  "environmentName": {
    "value": "dev"  // 環境名（dev/stg/prod）
  },
  "projectName": {
    "value": "ragclosed"  // プロジェクト名
  },
  "vmAdminUsername": {
    "value": "azureuser"  // VM管理者名
  },
  "vmAdminPassword": {
    "value": "YourSecurePassword123!@#"  // 必ず変更してください
  }
}
```

**重要**: `vmAdminPassword` は必ず変更してください。本番環境では Key Vault 参照を使用することを推奨します。

### 2. Azure CLIでログイン

```bash
az login
az account set --subscription <your-subscription-id>
```

### 3. デプロイの実行

```bash
cd bicep/complete

az deployment sub create \
  --location japaneast \
  --template-file main.bicep \
  --parameters parameters.json
```

デプロイには約15-20分かかります。

### 4. デプロイ状態の確認

```bash
# デプロイの進行状況を確認
az deployment sub show \
  --name main \
  --query properties.provisioningState

# 作成されたリソースの一覧
az resource list \
  --resource-group rg-rag-closed-dev \
  --output table
```

## デプロイ後の設定

### 1. Shared Private Linkの承認

Azure AI SearchからStorage AccountへのShared Private Link接続を承認する必要があります：

```bash
RESOURCE_GROUP="rg-rag-closed-dev"
STORAGE_NAME="ragcloseddevst"

# 保留中の接続を確認
az network private-endpoint-connection list \
  --name $STORAGE_NAME \
  --resource-group $RESOURCE_GROUP \
  --type Microsoft.Storage/storageAccounts

# 承認
az network private-endpoint-connection approve \
  --name <connection-name> \
  --resource-name $STORAGE_NAME \
  --resource-group $RESOURCE_GROUP \
  --type Microsoft.Storage/storageAccounts
```

詳細は[プライベートインデックス構成ガイド](../../docs/private-indexing.md)を参照してください。

### 2. GitHub Runnerの設定

VM RunnerにGitHub Actionsランナーを登録します：

```bash
VM_NAME="ragclosed-dev-runner"

# VMにSSH接続（Bastionまたはシリアルコンソールを使用）
# 接続後、以下を実行：

cd /actions-runner
sudo -u azureuser ./config.sh \
  --url https://github.com/YOUR_ORG/YOUR_REPO \
  --token YOUR_GITHUB_TOKEN

sudo ./svc.sh install
sudo ./svc.sh start
```

詳細は[GitHub OIDC統合ガイド](../../docs/github-oidc.md)を参照してください。

### 3. インデックスの作成

AI Searchでドキュメントのインデックスを作成します：

[プライベートインデックス構成ガイド](../../docs/private-indexing.md)の手順に従ってください。

## 出力値

デプロイ完了後、以下の情報が出力されます：

```bash
az deployment sub show \
  --name main \
  --query properties.outputs
```

| 出力項目 | 説明 |
|---------|------|
| `resourceGroupName` | 作成されたリソースグループ名 |
| `vnetName` | VNet名 |
| `storageAccountName` | ストレージアカウント名 |
| `openAiAccountName` | OpenAIアカウント名 |
| `openAiEndpoint` | OpenAIエンドポイントURL |
| `searchServiceName` | AI Search サービス名 |
| `searchServiceEndpoint` | AI SearchエンドポイントURL |
| `containerAppName` | Container App名 |
| `containerAppFqdn` | Container AppのFQDN |
| `vmRunnerName` | VM Runner名 |
| `vmRunnerPrivateIp` | VM RunnerのプライベートIP |

## パラメータのカスタマイズ

### ネットワーク設定

既存のネットワークと競合しないように、アドレス空間を変更できます：

```json
{
  "vnetAddressPrefix": {
    "value": "10.0.0.0/16"
  },
  "defaultSubnetPrefix": {
    "value": "10.0.0.0/24"
  },
  "privateEndpointSubnetPrefix": {
    "value": "10.0.1.0/24"
  }
}
```

### OpenAIモデル設定

異なるモデルやバージョンを使用する場合：

```json
{
  "openAiModelName": {
    "value": "gpt-4o"
  },
  "openAiModelVersion": {
    "value": "2024-08-06"
  }
}
```

利用可能なモデルは以下で確認できます：

```bash
az cognitiveservices account list-models \
  --kind OpenAI \
  --location japaneast
```

## トラブルシューティング

### デプロイが失敗する

**原因1**: リソースプロバイダーが未登録

```bash
az provider register --namespace Microsoft.Network
az provider register --namespace Microsoft.Storage
az provider register --namespace Microsoft.CognitiveServices
az provider register --namespace Microsoft.Search
az provider register --namespace Microsoft.App
az provider register --namespace Microsoft.Compute
```

**原因2**: クォータ不足

特定のリソースタイプのクォータを確認してください。

**原因3**: OpenAI Serviceへのアクセスが未承認

https://aka.ms/oai/access から申請してください。

### Private Endpoint接続が失敗する

**症状**: Private Endpointの状態が "Pending" のまま

**解決方法**: 
1. DNS設定を確認
2. NSGルールを確認
3. 手動で接続を承認

### Container Appが起動しない

**症状**: Container Appの状態が "Failed"

**確認ポイント**:
1. コンテナイメージが正しいか
2. Managed Identityのロール割り当てが完了しているか
3. ログを確認: `az containerapp logs show`

## コスト最適化

### 開発環境での推奨設定

開発環境ではコストを抑えるために以下の変更を検討してください：

1. **AI Search**: Standard → Basic
2. **VM**: Standard_D2s_v3 → Standard_B2s
3. **Container Apps**: スケール設定を `minReplicas: 0` に変更

### 使用しない時間帯の停止

```bash
# VMの停止（開発時間外）
az vm deallocate --resource-group rg-rag-closed-dev --name ragclosed-dev-runner

# VMの起動
az vm start --resource-group rg-rag-closed-dev --name ragclosed-dev-runner
```

## クリーンアップ

全てのリソースを削除する場合：

```bash
az group delete \
  --name rg-rag-closed-dev \
  --yes \
  --no-wait
```

## 次のステップ

デプロイ完了後は、以下のドキュメントを参照してください：

1. [プライベートインデックス構成](../../docs/private-indexing.md) - ドキュメントのインデックス作成
2. [GitHub OIDC統合](../../docs/github-oidc.md) - CI/CDパイプラインの構築
3. RAGアプリケーションのデプロイ

## サポート

問題が発生した場合は、以下を確認してください：

- [前提条件](../../docs/prerequisites.md)
- [ステップバイステップガイド](../../docs/step-by-step.md)
- Azure Activity Logでエラー詳細を確認
