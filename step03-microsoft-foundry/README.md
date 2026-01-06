# Step 03: Microsoft Foundryの構築

このステップでは、Microsoft Foundry を使用したAI開発環境を構築します。

## 学習目標

- Microsoft Foundry resource（Azure portal上では "AIServices" と表示）の作成
- Microsoft Foundry Project（Foundry resource配下の Project）の作成
- モデルデプロイメント（gpt-4o-mini / Embeddings）
- Private Endpointの設定
- Application Insightsの統合

## 作成されるリソース

| リソース | 種類 | 目的 |
|---------|------|------|
| Microsoft Foundry resource | `Microsoft.CognitiveServices/accounts` (kind=`AIServices`) | Foundry の基盤リソース（Projects とモデルデプロイを保持） |
| Microsoft Foundry Project | `Microsoft.CognitiveServices/accounts/projects` | 具体的なプロジェクト |
| GPT-4o-mini Deployment | `Microsoft.CognitiveServices/accounts/deployments` | gpt-4o-miniモデルのデプロイメント |
| Embedding Deployment | `Microsoft.CognitiveServices/accounts/deployments` | text-embedding-ada-002モデルのデプロイメント |
| Application Insights | `Microsoft.Insights/components` | 監視・ログ |
| Private Endpoint (Foundry resource用) | `Microsoft.Network/privateEndpoints` | Foundry resource（モデルAPI）への閉域接続 |

## デプロイ手順

### 1. パラメータファイルの編集

`parameters.bicepparam` を環境に合わせて編集します。

### 2. デプロイの実行

```powershell
# 環境変数の設定（Step 01で設定済みの場合はスキップ）
$RESOURCE_GROUP = "rg-internal-rag-dev"
$ENV_NAME = "dev"

# Step 01, 02のデプロイが完了していることを確認

# デプロイ (時間がかかります: 約20-30分)
az deployment group create `
  --resource-group $RESOURCE_GROUP `
  --template-file main.bicep `
  --parameters parameters.bicepparam `
   --parameters vnetName="vnet-internal-rag-$ENV_NAME"
```

### 3. デプロイ結果の確認

#### リソースの確認

```powershell
# Microsoft Foundry resource（AIServices）の確認
az cognitiveservices account show `
  --resource-group $RESOURCE_GROUP `
   --name "ai-internal-rag-$ENV_NAME" `
  --query "{name:name, kind:kind, endpoint:properties.endpoint, publicNetworkAccess:properties.publicNetworkAccess}"

# Microsoft Foundry Projectの確認
# 推奨: az resource show を使用
az resource show `
  --resource-group $RESOURCE_GROUP `
  --resource-type "Microsoft.CognitiveServices/accounts/projects" `
  --name "ai-internal-rag-$ENV_NAME/aiproj-internal-rag-$ENV_NAME" `
  --query "{name:name, kind:kind, location:location, provisioningState:properties.provisioningState}"

# 注意: `az cognitiveservices account project show` は環境によっては未サポートの場合があります

# デプロイ済みモデルの確認
az cognitiveservices account deployment list `
  --resource-group $RESOURCE_GROUP `
   --name "ai-internal-rag-$ENV_NAME" `
  --query "[].{Name:name, Model:properties.model.name, Version:properties.model.version, Capacity:sku.capacity}" `
  --output table

# Private Endpointの確認
az network private-endpoint list `
  --resource-group $RESOURCE_GROUP `
   --query "[?contains(name, 'foundry') || contains(name, 'ai')].{Name:name, State:privateLinkServiceConnections[0].privateLinkServiceConnectionState.status}" `
  --output table
```

**期待される出力例（モデル一覧）**:
```
Name                      Model                      Version     Capacity
------------------------  -------------------------  ----------  ----------
gpt-4o-mini               gpt-4o-mini                2024-07-18  10
text-embedding-ada-002    text-embedding-ada-002     2           10
```

## ポイント

### Microsoft Foundry Project
- 具体的なアプリケーション開発
- モデルのトレーニングとデプロイ
- プロンプトフローの開発

### Microsoft Foundry resource (AIServices)
- **gpt-4o-miniモデル**: テキスト生成、質問応答、要約などに使用（コスト効率に優れた軽量モデル）
- **Embeddingモデル**: テキストのベクトル化、セマンティック検索に使用
- **デプロイメント**: モデルごとに個別にデプロイし、スループット（capacity）を設定
- **閉域接続**: Private Endpoint経由でのみアクセス可能
- **カスタムドメイン**: `customSubDomainName`設定がPrivate Endpoint利用に必須（Bicepで自動設定）

### モデルデプロイメントの詳細

このテンプレートでは以下のモデルが自動デプロイされます:

