# GitHub OIDC統合ガイド

このガイドでは、GitHub ActionsとAzure Managed IdentityをOIDC（OpenID Connect）で統合し、シークレット不要で安全にAzureリソースにアクセスする方法を説明します。

## 概要

OIDC統合により以下が実現できます：

- **シークレット不要**: Azure資格情報（Client Secret等）をGitHubに保存不要
- **短命トークン**: 一時的なアクセストークンを使用
- **きめ細かい権限制御**: 特定のリポジトリ・ブランチのみにアクセス許可

## アーキテクチャ

```
[GitHub Actions Workflow]
    |
    | (1) OIDC Token Request
    v
[GitHub OIDC Provider]
    |
    | (2) ID Token
    v
[Azure AD / Entra ID]
    |
    | (3) Federated Credential Validation
    v
[Managed Identity / Service Principal]
    |
    | (4) Azure Access Token
    v
[Azure Resources]
```

## 前提条件

- Azure サブスクリプション
- GitHubリポジトリ（Organization or Personal）
- Azure CLI
- 適切な権限（Application Administrator or Owner）

## セットアップ手順

### Step 1: Managed Identity または Service Principal の作成

#### オプションA: User-Assigned Managed Identity（推奨）

```bash
RESOURCE_GROUP="rg-rag-closed-dev"
IDENTITY_NAME="github-actions-identity"

# Managed Identityの作成
az identity create \
  --resource-group $RESOURCE_GROUP \
  --name $IDENTITY_NAME \
  --location japaneast

# Client IDとPrincipal IDを取得
CLIENT_ID=$(az identity show \
  --resource-group $RESOURCE_GROUP \
  --name $IDENTITY_NAME \
  --query clientId -o tsv)

PRINCIPAL_ID=$(az identity show \
  --resource-group $RESOURCE_GROUP \
  --name $IDENTITY_NAME \
  --query principalId -o tsv)

echo "CLIENT_ID: $CLIENT_ID"
echo "PRINCIPAL_ID: $PRINCIPAL_ID"
```

#### オプションB: Service Principal

```bash
APP_NAME="github-actions-sp"

# Service Principalの作成
az ad sp create-for-rbac \
  --name $APP_NAME \
  --role contributor \
  --scopes /subscriptions/{subscription-id}/resourceGroups/$RESOURCE_GROUP

# 出力からappIdとtenantを保存
```

### Step 2: Federated Credentialの設定

GitHubリポジトリを信頼する設定を追加します。

#### Managed Identityの場合

```bash
REPO_OWNER="your-github-org"
REPO_NAME="your-repo-name"
ENTITY="ref:refs/heads/main"  # mainブランチからのみ許可

# Federated Credentialの作成
cat > federated-credential.json << EOF
{
  "name": "github-federated-credential",
  "issuer": "https://token.actions.githubusercontent.com",
  "subject": "repo:${REPO_OWNER}/${REPO_NAME}:${ENTITY}",
  "audiences": [
    "api://AzureADTokenExchange"
  ]
}
EOF

IDENTITY_OBJECT_ID=$(az identity show \
  --resource-group $RESOURCE_GROUP \
  --name $IDENTITY_NAME \
  --query id -o tsv)

az rest --method POST \
  --uri "${IDENTITY_OBJECT_ID}/federatedIdentityCredentials?api-version=2022-01-31-preview" \
  --body @federated-credential.json
```

#### Service Principalの場合

```bash
APP_OBJECT_ID=$(az ad app show --id $CLIENT_ID --query id -o tsv)

az rest --method POST \
  --uri "https://graph.microsoft.com/beta/applications/${APP_OBJECT_ID}/federatedIdentityCredentials" \
  --body @federated-credential.json
```

### Step 3: RBACロールの割り当て

Managed Identityに必要な権限を付与します。

```bash
SUBSCRIPTION_ID=$(az account show --query id -o tsv)

# Contributorロール（リソースグループスコープ）
az role assignment create \
  --assignee $PRINCIPAL_ID \
  --role Contributor \
  --scope /subscriptions/$SUBSCRIPTION_ID/resourceGroups/$RESOURCE_GROUP

# 特定のリソースへのアクセス
# 例: Storage Blob Data Contributor
STORAGE_NAME="ragcloseddevst"
STORAGE_ID=$(az storage account show \
  --resource-group $RESOURCE_GROUP \
  --name $STORAGE_NAME \
  --query id -o tsv)

az role assignment create \
  --assignee $PRINCIPAL_ID \
  --role "Storage Blob Data Contributor" \
  --scope $STORAGE_ID

# 例: Cognitive Services OpenAI User
OPENAI_NAME="ragclosed-dev-openai"
OPENAI_ID=$(az cognitiveservices account show \
  --resource-group $RESOURCE_GROUP \
  --name $OPENAI_NAME \
  --query id -o tsv)

az role assignment create \
  --assignee $PRINCIPAL_ID \
  --role "Cognitive Services OpenAI User" \
  --scope $OPENAI_ID
```

