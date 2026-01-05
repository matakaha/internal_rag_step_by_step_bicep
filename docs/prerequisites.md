# 前提条件

このBicepテンプレートを使用してRAG閉域環境を構築する前に、以下の前提条件を満たす必要があります。

## 必要なツール

### 1. Azure CLI

最新版のAzure CLIをインストールしてください。

```bash
# インストール確認
az --version

# バージョンが古い場合はアップデート
az upgrade
```

**最小バージョン**: 2.50.0以上

### 2. Bicep CLI

BicepはAzure CLIに統合されていますが、最新版を確認してください。

```bash
# Bicepバージョン確認
az bicep version

# 最新版にアップデート
az bicep upgrade
```

**最小バージョン**: 0.20.0以上

## Azureサブスクリプション要件

### 1. 必要な権限

デプロイを実行するユーザーは、以下の権限が必要です：

- **サブスクリプションレベル**: 
  - リソースグループの作成権限
  - ロール割り当て権限
- **推奨ロール**: `Owner` または `Contributor` + `User Access Administrator`

権限の確認:
```bash
az role assignment list --assignee <your-user-id> --scope /subscriptions/<subscription-id>
```

### 2. リソースプロバイダーの登録

以下のリソースプロバイダーが登録されている必要があります：

```bash
az provider register --namespace Microsoft.Network
az provider register --namespace Microsoft.Storage
az provider register --namespace Microsoft.CognitiveServices
az provider register --namespace Microsoft.Search
az provider register --namespace Microsoft.App
az provider register --namespace Microsoft.Compute
az provider register --namespace Microsoft.OperationalInsights
```

登録状態の確認:
```bash
az provider show --namespace Microsoft.Network --query "registrationState"
```

### 3. リソースクォータ

以下のリソースクォータが十分にあることを確認してください：

| リソース種類 | 必要数 | 確認コマンド |
|------------|-------|------------|
| Virtual Networks | 1 | `az network vnet list` |
| Public IP Addresses | 1 | `az network public-ip list` |
| NAT Gateways | 1 | `az network nat gateway list` |
| Storage Accounts | 1 | `az storage account list` |
| Cognitive Services | 1 | `az cognitiveservices account list` |
| Search Services | 1 | `az search service list` |
| Container Apps | 1 | `az containerapp list` |
| Virtual Machines | 1 | `az vm list` |

## Azure OpenAI Service

### 1. アクセス申請

Azure OpenAI Serviceは申請制です。事前にアクセスを申請してください：

https://aka.ms/oai/access

### 2. 利用可能なリージョン

Azure OpenAI Serviceは特定のリージョンでのみ利用可能です。以下のリージョンを推奨します：

- Japan East
- East US
- West Europe

リージョンごとの利用可能なモデルを確認:
```bash
az cognitiveservices account list-skus --kind OpenAI --location japaneast
```

### 3. モデルのクォータ

GPT-4oおよびtext-embedding-ada-002のクォータが必要です。

クォータの確認:
```bash
az cognitiveservices account list-usages \
  --name <openai-account-name> \
  --resource-group <resource-group-name>
```

## ネットワーク要件

### 1. IPアドレス空間

デフォルトでは以下のアドレス空間を使用します：

- VNet: `10.0.0.0/16`
- Default Subnet: `10.0.0.0/24`
- Private Endpoint Subnet: `10.0.1.0/24`

既存のネットワークと競合しないことを確認してください。

### 2. DNSの考慮事項

Private Endpointを使用するため、以下のPrivate DNS Zonesが作成されます：

- `privatelink.blob.core.windows.net`
- `privatelink.openai.azure.com`
- `privatelink.search.windows.net`

既存のPrivate DNS Zonesとの競合に注意してください。

## GitHub要件（オプション）

VM RunnerでGitHub Actionsを使用する場合：

### 1. GitHubアカウント

- GitHub Organization または Personal Repository

### 2. GitHub Personal Access Token (PAT)

Self-hosted runnerを登録するためのPATが必要です：

- Scope: `repo` (full control)
- Scope: `workflow`

PATの作成: https://github.com/settings/tokens

### 3. OIDC設定（推奨）

Managed Identityを使用したOIDC認証を設定する場合は、[GitHub OIDC統合ガイド](github-oidc.md)を参照してください。

## コスト見積もり

このソリューションのデプロイには、以下のリソースに対する課金が発生します：

| リソース | 推定月額コスト (円) |
|---------|-------------------|
| NAT Gateway | ¥4,000 - ¥6,000 |
| Storage Account | ¥500 - ¥2,000 |
| Azure OpenAI (GPT-4o) | 使用量に依存 |
| Azure AI Search (Standard) | ¥28,000 - ¥35,000 |
| Container Apps | ¥3,000 - ¥10,000 |
| VM (D2s_v3) | ¥10,000 - ¥12,000 |
| Log Analytics | ¥1,000 - ¥3,000 |

**合計推定**: ¥46,500 - ¥68,000/月

※実際のコストは使用量により変動します。

## 次のステップ

前提条件を満たしたら、以下のいずれかの方法でデプロイを開始してください：

- [ステップバイステップガイド](step-by-step.md) - 段階的にデプロイ
- [一括デプロイ](../bicep/complete/README.md) - 全てを一度にデプロイ
