# RAG閉域環境構築ガイド (Step-by-Step Bicep)

このリポジトリは、Azure上でRAG (Retrieval-Augmented Generation) を実施するための完全閉域環境を構築するためのBicepテンプレートとドキュメントを提供します。

## 概要

このガイドでは、以下の構成で閉域環境を構築します：

- **閉域定義**: Option B: NAT Gateway経由で最小限のoutbound通信のみ許可
- **認証方式**: Managed Identity (Key Vaultは使用しない)
- **プライベート接続**: Private Endpoint + Shared Private Link
- **CI/CD**: GitHub Actions with OIDC (Managed Identity)

## アーキテクチャ

```
[Internet]
    |
    v
[NAT Gateway] <--- Outbound only
    |
    v
[VNet: 10.0.0.0/16]
    |
    +-- [Default Subnet: 10.0.0.0/24] 
    |     - Compute resources
    |     - VM Runner for GitHub Actions
    |
    +-- [Private Endpoint Subnet: 10.0.1.0/24]
          - Storage Account PE
          - AI Foundry PE
          - AI Search PE
```

## ディレクトリ構成

```
.
├── bicep/
│   ├── steps/           # ステップバイステップのBicepファイル
│   │   ├── step1-network.bicep
│   │   ├── step2-storage.bicep
│   │   ├── step3-foundry.bicep
│   │   ├── step4-search.bicep
│   │   ├── step5-compute.bicep
│   │   └── step6-runner.bicep
│   ├── complete/        # 一括デプロイ用
│   │   ├── main.bicep
│   │   └── parameters.json
│   └── modules/         # 共通モジュール
├── docs/                # ドキュメント
│   ├── prerequisites.md
│   ├── private-indexing.md
│   └── github-oidc.md
└── .github/
    └── workflows/       # GitHubアクションのサンプル
```

## クイックスタート

### 一括デプロイ

全てのリソースを一度にデプロイする場合:

```bash
cd bicep/complete
az deployment sub create \
  --location japaneast \
  --template-file main.bicep \
  --parameters parameters.json
```

### ステップバイステップデプロイ

段階的にデプロイする場合は、`bicep/steps/` 内のファイルを順番に実行してください。

詳細は [ステップバイステップガイド](docs/step-by-step.md) を参照してください。

## 前提条件

- Azure CLI (最新版)
- Bicep CLI
- Azureサブスクリプション
- 適切な権限 (Contributor以上)

詳細は [前提条件](docs/prerequisites.md) を参照してください。

## ドキュメント

- [前提条件](docs/prerequisites.md)
- [ステップバイステップガイド](docs/step-by-step.md)
- [プライベートインデックス構成](docs/private-indexing.md)
- [GitHub OIDC統合](docs/github-oidc.md)

## ライセンス

MIT License