### Step 4: GitHub Secretsの設定

以下の情報をGitHub Secretsに追加します：

1. GitHubリポジトリの **Settings** > **Secrets and variables** > **Actions** を開く
2. 以下のシークレットを追加：

| Secret Name | 値 | 説明 |
|------------|-----|------|
| `AZURE_CLIENT_ID` | `$CLIENT_ID` | Managed IdentityのClient ID |
| `AZURE_TENANT_ID` | テナントID | Azure ADのテナントID |
| `AZURE_SUBSCRIPTION_ID` | サブスクリプションID | AzureサブスクリプションID |

```bash
# テナントIDの取得
TENANT_ID=$(az account show --query tenantId -o tsv)

echo "AZURE_CLIENT_ID: $CLIENT_ID"
echo "AZURE_TENANT_ID: $TENANT_ID"
echo "AZURE_SUBSCRIPTION_ID: $SUBSCRIPTION_ID"
```

### Step 5: GitHub Actions Workflowの作成

`.github/workflows/deploy.yml` を作成します：

```yaml
name: Deploy to Azure

on:
  push:
    branches:
      - main
  workflow_dispatch:

permissions:
  id-token: write  # OIDC token取得に必要
  contents: read

jobs:
  deploy:
    runs-on: ubuntu-latest
    
    steps:
      - name: Checkout code
        uses: actions/checkout@v4
      
      - name: Azure Login via OIDC
        uses: azure/login@v1
        with:
          client-id: ${{ secrets.AZURE_CLIENT_ID }}
          tenant-id: ${{ secrets.AZURE_TENANT_ID }}
          subscription-id: ${{ secrets.AZURE_SUBSCRIPTION_ID }}
      
      - name: Deploy Bicep
        run: |
          az deployment group create \
            --resource-group rg-rag-closed-dev \
            --template-file bicep/complete/main.bicep \
            --parameters bicep/complete/parameters.json
      
      - name: Azure Logout
        run: az logout
        if: always()
```

## セルフホストランナーでの使用

閉域環境のVM Runner（Step 6でデプロイしたVM）でも同様の設定が可能です。

### VM RunnerにManaged Identityを割り当て

VMには既にSystem-Assigned Managed Identityが有効化されています：

```bash
VM_NAME="ragclosed-dev-runner"

# VMのManaged Identity Principal IDを取得
VM_IDENTITY=$(az vm show \
  --resource-group $RESOURCE_GROUP \
  --name $VM_NAME \
  --query identity.principalId -o tsv)

# RBACロールを割り当て
az role assignment create \
  --assignee $VM_IDENTITY \
  --role Contributor \
  --scope /subscriptions/$SUBSCRIPTION_ID/resourceGroups/$RESOURCE_GROUP
```

### VM内でのAzure CLI認証

VM内で実行するGitHub Actions Runnerは、VM自身のManaged Identityを使用できます：

```yaml
name: Deploy from Self-Hosted Runner

on:
  push:
    branches:
      - main

jobs:
  deploy:
    runs-on: self-hosted  # セルフホストランナーを使用
    
    steps:
      - name: Checkout code
        uses: actions/checkout@v4
      
      - name: Azure Login with VM Managed Identity
        run: |
          az login --identity
          az account set --subscription ${{ secrets.AZURE_SUBSCRIPTION_ID }}
      
      - name: Deploy Bicep
        run: |
          az deployment group create \
            --resource-group rg-rag-closed-dev \
            --template-file bicep/complete/main.bicep \
            --parameters bicep/complete/parameters.json
```

## 高度な設定

### 特定の環境別にFederated Credentialを設定

#### 本番環境用（mainブランチのみ）

```bash
cat > federated-credential-prod.json << EOF
{
  "name": "github-federated-prod",
  "issuer": "https://token.actions.githubusercontent.com",
  "subject": "repo:${REPO_OWNER}/${REPO_NAME}:ref:refs/heads/main",
  "audiences": [
    "api://AzureADTokenExchange"
  ]
}
EOF
```

