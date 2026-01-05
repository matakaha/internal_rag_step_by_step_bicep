# 実装概要

このリポジトリには、Azure上でRAG (Retrieval-Augmented Generation) を実施するための完全閉域環境を構築するための全てのリソースが含まれています。

## 📁 ファイル構成

```
internal_rag_step_by_step_bicep/
├── .github/
│   └── workflows/
│       └── deploy.yml              # GitHub Actions ワークフロー (OIDC認証)
├── bicep/
│   ├── complete/
│   │   ├── main.bicep              # 一括デプロイ用メインテンプレート
│   │   ├── parameters.json         # パラメータファイル
│   │   └── README.md               # 一括デプロイガイド
│   ├── modules/                    # 共通モジュール用 (将来の拡張用)
│   └── steps/
│       ├── step1-network.bicep     # ネットワーク (VNet, NAT, Subnets)
│       ├── step2-storage.bicep     # ストレージアカウント + PE
│       ├── step3-foundry.bicep     # Azure OpenAI + PE
│       ├── step4-search.bicep      # AI Search + Shared Private Link
│       ├── step5-compute.bicep     # Container Apps
│       └── step6-runner.bicep      # GitHub Actions VM Runner
├── docs/
│   ├── prerequisites.md            # 前提条件
│   ├── step-by-step.md             # ステップバイステップガイド
│   ├── private-indexing.md         # プライベートインデックス構成
│   └── github-oidc.md              # GitHub OIDC統合
├── .gitignore                      # Git除外設定
├── LICENSE                         # MITライセンス
└── README.md                       # メインドキュメント
```

## 🎯 実装内容

### 1. インフラストラクチャ

#### Step 1: ネットワーク
- **VNet**: 10.0.0.0/16
- **Default Subnet**: 10.0.0.0/24 (Compute resources用)
- **PE Subnet**: 10.0.1.0/24 (Private Endpoints用)
- **NAT Gateway**: 最小限のoutbound通信制御
- **NSG**: セキュリティルール設定

#### Step 2: ストレージ
- **Storage Account**: Standard_LRS, Hot tier
- **Blob Container**: documents (RAGドキュメント保存)
- **Private Endpoint**: Blob用
- **Private DNS Zone**: privatelink.blob.core.windows.net
- **アクセス制御**: publicNetworkAccess = Disabled

#### Step 3: Azure AI Foundry (OpenAI)
- **モデル1**: gpt-4o (2024-08-06)
- **モデル2**: text-embedding-ada-002
- **Private Endpoint**: account用
- **Private DNS Zone**: privatelink.openai.azure.com
- **アクセス制御**: publicNetworkAccess = Disabled

#### Step 4: Azure AI Search
- **SKU**: Standard
- **Shared Private Link**: Storage Account (indexing用)
- **Shared Private Link**: OpenAI (vectorization用)
- **Private Endpoint**: searchService用
- **Private DNS Zone**: privatelink.search.windows.net
- **Managed Identity**: Storage Blob Data Reader権限付与

#### Step 5: Container Apps
- **Environment**: VNet統合 (internal)
- **Log Analytics**: 監視用
- **Managed Identity**: System-Assigned
- **RBAC**: OpenAI User, Search Reader, Storage Reader
- **環境変数**: OpenAI, Search, Storageエンドポイント

#### Step 6: VM Runner
- **OS**: Ubuntu 22.04 LTS
- **Size**: Standard_D2s_v3
- **GitHub Runner**: 自動インストール (手動設定必要)
- **Managed Identity**: System-Assigned
- **インストール済み**: Docker, Azure CLI

### 2. ドキュメント

#### prerequisites.md
必要なツール、権限、リソースクォータ、コスト見積もりを記載。

#### step-by-step.md
各ステップの詳細なデプロイ手順：
- Azure CLIコマンド
- 確認方法
- テスト手順
- トラブルシューティング

#### private-indexing.md
AI Searchのインデックス作成方法：
- Shared Private Link設定
- データソース作成
- インデックス作成
- スキルセット (ベクトル化)
- インデクサー実行
- 検索テスト

#### github-oidc.md
GitHub ActionsとAzureの統合：
- Managed Identity / Service Principal作成
- Federated Credential設定
- RBAC設定
- GitHub Secrets設定
- Workflow例
- 環境別設定

### 3. CI/CD

#### GitHub Actions Workflow
- **トリガー**: push to main, workflow_dispatch
- **認証**: OIDC (シークレット不要)
- **デプロイ**: Bicepテンプレート
- **環境**: dev/stg/prod切り替え可能

## 🔒 セキュリティ機能

### ネットワークセキュリティ
- ✅ 完全閉域 (NAT Gateway経由のみoutbound)
- ✅ 全てのサービスでPrivate Endpoint使用
- ✅ Public Networkアクセス無効化
- ✅ NSGでトラフィック制御

