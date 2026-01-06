# デプロイガイド

このガイドでは、Step by Stepで閉域RAG環境を構築する方法を説明します。

## デプロイ方法の選択

### オプション1: ステップバイステップデプロイ（推奨）
各ステップを順番にデプロイし、学びながら構築します。

**メリット**:
- 各コンポーネントの役割を理解できる
- 問題が発生した際の切り分けが容易
- 段階的に学習できる

**デプロイ時間**: 約60-90分

### オプション2: 統合デプロイ
すべてのリソースを一括でデプロイします。

**メリット**:
- 短時間でデプロイ完了
- 本番環境へのデプロイに適している

**デプロイ時間**: 約30-45分

## ステップバイステップデプロイ

### 準備

1. リポジトリのクローン
```powershell
git clone https://github.com/matakaha/internal_rag_step_by_step.git
cd internal_rag_step_by_step
```

2. Azure CLIでログイン
```powershell
# Azureにログイン
az login

# サブスクリプションの一覧を表示
az account list --output table

# 使用するサブスクリプションを設定
az account set --subscription "<your-subscription-id-or-name>"

# 設定されたサブスクリプションを確認
az account show --query "{Name:name, SubscriptionId:id, State:state}" --output table
```

**注意**: 複数のサブスクリプションがある場合は、正しいサブスクリプションを選択してください。

3. 環境変数の設定
```powershell
# リソースグループ名
$RESOURCE_GROUP = "rg-internal-rag-dev"
# デプロイ先リージョン
$LOCATION = "japaneast"
# 環境名（リソース名のプレフィックスに使用）
$ENV_NAME = "dev"

# リソースグループの作成
az group create --name $RESOURCE_GROUP --location $LOCATION
```

### Step 01: ネットワーク基盤のデプロイ

**学習内容**: VNet、サブネット、NSG、Private DNS Zoneの構築

```powershell
cd bicep/step01-networking

# パラメータファイルの確認・編集
# environmentName, location, アドレス範囲を確認
notepad parameters.bicepparam

# デプロイ
az deployment group create `
  --resource-group $RESOURCE_GROUP `
  --template-file main.bicep `
  --parameters parameters.bicepparam

# デプロイ結果の確認
az network vnet show `
  --resource-group $RESOURCE_GROUP `
  --name "vnet-internal-rag-$ENV_NAME" `
  --query "{name:name, addressSpace:addressSpace.addressPrefixes, subnets:subnets[].name}"
```

**所要時間**: 約5分

**詳細**: [Step 01 README](../bicep/step01-networking/README.md)

### Step 02: ストレージのデプロイ

**学習内容**: Storage Account、Private Endpoint、DNS統合

```powershell
cd ../step02-storage

# パラメータファイルの確認・編集
# storageAccountName（ハイフンなし、小文字のみ）を確認
notepad parameters.bicepparam

# デプロイ
az deployment group create `
  --resource-group $RESOURCE_GROUP `
  --template-file main.bicep `
  --parameters parameters.bicepparam `
  --parameters vnetName="vnet-internal-rag-$ENV_NAME"

# デプロイ結果の確認
az storage account show `
  --resource-group $RESOURCE_GROUP `
  --name "stinternalrag$ENV_NAME" `
  --query "{name:name, publicNetworkAccess:publicNetworkAccess, privateEndpointConnections:length(privateEndpointConnections)}"
```

**所要時間**: 約10分

**詳細**: [Step 02 README](../bicep/step02-storage/README.md)

### Step 03: Microsoft Foundryのデプロイ

**学習内容**: Microsoft Foundry resource(AIServices)、Project、モデルデプロイメント、Private Endpoint

```powershell
cd ../step03-microsoft-foundry

# パラメータファイルの確認・編集
notepad parameters.bicepparam

# Azure ML拡張機能のインストール（初回のみ）
az extension add --name ml

