# アーキテクチャ概要

このリポジトリでは、Azure上に閉域ネットワークを使用したセキュアなRAG（Retrieval-Augmented Generation）システムを構築します。

## システムアーキテクチャ図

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
│  │ │Foundry Hub │     │  │  │              │ │                │
│  │ │  Hub PE    │     │  │  └──────────────┘ │                │
│  │ └────────────┘     │  │         │         │                │
│  │                    │  │         │ vNet    │                │
│  │ ┌────────────┐     │  │         │ Integ.  │                │
│  │ │Azure OpenAI│     │  └─────────┼─────────┘                │
│  │ │  PE        │     │            │                          │
│  │ └────────────┘     │            │                          │
│  │                    │            │                          │
│  │ ┌────────────┐     │            │                          │
│  │ │ AI Search  │     │            │                          │
│  │ │    PE      │     │            │                          │
│  │ └────────────┘     │  ┌─────────────────┐                 │
│  │                    │  │  Key Vault      │                 │
│  │ ┌────────────┐     │  │   PE            │                 │
│  │ │ Key Vault  │─────┼──┤  (GitHub PAT)   │                 │
│  │ │    PE      │     │  └────────┬────────┘                 │
│  │ └────────────┘     │           │                          │
│  └────────────────────┘           │                          │
│            │                      │                          │
│  ┌─────────┼──────────────────────┼─────────┐                │
│  │         │   Private DNS Zones  │         │                │
│  │         ▼                      ▼         │                │
│  │  privatelink.blob.core.windows.net        │                │
│  │  privatelink.file.core.windows.net        │                │
│  │  privatelink.api.azureml.ms               │                │
│  │  privatelink.notebooks.azure.net          │                │
│  │  privatelink.openai.azure.com             │                │
│  │  privatelink.search.windows.net           │                │
│  │  privatelink.azurewebsites.net            │                │
│  │  privatelink.vaultcore.azure.net          │                │
│  └───────────────────────────────────────────┘                │
│                                                                │
│  ┌─────────────────────────────────────────┐                 │
│  │ Runner Subnet (10.0.10.0/24)            │                 │
│  │  ┌──────────────────────────────────┐   │                 │
│  │  │ Self-hosted Runner VM           │   │                 │
│  │  │ - GitHub Actions Runner         │   │                 │
│  │  │ - Managed Identity              │───┼─────────────┐   │
│  │  │ - Cloud-init Auto Setup         │   │             │   │
│  │  └──────────────────────────────────┘   │             │   │
│  │           ↓ Outbound                    │             │   │
│  │      NAT Gateway (固定 Public IP)        │             │   │
│  └─────────────────────────────────────────┘             │   │
│                                              Key Vault ───┘   │
└──────────────────────────────────────────────────────────────┘

External Services:
  - Application Insights
  - GitHub (Actions API)