### 認証・認可
- ✅ Managed Identity使用 (Key Vault不要)
- ✅ RBACで最小権限原則
- ✅ GitHub OIDC認証 (Client Secret不要)

### データ保護
- ✅ TLS 1.2以上強制
- ✅ Blob暗号化 (at rest)
- ✅ Private DNS Zoneで名前解決
- ✅ 削除保護 (7日間保持)

## 🚀 デプロイ方法

### オプション1: 一括デプロイ (推奨)

```bash
cd bicep/complete
az deployment sub create \
  --location japaneast \
  --template-file main.bicep \
  --parameters parameters.json
```

**所要時間**: 約15-20分

### オプション2: ステップバイステップ

```bash
cd bicep/steps

# Step 1-6を順番に実行
az deployment group create \
  --resource-group rg-rag-closed-dev \
  --template-file step1-network.bicep \
  --parameters ...
```

詳細は `docs/step-by-step.md` を参照。

## 📊 リソース一覧

デプロイ完了後に作成されるリソース：

| リソース | 名前例 | 用途 |
|---------|-------|------|
| Resource Group | rg-rag-closed-dev | 全リソース格納 |
| VNet | ragclosed-dev-vnet | 閉域ネットワーク |
| NAT Gateway | ragclosed-dev-nat | Outbound制御 |
| Public IP | ragclosed-dev-natpip | NAT用 |
| NSG | ragclosed-dev-nsg | セキュリティ制御 |
| Storage Account | ragcloseddevst | ドキュメント保存 |
| OpenAI Account | ragclosed-dev-openai | LLM/Embedding |
| Search Service | ragclosed-dev-search | ベクトル検索 |
| Container App Env | ragclosed-dev-caenv | アプリ環境 |
| Container App | ragclosed-dev-app | RAGアプリ |
| Log Analytics | ragclosed-dev-logs | 監視 |
| VM | ragclosed-dev-runner | GitHub Actions |
| Private Endpoints | 各サービス×1 | プライベート接続 |
| Private DNS Zones | 3つ | 名前解決 |

**合計**: 約15-20リソース

## 💰 コスト見積もり

| リソース | 月額 (JPY) |
|---------|-----------|
| NAT Gateway | 4,000-6,000 |
| Storage (LRS) | 500-2,000 |
| OpenAI (GPT-4o) | 使用量依存 |
| AI Search (Standard) | 28,000-35,000 |
| Container Apps | 3,000-10,000 |
| VM (D2s_v3) | 10,000-12,000 |
| Log Analytics | 1,000-3,000 |
| **合計** | **46,500-68,000** |

※実際のコストは使用量により変動

## 🛠️ 開発後タスク

デプロイ完了後、以下を実施してください：

### 必須タスク

1. **Shared Private Link承認**
   - Azure Portal > Storage Account > Networking
   - 保留中の接続を承認

2. **GitHub Runner設定**
   - VMにログインして GitHub PAT で設定
   - `cd /actions-runner && ./config.sh`

3. **インデックス作成**
   - `docs/private-indexing.md` の手順に従う
   - データソース、インデックス、スキルセット、インデクサー

### オプションタスク

4. **GitHub OIDC設定**
   - Managed Identity / Service Principal作成
   - Federated Credential設定
   - `docs/github-oidc.md` 参照

5. **RAGアプリデプロイ**
   - Container Appにアプリケーションイメージをデプロイ
   - 環境変数は既に設定済み

## 📚 参考情報

### Microsoft Learn
- [Azure Bicep](https://learn.microsoft.com/azure/azure-resource-manager/bicep/)
- [Azure OpenAI Service](https://learn.microsoft.com/azure/ai-services/openai/)
- [Azure AI Search](https://learn.microsoft.com/azure/search/)
- [Container Apps](https://learn.microsoft.com/azure/container-apps/)

### GitHub Docs
- [GitHub Actions OIDC](https://docs.github.com/actions/deployment/security-hardening-your-deployments/configuring-openid-connect-in-azure)

## 🤝 サポート

問題が発生した場合：

1. **ドキュメント確認**: `docs/` 配下のガイド
2. **ログ確認**: Azure Portal > Activity Log
3. **検証**: `az bicep build` でテンプレート検証
4. **クリーンアップ**: `az group delete` で再デプロイ

## 📝 ライセンス

MIT License - 詳細は LICENSE ファイルを参照

## ✨ 主な特徴

- 🔐 **完全閉域**: NAT Gateway経由のみ
- 🚀 **自動化**: GitHub Actions + OIDC
- 📦 **モジュール式**: ステップごとにデプロイ可能
- 📖 **日本語ドキュメント**: 詳細な手順書
- ✅ **検証済み**: 全Bicepテンプレート検証済み
- 🔒 **セキュア**: Managed Identity, Private Endpoint