# デプロイ（このステップは時間がかかります）
az deployment group create `
  --resource-group $RESOURCE_GROUP `
  --template-file main.bicep `
  --parameters parameters.bicepparam `
  --parameters vnetName="vnet-internal-rag-$ENV_NAME"

# Microsoft Foundry resource（AIServices）の確認
az cognitiveservices account show `
  --resource-group $RESOURCE_GROUP `
  --name "ai-internal-rag-$ENV_NAME" `
  --query "{name:name, endpoint:properties.endpoint, customDomain:properties.customSubDomainName, publicNetworkAccess:properties.publicNetworkAccess}"

# Microsoft Foundry Projectの確認
az cognitiveservices account project show `
  --resource-group $RESOURCE_GROUP `
  --name "ai-internal-rag-$ENV_NAME" `
  --project-name "aiproj-internal-rag-$ENV_NAME"

# カスタムドメインの確認（Private Endpoint利用に必須）
# カスタムドメインが設定されていることで、Private DNS Zoneと連携してVPN経由でのアクセスが可能になります

# デプロイ済みモデルの確認
az cognitiveservices account deployment list `
  --resource-group $RESOURCE_GROUP `
  --name "ai-internal-rag-$ENV_NAME" `
  --query "[].{Name:name, Model:properties.model.name, Version:properties.model.version}" `
  --output table
```

**所要時間**: 約20-30分

**注意**: 
- Azure OpenAIのモデルデプロイメントには数分かかる場合があります。
- Azure OpenAIにはカスタムドメイン（`customSubDomainName`）が自動設定されます。これはPrivate Endpoint経由でのアクセスに必須です。

**期待される出力例（モデル一覧）**:
```
Name                      Model                      Version
------------------------  -------------------------  ----------
gpt-4o-mini               gpt-4o-mini                2024-07-18
text-embedding-ada-002    text-embedding-ada-002     2
```

**詳細**: [Step 03 README](../bicep/step03-microsoft-foundry/README.md)

### Step 04: AI Searchのデプロイ

**学習内容**: AI Search、Private Endpoint、検索インデックス設定

```powershell
cd ../step04-search

# パラメータファイルの確認・編集
notepad parameters.bicepparam

# デプロイ
az deployment group create `
  --resource-group $RESOURCE_GROUP `
  --template-file main.bicep `
  --parameters parameters.bicepparam `
  --parameters vnetName="vnet-internal-rag-$ENV_NAME"

# デプロイ結果の確認
az search service show `
  --resource-group $RESOURCE_GROUP `
  --name "srch-internal-rag-$ENV_NAME" `
  --query "{name:name, publicNetworkAccess:publicNetworkAccess, privateEndpointConnections:length(privateEndpointConnections)}"
```

**所要時間**: 約10分

**詳細**: [Step 04 README](../bicep/step04-search/README.md)

### Step 05: コンピュートのデプロイ

**学習内容**: App Service、vNet統合、マネージドID

```powershell
cd ../step05-compute

# パラメータファイルの確認・編集
notepad parameters.bicepparam

# デプロイ
az deployment group create `
  --resource-group $RESOURCE_GROUP `
  --template-file main.bicep `
  --parameters parameters.bicepparam `
  --parameters vnetName="vnet-internal-rag-$ENV_NAME"

# デプロイ結果の確認 - App Service
az webapp show `
  --resource-group $RESOURCE_GROUP `
  --name "app-internal-rag-$ENV_NAME" `
  --query "{name:name, state:state, vnetIntegration:virtualNetworkSubnetId}"

# デプロイ結果の確認 - Function App
az functionapp show `
  --resource-group $RESOURCE_GROUP `
  --name "func-internal-rag-$ENV_NAME" `
  --query "{name:name, state:state, vnetIntegration:virtualNetworkSubnetId}"

# Storage Accountの接続確認（Function App用）
az functionapp config appsettings list `
  --resource-group $RESOURCE_GROUP `
  --name "func-internal-rag-$ENV_NAME" `
  --query "[?name=='AzureWebJobsStorage__accountName' || name=='WEBSITE_CONTENTOVERVNET'].{Name:name, Value:value}" `
  --output table
```

