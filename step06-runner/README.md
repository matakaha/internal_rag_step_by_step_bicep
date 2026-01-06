# Step 06: Self-hosted Runner (VM) のデプロイ

このステップでは、GitHub Actions のセルフホストランナーとして使用する Ubuntu VM をデプロイします。このランナーは、プライベートネットワーク内で GitHub Actions ワークフローを実行できます。

## 📚 学習目標

このステップを完了すると、以下のことができるようになります:

- Azure 上に Ubuntu VM をデプロイする
- SSH 公開鍵認証を設定する
- NAT Gateway を使用したネットワーク構成を理解する
- 必要に応じて GitHub Actions Runner を手動でセットアップする

## 📋 前提条件

以下のステップが完了していることを確認してください:

- ✅ Step 01: ネットワーキング (VNet、NAT Gateway)

## 🏗️ アーキテクチャ

```
┌─────────────────────────────────────────────────────────────┐
│ Virtual Network (10.0.0.0/16)                                │
│                                                               │
│  ┌────────────────────────────────────────────────────────┐  │
│  │ Runner Subnet (10.0.10.0/24)                           │  │
│  │                                                         │  │
│  │  ┌──────────────────────────────────────────┐          │  │
│  │  │ VM (Ubuntu 22.04)                        │          │  │
│  │  │  - GitHub Actions Runner (手動登録)      │          │  │
│  │  │  - SSH公開鍵認証                         │          │  │
│  │  │  - NAT Gateway経由でインターネット接続   │          │  │
│  │  └──────────────────────────────────────────┘          │  │
│  │                        │                                │  │
│  └────────────────────────┼────────────────────────────────┘  │
│                           │                                   │
│                           ↓                                   │
│                    NAT Gateway ────────► Internet            │
│                                          (GitHub API)         │
└─────────────────────────────────────────────────────────────┘
```

## 🚀 デプロイされるリソース

このステップでは、以下のリソースがデプロイされます:

1. **Runner Subnet**
   - アドレス範囲: `10.0.10.0/24`
   - NAT Gateway との関連付け

2. **Network Security Group (NSG)**
   - SSH アクセス許可 (ポート 22)
   - HTTPS アウトバウンド許可 (ポート 443)

3. **Virtual Machine**
   - OS: Ubuntu 22.04 LTS
   - サイズ: Standard_DS2_v2 (デフォルト)
   - ディスク: 128 GB Premium SSD
   - 認証: SSH 公開鍵認証
   - GitHub Actions Runner: デプロイ後に手動登録

## 📝 デプロイ手順

### 1. SSH キーペアの生成 (未作成の場合)

```powershell
# SSH キーペアを生成 (Windows PowerShell の場合)
ssh-keygen -t rsa -b 4096 -f $env:USERPROFILE\.ssh\id_rsa_runner -N '""'

# 公開鍵を表示
Get-Content $env:USERPROFILE\.ssh\id_rsa_runner.pub
```
**⚠️ セキュリティ注意事項:**
- **公開鍵** (`id_rsa_runner.pub`): パラメータファイルに記載します。公開しても安全です。
- **秘密鍵** (`id_rsa_runner`): **絶対に共有しないでください**。ローカルの安全な場所に保管し、Gitリポジトリにコミットしないでください。
- 秘密鍵のファイルパーミッションは 600 (所有者のみ読み書き可) に設定されていることを確認してください。
### 2. パラメータファイルの編集

`step06-runner/parameters.bicepparam` を編集します:

```bicepparam
using './main.bicep'

param location = 'japaneast'
param environmentName = 'dev'
param vnetName = 'vnet-internal-rag-dev'
param natGatewayName = 'nat-internal-rag-dev'

param vmName = 'vm-runner-dev'
param vmSize = 'Standard_DS2_v2'
param adminUsername = 'azureuser'

// ← SSH 公開鍵を貼り付け
param sshPublicKey = 'ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQ... your-email@example.com'
```

### 3. デプロイの実行

