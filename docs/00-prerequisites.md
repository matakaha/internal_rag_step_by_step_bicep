# 前提条件

このリポジトリを使用してAzure環境を構築するには、以下の前提条件を満たす必要があります。

## 必要なツール

### 1. Azure CLI
Azure CLIをインストールしてください。

**Azure CLIとは**: Azureリソースを管理するためのコマンドラインツールです。PowerShellやターミナルから`az`コマンドでAzureを操作できます。

```powershell
# インストール確認
az --version

# ログイン
az login

# サブスクリプション確認
az account show
```

[Azure CLI のインストール](https://learn.microsoft.com/ja-jp/cli/azure/install-azure-cli)

### 2. Bicep CLI
Bicep CLIは通常、Azure CLIと共にインストールされます。

**Bicepとは**: Azureリソースをコードとして定義できるIaC（Infrastructure as Code）ツールです。JSONベースのARM（Azure Resource Manager）テンプレートよりもシンプルで読みやすい構文を使用します。

```powershell
# インストール確認
az bicep version

# 最新版へアップグレード
az bicep upgrade
```

### 3. PowerShell 7以上（推奨）
デプロイスクリプトの実行には PowerShell 7 以上を推奨します。

```powershell
# バージョン確認
$PSVersionTable.PSVersion
```

[PowerShell のインストール](https://learn.microsoft.com/ja-jp/powershell/scripting/install/installing-powershell)

### 4. Visual Studio Code（推奨）
Bicep開発には VS Code と Bicep 拡張機能の使用を推奨します。

- [Visual Studio Code](https://code.visualstudio.com/)
- [Bicep 拡張機能](https://marketplace.visualstudio.com/items?itemName=ms-azuretools.vscode-bicep)

## Azureサブスクリプション

### 必要な権限
以下のリソースを作成する権限が必要です:

- **共同作成者**ロールまたは同等の権限
- 特定のリソースプロバイダーの登録権限

### リソースプロバイダーの登録

**リソースプロバイダーとは**: Azureサービスの種類ごとにAPIを提供するコンポーネントです。初回使用時に登録が必要です。

```powershell
# 必要なリソースプロバイダーを登録
az provider register --namespace Microsoft.Network
az provider register --namespace Microsoft.Storage
az provider register --namespace Microsoft.MachineLearningServices
az provider register --namespace Microsoft.CognitiveServices
az provider register --namespace Microsoft.Search
az provider register --namespace Microsoft.Web
az provider register --namespace Microsoft.Insights

# 登録状態の確認
az provider show --namespace Microsoft.Network --query "registrationState"
```

## Azure リソースクォータ

以下のリソースクォータが十分であることを確認してください:

| リソース | 必要数 | 確認方法 |
|---------|-------|---------|
| vCPU | 4+ | `az vm list-usage --location japaneast` |
| Storage Accounts | 1+ | サブスクリプション制限を確認 |
| Microsoft Foundry Hub | 1+ | リージョン別に確認 |
| AI Search | 1+ | サブスクリプション制限を確認 |

### 6. GitHub CLI (オプション)

GitHub Secretsの設定を効率化できます(手動設定でも可)。

```powershell
# インストール確認
gh --version

# インストール方法(winget使用)
winget install --id GitHub.cli

# 認証
gh auth login
```

> **💡 ヒント**: GitHub CLIがない場合でも、GitHub Web UIから手動でSecretsを設定できます。

## ネットワーク設計の考慮事項

### IPアドレス範囲
以下のIPアドレス範囲を使用します(必要に応じて変更可能):

- **VNet**: 10.0.0.0/16
- **Private Endpoint Subnet**: 10.0.1.0/24
- **App Integration Subnet**: 10.0.2.0/24
- **Runner Subnet**: 10.0.10.0/24 (Step 07で追加)

### DNS設定
Private EndpointのDNS解決のため、以下のPrivate DNS Zoneが作成されます:

- `privatelink.blob.core.windows.net`
- `privatelink.file.core.windows.net`
- `privatelink.api.azureml.ms`
- `privatelink.notebooks.azure.net`
- `privatelink.openai.azure.com`
- `privatelink.search.windows.net`
- `privatelink.azurewebsites.net`
- `privatelink.vaultcore.azure.net` (Step 06で追加)

## 事前準備タスク

以下のタスクを事前に完了してください。

### 1. Azure AD オブジェクト ID の取得

Key Vault のアクセスポリシー設定に必要です。

```powershell
# 現在のユーザーのオブジェクトIDを取得
az ad signed-in-user show --query id -o tsv
```

この値を `parameters.bicepparam` の `adminObjectId` パラメータに設定します。

### 2. GitHub Personal Access Token (PAT) の作成

Self-hosted Runner の登録に必要です。

#### 作成手順

1. https://github.com/settings/tokens にアクセス
2. **"Generate new token (classic)"** をクリック
   - **注意**: "Fine-grained tokens" ではなく "Tokens (classic)" を選択してください
3. Token の設定:
   - **Note**: `Azure Self-hosted Runner` など、わかりやすい名前を入力
   - **Expiration**: 有効期限を選択(例: 90 days)
4. 必要なスコープを選択:
   - ✅ `repo` - リポジトリへのフルアクセス(必須)
   - ✅ `workflow` - ワークフローの更新(必須)
   - ✅ `admin:org` → `manage_runners:org` - 組織レベルのランナー管理(組織使用時のみ)
5. **"Generate token"** をクリック
6. **トークンをコピーして安全に保管**

> **⚠️ 重要**: 
> - トークンは `ghp_` で始まる形式です
> - トークンは生成後すぐにコピーしてください。再表示できません
> - このトークンは Step 06 で Key Vault に保存します

### 3. SSH 鍵ペアの生成

Self-hosted Runner VM への SSH 接続用の鍵ペアを生成します。

```powershell
# .ssh ディレクトリが存在しない場合は作成
if (!(Test-Path "$env:USERPROFILE\.ssh")) {
    New-Item -ItemType Directory -Path "$env:USERPROFILE\.ssh" -Force
}

# SSH 鍵ペアを生成(パスフレーズ入力を求められます)
ssh-keygen -t rsa -b 4096 -f "$env:USERPROFILE\.ssh\id_rsa_azure_runner"

# 公開鍵の内容を表示
Get-Content "$env:USERPROFILE\.ssh\id_rsa_azure_runner.pub"
```

> **💡 ヒント**:
> - パスフレーズは空欄でも構いませんが、セキュリティを高めるため設定を推奨します
> - 公開鍵の内容(`ssh-rsa AAA...`で始まる文字列)をコピーしてください
> - この公開鍵は、Step 07 (Runner VM) の `parameters.bicepparam` で使用します

**公開鍵の確認**:

```powershell
# 後で再度確認する場合
Get-Content "$env:USERPROFILE\.ssh\id_rsa_azure_runner.pub"
```

### 4. Azure サービスプリンシパルの作成(オプション)

GitHub Actions から Azure にデプロイする場合に必要です。

> **注意**: このガイドでは Self-hosted Runner を使用するため、サービスプリンシパルは**オプション**です。GitHub-hosted Runner を使用する場合のみ必要になります。

#### OIDC 認証方式(推奨)

```powershell
$SUBSCRIPTION_ID = az account show --query id -o tsv
$RESOURCE_GROUP = "rg-internal-rag-dev"

# サービスプリンシパルを作成
az ad sp create-for-rbac --name "sp-github-actions-internal-rag" `
  --role contributor `
  --scopes /subscriptions/$SUBSCRIPTION_ID/resourceGroups/$RESOURCE_GROUP `
  --sdk-auth
```

出力された JSON から、以下の値をメモしてください:
- `clientId` (Application ID)
- `tenantId`
- `subscriptionId`

#### Federated Credential の作成(OIDC 方式)

```powershell
$APP_ID = "YOUR_CLIENT_ID"  # 上記で取得した clientId
$GITHUB_REPO = "your-org/your-repo"  # GitHub リポジトリ名

# main ブランチ用
az ad app federated-credential create `
  --id $APP_ID `
  --parameters '{
    "name": "github-main",
    "issuer": "https://token.actions.githubusercontent.com",
    "subject": "repo:'$GITHUB_REPO':ref:refs/heads/main",
    "audiences": ["api://AzureADTokenExchange"]
  }'

# Pull Request 用
az ad app federated-credential create `
  --id $APP_ID `
  --parameters '{
    "name": "github-pr",
    "issuer": "https://token.actions.githubusercontent.com",
    "subject": "repo:'$GITHUB_REPO':pull_request",
    "audiences": ["api://AzureADTokenExchange"]
  }'
```

## トラブルシューティング

### GitHub PAT 作成エラー

**エラー**: スコープ選択画面が表示されない

**対処法**:
1. Personal access tokens (classic) を使用しているか確認
2. Fine-grained tokens ではなく Classic を選択

### SSH 鍵生成エラー

**エラー**: `ssh-keygen: command not found`

**対処法**:
- Windows の場合、OpenSSH Client がインストールされているか確認
- PowerShell で以下を実行:
```powershell
Get-WindowsCapability -Online | Where-Object Name -like 'OpenSSH.Client*'
```

### Azure CLI 権限エラー

**エラー**: `Insufficient privileges to complete the operation`

**対処法**:
1. サブスクリプションへの共同作成者権限があるか確認
2. 別のサブスクリプションに切り替える:
```powershell
az account set --subscription "YOUR_SUBSCRIPTION_ID"
```

## コスト見積もり

このアーキテクチャのデプロイには以下のコストが発生します（概算）:

| サービス | 月額概算（JPY） |
|---------|----------------|
| Virtual Network | 無料 |
| NAT Gateway | ¥4,000〜 |
| Private Endpoint (7個) | ¥7,000〜 |
| Storage Account (LRS) | ¥3,000〜 |
| Microsoft Foundry Hub | ¥0〜（使用量課金） |
| Azure OpenAI | 使用量課金 |
| AI Search (Basic) | ¥10,000〜 |
| App Service (B1) | ¥2,000〜 |
| Key Vault | ¥500〜 (Step 06で追加) |
| Virtual Machine (B2s) | ¥3,000〜 (Step 07で追加) |

**合計概算**: ￥29,500～42,500/月

**注**: Private Endpointは以下が作成されます:
- 基本構成(Step 01-05): Storage Blob、Storage File、Microsoft Foundry Hub、Azure OpenAI、AI Search、App Service、Function App
- 追加構成(Step 06): Key Vault

> **⚠️ 重要**: 実際のコストは使用量により大きく変動します。使用後は**必ずリソースを削除**してください。

## 次のステップ

前提条件を満たし、事前準備タスクを完了したら、次のドキュメントに進んでください:

### 基本構成(Step 01-05)
- [アーキテクチャ概要](01-architecture.md)
- [デプロイガイド](deployment-guide.md)

### 拡張構成(Step 06-07)
- [Step 06: Key Vault のデプロイ](../bicep/step06-keyvault/README.md)
- [Step 07: Self-hosted Runner のデプロイ](../bicep/step07-runner/README.md)

## サポート

質問や問題が発生した場合:
1. まず[トラブルシューティング](#トラブルシューティング)セクションを確認
2. GitHub Issues で報告
3. [Azure ドキュメント](https://learn.microsoft.com/azure/)を参照