**所要時間**: 約10-15分

**注意**:
- Function App は App Service Plan (B1) を App Service と共有しています
- **App Service と Function App はパブリックアクセスが無効化**されています
- **Private Endpoint 経由でのみアクセス可能**です（VPN 接続が必要）
- App Service は Node.js 20 LTS、Function App は Python 3.11 を使用します
- App Service は **Oryx ビルドが無効化**されているため、ビルド済みアプリをデプロイしてください

**詳細**: [Step 05 README](../bicep/step05-compute/README.md)

### Step 06: Key Vaultのデプロイ

**学習内容**: Key Vault、Private Endpoint、シークレット管理、アクセスポリシー

```powershell
cd ../step06-keyvault

# パラメータファイルの確認・編集
# adminObjectId（自分のAzure ADオブジェクトID）を設定
notepad parameters.bicepparam

# 自分のオブジェクトIDを取得
$MY_OBJECT_ID = az ad signed-in-user show --query id -o tsv
Write-Host "Your Object ID: $MY_OBJECT_ID"

# デプロイ（GitHub PATは後で手動で設定する場合）
az deployment group create `
  --resource-group $RESOURCE_GROUP `
  --template-file main.bicep `
  --parameters parameters.bicepparam `
  --parameters vnetName="vnet-internal-rag-$ENV_NAME" `
  --parameters adminObjectId=$MY_OBJECT_ID