```

## コンポーネント概要

### 1. ネットワーク層（Step 01）

#### Virtual Network (VNet)
- **アドレス空間**: 10.0.0.0/16
- **目的**: すべてのAzureリソースを閉域ネットワーク内に配置
- **初学者向け補足**: VNetはAzure上のプライベートネットワークです。オンプレミスのネットワークと同様に、リソース間を安全に接続できます。

#### サブネット構成

| サブネット名 | アドレス範囲 | 用途 |
|------------|------------|------|
| Private Endpoint Subnet | 10.0.1.0/24 | Private Endpointの配置 |
| App Integration Subnet | 10.0.2.0/24 | App ServiceのvNet統合 |
| Runner Subnet | 10.0.10.0/24 | Self-hosted Runner VMの配置 |

#### Network Security Groups (NSG)
- サブネットごとにNSGを設定
- 必要最小限の通信のみ許可
- **初学者向け補足**: NSGはファイアウォールのようなもので、サブネット間やインターネットとの通信を制御します。セキュリティルールで許可・拒否を設定できます。

#### Private DNS Zones
- Private Endpointの名前解決
- VNetにリンクして自動的にDNSレコードを作成
- **初学者向け補足**: Private DNS Zoneは、VNet内でのみ有効なDNS（名前解決）サービスです。例えば`mystorageaccount.blob.core.windows.net`を、パブリックIPではなくプライベートIP（10.0.1.4など）に解決します。これにより、インターネットを経由せずにAzureサービスにアクセスできます。

### 2. ストレージ層（Step 02）

#### Azure Storage Account
- **目的**: ドキュメント、データの保存
- **SKU**: Standard_LRS（学習用、本番はGRS推奨）
- **セキュリティ**:
  - パブリックアクセス無効化
  - Private Endpoint経由のみアクセス可能
  - HTTPS強制
  - 最小TLSバージョン: 1.2

#### Blob Container
- RAG用のドキュメント格納
- マネージドIDによるアクセス制御

### 3. AI層（Step 03）

#### Microsoft Foundry Hub
- **目的**: AI開発プロジェクトの中央管理
- **機能**:
  - モデル管理
  - データセット管理
  - コンピューティングリソース管理
  - 共有ワークスペース

#### Microsoft Foundry Project
- **目的**: 具体的なRAGアプリケーション開発
- **機能**:
  - プロンプトフロー開発
  - モデル評価
  - デプロイメント管理

#### Azure OpenAI Service
- **目的**: 大規模言語モデル（LLM）の提供
- **デプロイ済みモデル**:
  - **gpt-4o-mini**: テキスト生成、質問応答、RAG応答生成（コスト効率重視の軽量モデル）
  - **text-embedding-ada-002**: ドキュメントのベクトル化
- **特徴**:
  - カスタムドメイン設定（Private Endpoint利用の必須要件）
  - Private Endpoint経由でのアクセス
  - パブリックネットワークアクセス無効化
  - Microsoft Foundryから管理可能
- **初学者向け補足**: Azure OpenAIは、OpenAIのGPTモデルをAzure上で利用できるサービスです。APIキーによる認証とマネージドIDによる認証の両方をサポートしています。

#### セキュリティ設定
- パブリックネットワークアクセス無効化
- Private Endpoint経由のみアクセス可能
- マネージドID認証

### 4. 検索層（Step 04）

#### Azure AI Search
- **目的**: ベクトル検索、ハイブリッド検索
- **SKU**: Basic（学習用、本番はStandard以上推奨）
- **機能**:
  - ベクトルインデックス
  - セマンティック検索
  - インデクサーによる自動インデックス作成

#### セキュリティ設定
- パブリックアクセス無効化
- Private Endpoint経由のみアクセス可能
- キーレス認証（マネージドID）

### 5. コンピュート層（Step 05）

#### App Service （フロントエンド）
- **目的**: Node.jsアプリケーションのホスティング
- **特徴**:
  - React/Vue.js/Next.js等のフレームワーク対応
  - Node.js 20 LTS ランタイム
  - CORS設定でFunction Appを許可

#### Azure Functions （バックエンドAPI）
- **目的**: RESTful APIの提供
- **実行環境**: App Service Plan (B1) 共有（開発環境向け）
- **特徴**:
  - RAGロジックの実装
  - Azure OpenAI、AI Search、Storageへのアクセス
  - CORS設定でApp Serviceを許可
  - VNet統合によるPrivate Endpointアクセス
  - 本番環境では Premium Plan (EP1以上) を推奨

#### vNet統合
- App Integration Subnetに統合
- Private Endpointへのアクセスが可能
- アウトバウンド通信もVNet経由

#### マネージドID
- システム割り当てマネージドIDを使用（App ServiceとFunction Appの両方）
- キーレス認証でAzureリソースにアクセス

### 6. シークレット管理層（Step 06）

#### Azure Key Vault
- **目的**: GitHub Actions用のシークレット管理
- **SKU**: Standard
- **セキュリティ**:
  - パブリックネットワークアクセス無効化
  - Private Endpoint経由のみアクセス可能
  - アクセスポリシーベースの認証（RBAC無効）
  - ソフト削除有効（90日間保持）

#### 格納されるシークレット
- **GitHub PAT**: Self-hosted Runnerの自動登録用
- **Azure認証情報**: GitHub ActionsからのAzureアクセス用（オプション）

### 7. CI/CD層（Step 07）

#### Self-hosted Runner VM
- **目的**: GitHub Actionsワークフローの実行環境
- **OS**: Ubuntu 22.04 LTS
- **VMサイズ**: Standard_DS2_v2（開発環境向け）
- **特徴**:
  - Cloud-init自動セットアップ
  - GitHub Actions Runnerの自動インストール
  - Key VaultからのPAT自動取得
  - NAT Gateway経由でのアウトバウンド通信

#### Runner Subnet
- **アドレス範囲**: 10.0.10.0/24
- **NSG**: SSH(22)、HTTPS(443)を許可
- **NAT Gateway**: アウトバウンド通信用の固定Public IP

#### Managed Identity
- **User-assigned Managed Identity**を使用
- Key Vaultへのシークレット読み取り権限
- VNet内リソースへのアクセス

#### GitHub Actions統合
- リポジトリへのRunner自動登録
- ラベルによるワークフロー制御
- VNet経由でのプライベートリソースアクセス

### 8. 監視・ログ

#### Application Insights
- アプリケーションパフォーマンス監視
- ログ集約
- トレーシング

## データフロー

### 1. ドキュメント取り込みフロー
```
ドキュメント
    ↓
