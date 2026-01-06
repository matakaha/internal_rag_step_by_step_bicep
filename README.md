# Azure RAG 閉域環境構築ガイド

このリポジトリは、Azure上でRAG (Retrieval-Augmented Generation) システムを閉域ネットワーク環境で構築するためのBicepテンプレート集です。

## 📋 概要

このプロジェクトでは、以下の特徴を持つエンタープライズグレードのRAGシステムをステップバイステップでデプロイします:

- **完全な閉域化**: すべてのAzureリソースをプライベートエンドポイント経由でアクセス
- **セキュアなネットワーク構成**: VNet統合、NSG、Private DNSによる多層防御
- **スケーラブルなアーキテクチャ**: Azure Microsoft Foundry、Azure AI Search、App Serviceを活用
- **段階的なデプロイ**: 6つのステップに分割された明確なデプロイメントプロセス

## 🏗️ アーキテクチャ

```
┌─────────────────────────────────────────────────────────────────┐
│                        Azure Virtual Network                     │
│                          (10.0.0.0/16)                          │
│                                                                  │
│  ┌────────────────────┐  ┌────────────────────┐                │
│  │ Private Endpoint   │  │ App Integration    │                │
│  │ Subnet             │  │ Subnet             │                │
│  │ (10.0.1.0/24)      │  │ (10.0.2.0/24)      │                │
│  │                    │  │                    │                │
│  │ ┌────────────┐     │  │  ┌──────────────┐ │                │
│  │ │Storage Blob│     │  │  │              │ │                │
│  │ │    PE      │     │  │  │  App Service │ │                │
│  │ └────────────┘     │  │  │ (フロント)   │ │                │
│  │                    │  │  │              │ │                │
│  │ ┌────────────┐     │  │  └──────────────┘ │                │
│  │ │Storage File│     │  │         │         │                │
│  │ │    PE      │     │  │  ┌──────▼───────┐ │                │
│  │ └────────────┘     │  │  │              │ │                │
│  │                    │  │  │ Function App │ │                │
│  │ ┌────────────┐     │  │  │(バックエンド)│ │                │
│  │ │Microsoft   │     │  │  │              │ │                │
│  │ │Foundry     │     │  │  └──────────────┘ │                │
│  │ │(AIServices│     │  │         │         │                │
│  │ │   PE)      │     │  │         │ vNet    │                │
│  │ └────────────┘     │  │         │ Integ.  │                │
│  │ │Azure OpenAI│     │  └─────────┼─────────┘                │
│  │ │  PE        │     │            │                          │
│  │ └────────────┘     │            │                          │
│  │                    │            │                          │
│  │ ┌────────────┐     │            │                          │
│  │ │ AI Search  │     │            │                          │
│  │ │    PE      │     │            │                          │
│  │ └────────────┘     │            │                          │
│  └────────────────────┘            │                          │
│                                     │                          │
│  ┌─────────────────────────────────┼─────────┐                │
│  │         Private DNS Zones       │         │                │
│  │                                 ▼         │                │
│  │  privatelink.blob.core.windows.net        │                │
│  │  privatelink.file.core.windows.net        │                │
│  │  privatelink.api.azureml.ms               │                │
│  │  privatelink.notebooks.azure.net          │                │
│  │  privatelink.openai.azure.com             │                │
│  │  privatelink.search.windows.net           │                │
│  │  privatelink.azurewebsites.net            │                │
│  └───────────────────────────────────────────┘                │
│                                                                │
│  ┌─────────────────────────────────────────┐                 │
│  │ Runner Subnet (10.0.10.0/24)            │                 │
│  │  ┌──────────────────────────────────┐   │                 │
│  │  │ Self-hosted Runner VM           │   │                 │
│  │  │ - Ubuntu 22.04 LTS              │   │                 │
│  │  │ - GitHub Actions Runner         │   │                 │
│  │  │ - SSH公開鍵認証                  │   │                 │
│  │  └──────────────────────────────────┘   │                 │
│  │           ↓ Outbound                    │                 │
│  │      NAT Gateway (固定 Public IP)        │                 │
│  └─────────────────────────────────────────┘                 │
└──────────────────────────────────────────────────────────────┘

External Services:
  - Application Insights
  - GitHub (Actions API)
```

詳細なアーキテクチャ図と説明は [docs/01-architecture.md](docs/01-architecture.md) を参照してください。

## 🚀 クイックスタート

### 前提条件

以下の要件を満たしていることを確認してください:

- Azureサブスクリプション (Contributor以上の権限)
- Azure CLI (最新版)
- Bicep CLI (最新版)
- 各種Azureリソースプロバイダーの登録

詳細は [docs/00-prerequisites.md](docs/00-prerequisites.md) を参照してください。

### デプロイ手順

このプロジェクトは6つのステップで構成されています。**必ず順番に実行してください**:

#### Step 1: ネットワーキング ([step01-networking](step01-networking))
VNet、サブネット、NSG、NAT Gateway、Private DNS Zonesを構築します。

```bash
cd step01-networking
az deployment group create \
  --resource-group <your-rg-name> \
  --template-file main.bicep \
  --parameters parameters.bicepparam
```

#### Step 2: ストレージ ([step02-storage](step02-storage))
プライベートエンドポイント付きのストレージアカウントを作成します。

```bash
cd step02-storage
az deployment group create \
  --resource-group <your-rg-name> \
  --template-file main.bicep \
  --parameters parameters.bicepparam
```