```powershell
# リソースグループ名を設定
$RESOURCE_GROUP = "rg-internal-rag-dev"

# デプロイを実行
az deployment group create `
  --resource-group $RESOURCE_GROUP `
  --template-file ./step06-runner/main.bicep `
  --parameters ./step06-runner/parameters.bicepparam
```

### 4. デプロイの確認

```powershell
# VM の情報を表示
az vm show --name vm-runner-dev --resource-group $RESOURCE_GROUP

# VM の状態確認
az vm get-instance-view --name vm-runner-dev --resource-group $RESOURCE_GROUP --query instanceView.statuses
```

## 🔍 VM への接続確認

### VM へ SSH 接続

```powershell
# プライベート IP アドレスを取得
$PRIVATE_IP = az vm show --name vm-runner-dev --resource-group $RESOURCE_GROUP --query privateIps -o tsv

# SSH で接続 (ローカルネットワークまたはVPN経由)
ssh -i $env:USERPROFILE\.ssh\id_rsa_runner azureuser@$PRIVATE_IP
```

**注意**: VM はプライベート IP アドレスのみを持つため、SSH アクセスには以下のいずれかが必要です:
- 同じ VNet 内の他の VM からのアクセス
- VPN 接続 (詳細は `docs/vpn-setup-guide.md` を参照)
- Azure Bastion の使用

### VM の動作確認

VM に接続後、基本的な動作を確認します:

```bash
# OS 情報を確認
cat /etc/os-release

# ディスク容量を確認
df -h

# インターネット接続を確認 (NAT Gateway 経由)
curl -s https://api.github.com/zen
```
Actions Runner の登録（手動セットアップ）

VM デプロイ後、GitHub Actions Self-hosted Runner を手動で登録します。

### 前提条件

- VM への SSH アクセス (VPN 接続または同一 VNet 内からのアクセス)
- GitHub リポジトリの管理者権限

### Runner 登録手順

#### 1. GitHub で Runner 登録トークンを取得

1. GitHub リポジトリにアクセス
2. **Settings** → **Actions** → **Runners** を開く
3. **New self-hosted runner** をクリック
4. **Linux** を選択
5. 表示されるコマンドをコピー（次のステップで使用）

#### 2. VM に SSH 接続

```powershell
# プライベート IP アドレスを取得
$PRIVATE_IP = az vm show --name vm-runner-dev --resource-group rg-internal-rag-dev --query privateIps -o tsv

# SSH で接続 (VPN 経由またはローカルネットワーク経由)
ssh -i $env:USERPROFILE\.ssh\id_rsa_runner azureuser@$PRIVATE_IP
```

#### 3. Runner をダウンロードして設定

VM に接続後、GitHub から表示されたコマンドを実行:

```bash
# Actions Runner ディレクトリを作成
mkdir actions-runner && cd actions-runner

# Runner パッケージをダウンロード（バージョンは GitHub の指示に従う）
curl -o actions-runner-linux-x64-2.314.1.tar.gz -L https://github.com/actions/runner/releases/download/v2.314.1/actions-runner-linux-x64-2.314.1.tar.gz

# チェックサムを確認（GitHub の指示に従う）
echo "6c726a118aba0dddbcaae70bcb9b6ae40b2e48e17e4bf53d4d49b2feb00e4b1a  actions-runner-linux-x64-2.314.1.tar.gz" | shasum -a 256 -c

# パッケージを展開
tar xzf ./actions-runner-linux-x64-2.314.1.tar.gz

# Runner を設定（GitHub から表示されたトークンを使用）
./config.sh --url https://github.com/<your-org>/<your-repo> --token <YOUR_RUNNER_TOKEN>
```

#### 4. Runner をサービスとしてインストール

```bash
# サービスとしてインストール
sudo ./svc.sh install

# サービスを開始
sudo ./svc.sh start