#### 開発環境用（developブランチのみ）

```bash
cat > federated-credential-dev.json << EOF
{
  "name": "github-federated-dev",
  "issuer": "https://token.actions.githubusercontent.com",
  "subject": "repo:${REPO_OWNER}/${REPO_NAME}:ref:refs/heads/develop",
  "audiences": [
    "api://AzureADTokenExchange"
  ]
}
EOF
```

#### Pull Request用

```bash
cat > federated-credential-pr.json << EOF
{
  "name": "github-federated-pr",
  "issuer": "https://token.actions.githubusercontent.com",
  "subject": "repo:${REPO_OWNER}/${REPO_NAME}:pull_request",
  "audiences": [
    "api://AzureADTokenExchange"
  ]
}
EOF
```

### 環境別Workflowの例

```yaml
name: Multi-Environment Deployment

on:
  push:
    branches:
      - main
      - develop
  pull_request:
    branches:
      - main

permissions:
  id-token: write
  contents: read

jobs:
  deploy-dev:
    if: github.ref == 'refs/heads/develop'
    runs-on: ubuntu-latest
    environment: development
    
    steps:
      - uses: actions/checkout@v4
      
      - name: Azure Login (Dev)
        uses: azure/login@v1
        with:
          client-id: ${{ secrets.AZURE_CLIENT_ID_DEV }}
          tenant-id: ${{ secrets.AZURE_TENANT_ID }}
          subscription-id: ${{ secrets.AZURE_SUBSCRIPTION_ID }}
      
      - name: Deploy to Dev
        run: |
          az deployment group create \
            --resource-group rg-rag-closed-dev \
            --template-file bicep/complete/main.bicep \
            --parameters environmentName=dev
  
  deploy-prod:
    if: github.ref == 'refs/heads/main'
    runs-on: ubuntu-latest
    environment: production
    
    steps:
      - uses: actions/checkout@v4
      
      - name: Azure Login (Prod)
        uses: azure/login@v1
        with:
          client-id: ${{ secrets.AZURE_CLIENT_ID_PROD }}
          tenant-id: ${{ secrets.AZURE_TENANT_ID }}
          subscription-id: ${{ secrets.AZURE_SUBSCRIPTION_ID }}
      
      - name: Deploy to Prod
        run: |
          az deployment group create \
            --resource-group rg-rag-closed-prod \
            --template-file bicep/complete/main.bicep \
            --parameters environmentName=prod
```

## トラブルシューティング

### エラー: "Failed to get OIDC token"

**原因**: `permissions: id-token: write` が設定されていない

**解決方法**: Workflowファイルに `permissions` セクションを追加

### エラー: "AADSTS70021: No matching federated identity"

**原因**: Federated CredentialのSubjectがGitHubリポジトリ/ブランチと一致しない

**確認ポイント**:
- リポジトリオーナー名とリポジトリ名が正しいか
- ブランチ名が正しいか
- Federated Credentialが正しく作成されているか

```bash
# Federated Credentialの確認
az rest --method GET \
  --uri "${IDENTITY_OBJECT_ID}/federatedIdentityCredentials?api-version=2022-01-31-preview"
```

### エラー: "Authorization failed"

**原因**: Managed Identityに適切なRBACロールが割り当てられていない

**解決方法**: 必要なロールを割り当て

```bash
az role assignment list --assignee $PRINCIPAL_ID --all
```

## セキュリティのベストプラクティス

1. **最小権限の原則**: 必要最小限のRBACロールのみを付与
2. **スコープの制限**: リソースグループまたはリソースレベルでロールを割り当て
3. **ブランチ保護**: mainブランチへの直接プッシュを禁止し、Pull Requestを必須化
4. **環境の分離**: 開発/本番で異なるManaged Identityを使用
5. **監査ログ**: Azure Activity Logでデプロイ操作を監視

## 参考情報

- [GitHub Actions - Azure Login with OIDC](https://docs.github.com/actions/deployment/security-hardening-your-deployments/configuring-openid-connect-in-azure)
- [Azure - Workload Identity Federation](https://learn.microsoft.com/azure/active-directory/develop/workload-identity-federation)
- [Azure - Managed Identities](https://learn.microsoft.com/azure/active-directory/managed-identities-azure-resources/overview)