#### Step 3: Microsoft Foundry ([step03-microsoft-foundry](step03-microsoft-foundry))
Azure Microsoft Foundry (AIServices) とProjectをデプロイします。

```bash
cd step03-microsoft-foundry
az deployment group create \
  --resource-group <your-rg-name> \
  --template-file main.bicep \
  --parameters parameters.bicepparam
```

#### Step 4: AI Search ([step04-search](step04-search))
Azure AI Searchサービスをプライベートエンドポイント付きで構築します。

```bash
cd step04-search
az deployment group create \
  --resource-group <your-rg-name> \
  --template-file main.bicep \
  --parameters parameters.bicepparam
```

#### Step 5: Compute ([step05-compute](step05-compute))
App Service (フロントエンド) とFunction App (バックエンドAPI) をデプロイします。

```bash
cd step05-compute
az deployment group create \
  --resource-group <your-rg-name> \
  --template-file main.bicep \
  --parameters parameters.bicepparam
```

#### Step 6: Self-hosted Runner VM ([step06-runner](step06-runner))
GitHub Actions用のSelf-hosted Runner VMをデプロイします。

```bash
cd step06-runner
az deployment group create \
  --resource-group <your-rg-name> \
  --template-file main.bicep \
  --parameters parameters.bicepparam
```

詳細なデプロイ手順は [docs/deployment-guide.md](docs/deployment-guide.md) を参照してください。

## 🔒 セキュリティ機能

- **ネットワーク分離**: すべてのリソースがプライベートエンドポイント経由でのみアクセス可能
- **NSGによる通信制御**: サブネット間の通信を最小限に制限
- **NAT Gateway**: アウトバウンド通信の固定Public IP化とセキュアな外部接続
- **マネージドID**: パスワードレス認証によるセキュアなリソースアクセス
- **Private DNS統合**: 内部名前解決によるセキュアな通信

### オプション: VPN接続

閉域環境のリソースに管理者がアクセスする場合、Point-to-Site VPN接続を設定できます（オプション）。

VPN設定手順は [docs/vpn-setup-guide.md](docs/vpn-setup-guide.md) を参照してください。

**注意**: 企業ネットワークから既存の接続方法（ExpressRoute、Site-to-Site VPNなど）がある場合、このVPN設定は不要です。

## 📁 リポジトリ構造

```
├── docs/                           # ドキュメント
│   ├── 00-prerequisites.md         # 前提条件
│   ├── 01-architecture.md          # アーキテクチャ詳細
│   ├── deployment-guide.md         # デプロイガイド
│   └── vpn-setup-guide.md          # VPN設定ガイド（オプション）
├── step01-networking/              # ネットワーク構成
│   ├── main.bicep
│   ├── parameters.bicepparam
│   └── README.md
├── step02-storage/                 # ストレージアカウント
│   ├── main.bicep
│   ├── parameters.bicepparam
│   └── README.md
├── step03-microsoft-foundry/       # Microsoft Foundry
│   ├── main.bicep
│   ├── parameters.bicepparam
│   └── README.md
├── step04-search/                  # AI Search
│   ├── main.bicep
│   ├── parameters.bicepparam
│   └── README.md
├── step05-compute/                 # App Service & Function App
│   ├── main.bicep
│   ├── parameters.bicepparam
│   └── README.md
└── step06-runner/                  # Self-hosted Runner VM
    ├── main.bicep
    ├── parameters.bicepparam
    └── README.md
```

## 🛠️ 開発ツール

### VS Code拡張機能
- [Bicep](https://marketplace.visualstudio.com/items?itemName=ms-azuretools.vscode-bicep) - Bicep言語サポート
- [Azure Account](https://marketplace.visualstudio.com/items?itemName=ms-vscode.azure-account) - Azure統合

## 🔍 トラブルシューティング

### よくある問題

#### デプロイエラー
- リソースプロバイダーが登録されているか確認
- 十分なサブスクリプション権限があるか確認
- リージョンの可用性を確認

#### 接続の問題
- VPN接続が確立されているか確認（VPN使用時）
- Private DNS設定が正しいか確認
- NSGルールを確認

#### パフォーマンスの問題
- Application Insightsで診断ログを確認
- App Service PlanのSKUを確認
- Azure Monitorでメトリクスを監視

## 📚 参考リソース

- [Azure Microsoft Foundry ドキュメント](https://learn.microsoft.com/azure/ai-studio/)
- [Azure AI Search ドキュメント](https://learn.microsoft.com/azure/search/)
- [Azure App Service ドキュメント](https://learn.microsoft.com/azure/app-service/)
- [Azure Functions ドキュメント](https://learn.microsoft.com/azure/azure-functions/)

## 🤝 貢献

このプロジェクトへの貢献を歓迎します。プルリクエストを送信する前に、以下を確認してください:

1. すべてのBicepファイルが `bicep build` でビルド可能
2. パラメータファイルにシークレットが含まれていない
3. ドキュメントが最新の状態

## 📄 ライセンス

このプロジェクトは [MIT License](LICENSE) の下でライセンスされています。

## 💬 サポート

質問や問題がある場合は、GitHubのIssuesセクションで報告してください。

---

**Note**: このリポジトリのBicepテンプレートは、エンタープライズグレードのセキュリティとスケーラビリティを考慮して設計されています。本番環境にデプロイする前に、組織のセキュリティポリシーとコンプライアンス要件を確認してください。