# サービスの状態を確認
sudo ./svc.sh status
```

#### 5. 登録の確認

GitHub リポジトリの **Settings** → **Actions** → **Runners** で、Runner が **Idle** 状態で表示されることを確認します。

### NAT Gateway 経由のインターネットアクセス

Runner Subnet は NAT Gateway に関連付けられており、以下のエンドポイントへのアウトバウンドアクセスが可能です:

- `https://github.com` - GitHub リポジトリアクセス
- `https://api.github.com` - GitHub API
- `https://pipelines.actions.githubusercontent.com` - Actions パイプライン
- `https://objects-origin.githubusercontent.com` - Actions アーティファクト

### Runner の使用

ワークフローファイルで以下のように指定して、Self-hosted Runner を使用します:

```yaml
jobs:
  build:
    runs-on: [self-hosted, linux, x64]
    steps:
      - uses: actions/checkout@v4
      - name: Run a script
        run: echo "Running on self-hosted runner!"
```
VPN セットアップについては、`docs/vpn-setup-guide.md` を参照してください。

## 🎓 追加の学習リソース

- [GitHub Actions セルフホストランナー](https://docs.github.com/ja/actions/hosting-your-own-runners/managing-self-hosted-runners/about-self-hosted-runners)
- [Azure Linux VM の作成](https://learn.microsoft.com/ja-jp/azure/virtual-machines/linux/quick-create-cli)
- [Azure での SSH キー認証](https://learn.microsoft.com/ja-jp/azure/virtual-machines/linux/mac-create-ssh-keys)
- [Azure NAT Gateway](https://learn.microsoft.com/ja-jp/azure/nat-gateway/nat-overview)

## 🔧 トラブルシューティング

### SSH 接続ができない

**症状**: `ssh: connect to host 10.0.10.x port 22: Connection timed out`

**解決策**:

1. ネットワーク接続を確認
   - 同じ VNet 内からアクセスしているか
   - VPN が正しく接続されているか

```powershell
# VPN 接続状態を確認 (Windows)
Get-VpnConnection
```

2. NSG のルールを確認

```powershell
az network nsg rule list --nsg-name nsg-vm-runner-dev --resource-group $RESOURCE_GROUP
```

3. SSH 鍵のパーミッションを確認

```bash
# Linux/Mac
chmod 600 ~/.ssh/id_rsa_runner
```

### Runner が起動しない

**症状**: Runner サービスが起動しない、または GitHub で表示されない

**解決策**:

1. サービス状態を確認

```bash
sudo systemctl status actions.runner.*

# ログを確認
sudo journalctl -u actions.runner.* -n 50
```

2. Runner の設定を確認

```bash
cd ~/actions-runner
cat .runner
```

3. サービスを再起動

```bash
sudo ./svc.sh stop
sudo ./svc.sh start
```

### VM がインターネットに接続できない

**症状**: `curl` や `wget` で外部サイトにアクセスできない

**解決策**:

1. NAT Gateway が Subnet に関連付けられているか確認

```powershell
az network vnet subnet show `
  --resource-group $RESOURCE_GROUP `
  --vnet-name vnet-internal-rag-dev `
  --name snet-runner `
  --query natGateway
```

2. NSG のアウトバウンドルールを確認

```powershell
az network nsg rule list `
  --nsg-name nsg-vm-runner-dev `
  --resource-group $RESOURCE_GROUP `
  --query "[?direction=='Outbound']"
```

## ✅ 次のステップ

VM のデプロイが完了したら、以下の作業を検討してください:

1. **追加ツールのインストール**
   - 開発に必要なツール (Docker、Git、Node.js、Python など) をインストール
   - Azure CLI や kubectl などの運用ツールをセットアップ

2. **GitHub Actions Runner のセットアップ（オプション）**
   - 上記の手動セットアップ手順に従って Runner を登録
   - ワークフローで `runs-on: [self-hosted, linux, x64]` を指定して使用

3. **セキュリティ強化**
   - 定期的な OS アップデートの実施
   - 不要なサービスの無効化
   - ファイアウォールルールの見直し

4. **監視とログ**
   - Azure Monitor での VM メトリクス監視
   - ログ収集の設定

---

**Note**: この VM は VNet 内に配置されているため、Private Endpoint 経由で他の Azure リソース（Storage、AI Search など）に安全にアクセスできます。