Storage Account (Private Endpoint経由)
    ↓
AI Search Indexer
    ↓
Azure OpenAI (Embedding生成、Private Endpoint経由)
    ↓
AI Search Index
```

### 2. RAGクエリフロー
```
ユーザークエリ
    ↓
App Service (フロントエンド、vNet統合)
    ↓ HTTP Request
Function App (バックエンドAPI、vNet統合)
    ↓
AI Search (Private Endpoint経由)
    ↓
関連ドキュメント取得
    ↓
Azure OpenAI (Private Endpoint経由)
    ↓
回答生成
    ↓
Function App → App Service → ユーザーへ返却
```

### 3. CI/CDデプロイフロー
```
GitHub リポジトリ (Push/PR)
    ↓
GitHub Actions (Workflow起動)
    ↓
Self-hosted Runner VM (VNet内)
    ↓
Key Vault (GitHub PAT、Azure認証情報取得、Private Endpoint経由)
    ↓
アプリケーションビルド
    ↓
App Service / Function App (Private Endpoint経由デプロイ)
```

## セキュリティ設計

### ネットワークセキュリティ
- ✅ すべてのリソースがVNet内または閉域接続
- ✅ Public Internetからの直接アクセス不可
- ✅ NSGによる通信制限
- ✅ Private DNSによる名前解決

### 認証・認可
- ✅ マネージドIDによるキーレス認証
- ✅ Azure RBACによる最小権限の原則
- ✅ Key Vaultでの秘密情報管理（必要に応じて）

### データ保護
- ✅ 保存時の暗号化（Storage、Cosmos DB等）
- ✅ 転送時の暗号化（HTTPS/TLS 1.2+）
- ✅ Private Linkによるデータ漏洩防止

## スケーラビリティ

### 水平スケーリング
- App Service: スケールアウト可能
- AI Search: レプリカ追加可能
- Storage: 自動スケール

### 垂直スケーリング
- App Service: SKUアップグレード
- AI Search: SKUアップグレード

## コスト最適化

### 開発環境
- Storage: LRS
- AI Search: Basic
- App Service: B1
- Microsoft Foundry: 従量課金

### 本番環境推奨
- Storage: GRS/GZRS
- AI Search: Standard S1以上
- App Service: P1V3以上
- 可用性ゾーン対応

## 次のステップ

アーキテクチャを理解したら、デプロイを開始しましょう:

- [デプロイガイド](deployment-guide.md)
- [Step 01: ネットワーク構築](../bicep/step01-networking/README.md)