| モデル | デプロイメント名 | バージョン | 用途 |
|--------|-----------------|-----------|------|
| gpt-4o-mini | gpt-4o-mini | 2024-07-18 | テキスト生成、RAG応答生成 |
| text-embedding-ada-002 | text-embedding-ada-002 | 2 | ドキュメントのベクトル化 |

**注意**: モデルの利用可能性はリージョンによって異なります。`japaneast`では上記モデルが利用可能です（**2024年11月時点**）。最新情報は[Azure OpenAIモデルのリージョン別利用可能性](https://learn.microsoft.com/azure/ai-services/openai/concepts/models)で確認してください。

### セキュリティ
- パブリックネットワークアクセス無効化
- Private Endpoint経由の接続 (HubとAzure OpenAI)
- マネージドIDの使用
- Azure OpenAIにカスタムドメイン設定（Private Endpoint利用の必須要件）

## トラブルシューティング

### モデルデプロイメントが失敗する

**エラー例:**
```
The specified model 'gpt-4o-mini' version '2024-07-18' is not available in region 'japaneast'
```

**原因:**
- 指定したモデルが選択したリージョンで利用できない
- モデルのバージョンが古い、または廃止された

**対処方法:**

1. **利用可能なモデルを確認:**
   ```powershell
   az cognitiveservices model list `
     --location japaneast `
     --query "[?kind=='OpenAI'].{Name:model.name, Version:model.version}" `
     --output table
   ```

2. **パラメータファイルを更新:**
   - `parameters.bicepparam`でモデル名とバージョンを修正
   - 利用可能な最新バージョンに変更

3. **代替モデルを使用:**
   - gpt-4o-miniが利用できない場合は `gpt-35-turbo` を使用
   - Embeddingは `text-embedding-3-small` などの新しいモデルも検討

### クォータ不足エラー

**エラー例:**
```
Deployment quota exceeded for model 'gpt-4o-mini'
```

**対処方法:**

1. **現在のクォータを確認:**
   ```powershell
   az cognitiveservices usage list `
     --resource-group $RESOURCE_GROUP `
       --name "ai-internal-rag-$ENV_NAME" `
     --location japaneast
   ```

2. **クォータ増加をリクエスト:**
   - Azure Portal → Azure OpenAI Service → Quotas
   - クォータ増加申請を提出

3. **デプロイメントのcapacityを削減:**
   - `parameters.bicepparam`でcapacityを小さくする（例: 10 → 1）

## 次のステップ

- [Step 04: AI Searchの構築](../step04-search/README.md)

## 追加トラブルシューティング

### Soft-delete された Azure OpenAI を復元する方法（`openAiRestore` フラグ）

既にソフト削除された Cognitive Services（Azure OpenAI）アカウントが存在する場合、通常のデプロイは失敗します。このテンプレートには復元オプションがあり、デプロイ時に `openAiRestore=true` を指定することで復元を試みます。

検証と実デプロイの例:

```powershell
# 検証（復元フラグを含む）
az deployment group validate \
   --resource-group $RESOURCE_GROUP \
   --template-file main.bicep \
   --parameters parameters.bicepparam \
   --parameters openAiRestore=true

# 実デプロイ（復元を有効にして実行）
az deployment group create \
   --resource-group $RESOURCE_GROUP \
   --template-file main.bicep \
   --parameters parameters.bicepparam \
   --parameters openAiRestore=true
```

注意: 復元ができない場合は、既存のソフト削除リソースを purge（完全削除）してから再デプロイする必要があります。purge は取り消し不可です。

```powershell
# 例: Cognitive Services の purge（注意: 取り消し不可）
az cognitiveservices account purge --name <name> --location <location> --yes
```

復元を試みるか purge を選択するかは、既存リソースを残したいかによって判断してください。

### Azure CLI の拡張読み込みで PermissionError が発生する場合

一部環境では Azure CLI が拡張の読み込み中に Windows の `PermissionError`（アクセス拒否）を出すことがあります。これは拡張のローカルキャッシュディレクトリのパーミッション不整合が原因です。以下の手順で対処してください。

対処手順:

```powershell
# 1) CLI を再起動して再試行
exit
# PowerShell を再起動して az コマンドを実行

# 2) 問題の拡張を一旦削除して再インストール
az extension remove --name dns-resolver
az extension add --name dns-resolver

# 3) 拡張フォルダのパーミッションを手動で修正（管理者で実行）
icacls "$env:USERPROFILE\.azure\cliextensions\dns-resolver" /grant "$env:USERNAME`:(OI)(CI)F" /T

# 4) それでも解決しない場合は拡張キャッシュ全体を削除して再インストール
Remove-Item -Recurse -Force "$env:USERPROFILE\.azure\cliextensions"
az extension add --name dns-resolver
```

注: 管理者操作を行う前に、組織の運用ポリシーに従ってください。