# または、GitHub PATを含めてデプロイ（推奨）
$GITHUB_PAT = Read-Host "Enter your GitHub Personal Access Token" -AsSecureString
$GITHUB_PAT_TEXT = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto([System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($GITHUB_PAT))

az deployment group create `
  --resource-group $RESOURCE_GROUP `
  --template-file main.bicep `
  --parameters parameters.bicepparam `
  --parameters vnetName="vnet-internal-rag-$ENV_NAME" `
  --parameters adminObjectId=$MY_OBJECT_ID `
  --parameters githubPat=$GITHUB_PAT_TEXT

# デプロイ結果の確認
az keyvault show `
  --resource-group $RESOURCE_GROUP `
  --name "kv-internal-rag-$ENV_NAME" `
  --query "{name:name, publicNetworkAccess:properties.publicNetworkAccess, privateEndpointConnections:length(properties.privateEndpointConnections)}"

# シークレットの確認（VPN接続後に実行）
az keyvault secret list `
  --vault-name "kv-internal-rag-$ENV_NAME" `
  --query "[].name" `
  --output table
```

**所要時間**: 約10-15分

**注意**:
- `adminObjectId`は必須パラメータです。自分のAzure ADユーザーのオブジェクトIDを指定してください
- GitHub PATをデプロイ時に指定すると、Key Vaultに自動的にシークレットが格納されます
- VPN接続なしではKey Vaultにアクセスできません（Private Endpoint経由のみ）

**詳細**: [Step 06 README](../bicep/step06-keyvault/README.md)

### Step 07: Self-hosted Runnerのデプロイ

**学習内容**: VM、Self-hosted Runner、Cloud-init、Managed Identity、NAT Gateway

```powershell
cd ../step07-runner

# パラメータファイルの確認・編集
# sshPublicKey、targetGithubRepositoryを設定
notepad parameters.bicepparam

# SSH公開鍵の生成（未作成の場合）
ssh-keygen -t rsa -b 4096 -f "$env:USERPROFILE\.ssh\id_rsa_azure_runner"
$SSH_PUBLIC_KEY = Get-Content "$env:USERPROFILE\.ssh\id_rsa_azure_runner.pub"
Write-Host "SSH Public Key: $SSH_PUBLIC_KEY"

# デプロイ
az deployment group create `
  --resource-group $RESOURCE_GROUP `
  --template-file main.bicep `
  --parameters parameters.bicepparam `
  --parameters vnetName="vnet-internal-rag-$ENV_NAME" `
  --parameters natGatewayName="natgw-$ENV_NAME" `
  --parameters keyVaultName="kv-internal-rag-$ENV_NAME" `
  --parameters sshPublicKey="$SSH_PUBLIC_KEY" `
  --parameters targetGithubRepository="<your-github-org>/<your-repo>"

# デプロイ結果の確認
az vm show `
  --resource-group $RESOURCE_GROUP `
  --name "vm-runner-$ENV_NAME" `
  --query "{name:name, provisioningState:provisioningState, vmSize:hardwareProfile.vmSize}"

# Runner登録の確認（cloud-initログ）
$RUNNER_PRIVATE_IP = az vm show `
  --resource-group $RESOURCE_GROUP `
  --name "vm-runner-$ENV_NAME" `
  --show-details `
  --query "privateIps" `
  --output tsv

Write-Host "Runner VM Private IP: $RUNNER_PRIVATE_IP"
Write-Host "To check runner installation log (requires VPN):"
Write-Host "ssh -i $env:USERPROFILE\.ssh\id_rsa_azure_runner azureuser@$RUNNER_PRIVATE_IP 'sudo cat /var/log/runner-install.log'"
```

**所要時間**: 約10-15分

**注意**:
- SSH公開鍵とGitHubリポジトリ名（`owner/repo`形式）が必須です
- Key VaultにGitHub PATが格納されている場合、Runnerは自動的にGitHubに登録されます
- VMへのSSH接続はVPN経由でのみ可能です（プライベートIPのみ）
- NAT Gatewayにより、VMは固定Public IP経由でインターネットにアクセスします

**Runner登録の確認**:
1. GitHubリポジトリの「Settings」→「Actions」→「Runners」を開く
2. Self-hosted Runnerが「Idle」または「Active」状態で表示されることを確認

**詳細**: [Step 07 README](../bicep/step07-runner/README.md)

### デプロイ完了の確認

```powershell
# すべてのリソースを確認
az resource list `
  --resource-group $RESOURCE_GROUP `
  --output table

# Private Endpointの接続状態確認
az network private-endpoint list `
  --resource-group $RESOURCE_GROUP `
  --query "[].{Name:name, State:privateLinkServiceConnections[0].privateLinkServiceConnectionState.status}" `
  --output table
```

## 統合デプロイ

すべてのリソースを一括デプロイする場合:

```powershell
cd bicep/complete

# パラメータファイルの確認・編集
notepad parameters.bicepparam

# 統合デプロイ実行
az deployment group create `
  --resource-group $RESOURCE_GROUP `
  --template-file main.bicep `
  --parameters parameters.bicepparam
```

**所要時間**: 約30-45分

**詳細**: [Complete README](../bicep/complete/README.md)

### 統合デプロイ後の確認

```powershell
# 最新のデプロイ名を取得
$DEPLOYMENT_NAME = az deployment group list `
  --resource-group $RESOURCE_GROUP `
  --query "[0].name" `
  --output tsv

# デプロイ結果の出力値を確認
az deployment group show `
  --resource-group $RESOURCE_GROUP `
  --name $DEPLOYMENT_NAME `
  --query "properties.outputs" `
  --output json

# Azure OpenAI Serviceとモデルの確認
$OPENAI_NAME = az cognitiveservices account list `
  --resource-group $RESOURCE_GROUP `
  --query "[?kind=='OpenAI'].name" `
  --output tsv

az cognitiveservices account deployment list `
  --resource-group $RESOURCE_GROUP `
  --name $OPENAI_NAME `
  --query "[].{Name:name, Model:properties.model.name, Version:properties.model.version, Capacity:sku.capacity}" `
  --output table

# すべてのリソースを確認
az resource list `
  --resource-group $RESOURCE_GROUP `
  --output table

# Key Vaultの確認
az keyvault list `
  --resource-group $RESOURCE_GROUP `
  --query "[].{Name:name, Location:location}" `
  --output table

# Runner VMの確認
az vm list `
  --resource-group $RESOURCE_GROUP `
  --query "[].{Name:name, ProvisioningState:provisioningState, Location:location}" `
  --output table

# Runner登録状態の確認（GitHubリポジトリで確認）
Write-Host "GitHub リポジトリの Settings → Actions → Runners で Self-hosted Runner を確認してください"
```

## トラブルシューティング

### デプロイエラーが発生した場合

1. **エラーメッセージの確認**
```powershell
# 最新のデプロイ名を取得
$DEPLOYMENT_NAME = az deployment group list `
  --resource-group $RESOURCE_GROUP `
  --query "[0].name" `
  --output tsv

az deployment group show `
  --resource-group $RESOURCE_GROUP `
  --name $DEPLOYMENT_NAME `
  --query "properties.error"
```

2. **デプロイログの確認**
```powershell
az deployment operation group list `
  --resource-group $RESOURCE_GROUP `
  --name $DEPLOYMENT_NAME `
  --query "[?properties.provisioningState=='Failed'].{Operation:properties.targetResource.resourceType, Error:properties.statusMessage}" `
  --output table
```

3. **リソースプロバイダーの登録確認**
```powershell
az provider list --query "[?registrationState=='NotRegistered']" --output table
```

### よくあるエラー

#### クォータ不足
```
Error: Quota exceeded for resource type
```
**対処法**: Azureサポートにクォータ増加をリクエスト

#### Private Endpoint接続失敗
```
Error: Private endpoint connection failed
```
**対処法**: 
- サブネットのPrivate Endpoint Network Policyが無効化されているか確認
- NSGルールを確認

#### Function App の Storage Account 接続エラー
```
Error: Creation of storage file share failed with: 'The remote server returned an error: (403) Forbidden.'
```
**対処法**:
- Storage Account に File サービス用の Private Endpoint が作成されているか確認
- Function App の VNet Integration が正しく設定されているか確認
- `WEBSITE_CONTENTOVERVNET` 環境変数が `1` に設定されているか確認
```powershell
# Private Endpoint の確認
az network private-endpoint list `
  --resource-group $RESOURCE_GROUP `
  --query "[?contains(name, 'storage')].{Name:name, SubResource:privateLinkServiceConnections[0].groupIds[0]}" `
  --output table

# Function App の設定確認
az functionapp config appsettings list `
  --resource-group $RESOURCE_GROUP `
  --name "func-internal-rag-$ENV_NAME" `
  --query "[?name=='WEBSITE_CONTENTOVERVNET'].{Name:name, Value:value}" `
  --output table
```

#### リソース名の重複
```
Error: Resource name already exists
```
**対処法**: パラメータファイルで一意な名前を指定

## 閉域環境へのアクセス設定

**重要**: このプロジェクトで構築したリソースは**完全閉域構成**です。以下のいずれかの方法でVNet内からアクセスする必要があります：

### オプション1: 企業ネットワークからの接続（推奨）

「社内ネットワークから会社のルールに沿って接続している」など、すでに作成した閉域環境との接続方法が確立できている場合、以下のVPN接続などは不要です。

### オプション2: Point-to-Site VPN接続のセットアップ

このプロジェクトで構築する環境は**完全閉域構成**のため、以下のリソースに外部から直接アクセスできません:

- **Storage Account**: ドキュメントのアップロード、管理
- **Azure OpenAI**: gpt-4o-miniやEmbeddingモデルへのアクセス
- **Microsoft Foundry**: モデルのデプロイ、設定
- **AI Search**: インデックスの作成、検索設定  
- **App Service**: アプリケーションの設定、ログ確認
- **Key Vault**: シークレットの追加、更新、確認
- **Runner VM**: SSH接続、ログ確認

これらのリソースを管理するには、**Point-to-Site VPN接続**を設定して、VNet内からアクセスする必要があります。

**📖 詳細手順**: [VPN接続セットアップガイド](vpn-setup-guide.md)

VPN接続の設定には約1時間かかりますが、一度設定すれば開発PCから直接すべてのリソースにアクセスできるようになります。

### VPN接続の代替方法

VPN設定が難しい場合は、**Azure Bastion + 踏み台VM** を使用する方法もあります。詳細は [VPN接続セットアップガイド](vpn-setup-guide.md)を参照してください。

## デプロイ後の検証

### 1. ネットワーク接続の確認
```powershell
# Private DNS レコードの確認
az network private-dns record-set a list `
  --resource-group $RESOURCE_GROUP `
  --zone-name privatelink.blob.core.windows.net `
  --output table
```

### 2. マネージドIDの確認
```powershell
# App ServiceのマネージドID取得
$APP_PRINCIPAL_ID = az webapp identity show `
  --resource-group $RESOURCE_GROUP `
  --name "app-internal-rag-$ENV_NAME" `
  --query principalId `
  --output tsv

# Function AppのマネージドID取得
$FUNC_PRINCIPAL_ID = az functionapp identity show `
  --resource-group $RESOURCE_GROUP `
  --name "func-internal-rag-$ENV_NAME" `
  --query principalId `
  --output tsv

Write-Host "App Service Principal ID: $APP_PRINCIPAL_ID"
Write-Host "Function App Principal ID: $FUNC_PRINCIPAL_ID"
```

### 3. Private Endpoint接続の確認
```powershell
# すべてのPrivate Endpoint接続状態
az network private-endpoint list `
  --resource-group $RESOURCE_GROUP `
  --query "[].{Name:name, ConnectionState:privateLinkServiceConnections[0].privateLinkServiceConnectionState.status}" `
  --output table
```

## リソースのクリーンアップ

学習が終了したら、リソースを削除してコストを節約しましょう。

```powershell
# リソースグループごと削除
az group delete --name $RESOURCE_GROUP --yes --no-wait
```

## デプロイ後の必要な作業

### 1. VPN接続のセットアップ（閉域環境へのアクセスに必要）

閉域環境で構築されたリソースにアクセスするため、VPN接続が必要です。

**詳細手順**: [VPN接続セットアップガイド](vpn-setup-guide.md)

### 2. マネージドIDへのアクセス権限の付与

App Service と Function App のマネージドIDに、各Azureサービスへのアクセス権限を付与します。

#### 前提: リソースIDとプリンシパルIDの取得

```powershell
# 環境変数の設定
$RESOURCE_GROUP = "rg-internal-rag-dev"
$ENV_NAME = "dev"

# App Service のマネージドID
$APP_PRINCIPAL_ID = az webapp identity show `
  --resource-group $RESOURCE_GROUP `
  --name "app-internal-rag-$ENV_NAME" `
  --query principalId `
  --output tsv

# Function App のマネージドID
$FUNC_PRINCIPAL_ID = az functionapp identity show `
  --resource-group $RESOURCE_GROUP `
  --name "func-internal-rag-$ENV_NAME" `
  --query principalId `
  --output tsv

# Storage Account のリソースID
$STORAGE_ID = az storage account show `
  --resource-group $RESOURCE_GROUP `
  --name "stinternalrag$ENV_NAME" `
  --query id `
  --output tsv

# Microsoft Foundry resource（AIServices / OpenAI互換） のリソースID
$OPENAI_ID = az cognitiveservices account show `
  --resource-group $RESOURCE_GROUP `
  --name "ai-internal-rag-$ENV_NAME" `
  --query id `
  --output tsv

# AI Search のリソースID
$SEARCH_ID = az search service show `
  --resource-group $RESOURCE_GROUP `
  --name "srch-internal-rag-$ENV_NAME" `
  --query id `
  --output tsv

Write-Host "App Service Principal ID: $APP_PRINCIPAL_ID"
Write-Host "Function App Principal ID: $FUNC_PRINCIPAL_ID"
```

#### Function App に権限を付与

```powershell
# Storage Account - Storage Blob Data Contributor
az role assignment create `
  --role "Storage Blob Data Contributor" `
  --assignee $FUNC_PRINCIPAL_ID `
  --scope $STORAGE_ID

# Azure OpenAI - Cognitive Services OpenAI User
az role assignment create `
  --role "Cognitive Services OpenAI User" `
  --assignee $FUNC_PRINCIPAL_ID `
  --scope $OPENAI_ID

# AI Search - Search Index Data Contributor
az role assignment create `
  --role "Search Index Data Contributor" `
  --assignee $FUNC_PRINCIPAL_ID `
  --scope $SEARCH_ID

# AI Search - Search Service Contributor
az role assignment create `
  --role "Search Service Contributor" `
  --assignee $FUNC_PRINCIPAL_ID `
  --scope $SEARCH_ID

Write-Host "✓ Function App に権限を付与しました"
```

#### App Service に権限を付与（必要に応じて）

App Service から直接Azureリソースにアクセスする場合のみ実行してください。

```powershell
# Storage Account - Storage Blob Data Reader
az role assignment create `
  --role "Storage Blob Data Reader" `
  --assignee $APP_PRINCIPAL_ID `
  --scope $STORAGE_ID

Write-Host "✓ App Service に権限を付与しました"
```

#### 権限付与の確認

```powershell
# Function App のロール割り当て確認
az role assignment list `
  --assignee $FUNC_PRINCIPAL_ID `
  --query "[].{Role:roleDefinitionName, Scope:scope}" `
  --output table
```

### 3. AI Search インデックスの作成

VPN接続後、AI Searchのインデックスを作成します。

```powershell
# AI Search の管理キーを取得（VPN接続後に実行）
$SEARCH_ADMIN_KEY = az search admin-key show `
  --resource-group $RESOURCE_GROUP `
  --service-name "srch-internal-rag-$ENV_NAME" `
  --query primaryKey `
  --output tsv

# インデックス作成スクリプトを実行（アプリケーション側で用意）
# 例: python create_index.py
```

### 4. アプリケーションコードのデプロイ

#### App Service (フロントエンド)

```powershell
# アプリケーションディレクトリに移動（例）
cd path/to/frontend

# App Service にデプロイ (Node.js)
az webapp up `
  --resource-group $RESOURCE_GROUP `
  --name "app-internal-rag-$ENV_NAME" `
  --runtime "NODE:20-lts"

# または ZIP デプロイ（ビルド済みの場合）
az webapp deploy `
  --resource-group $RESOURCE_GROUP `
  --name "app-internal-rag-$ENV_NAME" `
  --src-path ./dist.zip `
  --type zip
```

#### Function App (バックエンドAPI)

```powershell
# Function App ディレクトリに移動（例）
cd path/to/backend

# Function App にデプロイ
func azure functionapp publish "func-internal-rag-$ENV_NAME"
```

### 5. RAGシステムのテスト

デプロイが完了したら、RAGシステムの動作を確認します。

```powershell
# App Service の URL を取得
$APP_URL = az webapp show `
  --resource-group $RESOURCE_GROUP `
  --name "app-internal-rag-$ENV_NAME" `
  --query defaultHostName `
  --output tsv

Write-Host "App Service URL: https://$APP_URL"

# ブラウザでアクセス
Start-Process "https://$APP_URL"
```

## 次のステップ

1. アプリケーションの動作確認
2. ログとメトリクスの監視設定
3. 本番環境へのデプロイ準備
4. セキュリティレビュー

## サポート

問題が発生した場合:

1. [Issues](https://github.com/matakaha/internal_rag_step_by_step/issues)で既存の問題を検索
2. 新しいIssueを作成
3. [Microsoft Learn](https://learn.microsoft.com/azure/)で関連ドキュメントを確認
