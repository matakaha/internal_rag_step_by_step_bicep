# VPN接続セットアップガイド

## なぜVPN接続が必要か？

このプロジェクトで構築する閉域 RAG環境では、以下のリソースがすべてパブリックアクセス無効化されています：

- **Storage Account**: ドキュメントのアップロード、管理に必要
- **Azure OpenAI Service**: gpt-4o-miniやEmbeddingモデルへのアクセスに必要
- **Microsoft Foundry (Azure Machine Learning)**: モデルのデプロイ、設定に必要
- **AI Search**: インデックスの作成、検索設定に必要
- **App Service**: アプリケーションの設定、ログ確認に必要

**企業ネットワークからの接続**: 社内ネットワークからAzure VNetへの接続がすでに確立されている場合（ExpressRoute、Site-to-Site VPNなど）、このガイドの設定は不要です。

これらのリソースを開発・管理するためには、VNet内からアクセスする必要があります。

このガイドでは、ローカルPCから直接Azureリソースへアクセスできる **Point-to-Site VPN** の設定方法を説明します。

## 前提条件

- Azure サブスクリプション
- Step 01（ネットワーク基盤）のデプロイが完了していること
- Windows 10/11
- PowerShell 管理者権限

## アーキテクチャ

```
開発者PC (Azure VPN Client)
  ↓ (Point-to-Site VPN / OpenVPN)
VPN Gateway
  ↓
VNet (10.0.0.0/16)
  ├─ Private Endpoint Subnet
  │   ├─ Storage Account (PE)
  │   ├─ Azure OpenAI (PE)
  │   ├─ Microsoft Foundry Hub (PE)
  │   ├─ AI Search (PE)
  │   └─ App Service (PE)
  ├─ App Service Integration Subnet
  └─ DNS Private Resolver Subnet
      └─ DNS Inbound Endpoint (10.0.11.4)
```

## 構築手順の概要

1. Gateway サブネットの作成
2. Public IP アドレスの作成
3. VPN Gateway の作成（30-45分）
4. ルート証明書とクライアント証明書の作成
5. VPN クライアント設定の構成
6. ルート証明書の登録
7. VPN プロトコルの設定（OpenVPN）
8. Azure DNS Private Resolver の作成
9. VPN クライアント構成パッケージのダウンロードと DNS 設定の編集
10. Azure VPN Client のインストールとプロファイルのインポート
11. VPN 接続とテスト

## Step 1: Gateway サブネットの追加

既存のVNetに VPN Gateway 用のサブネットを追加します。

```powershell
# 環境変数の設定
$RESOURCE_GROUP = "rg-internal-rag-dev"
$VNET_NAME = "vnet-internal-rag-dev"
$LOCATION = "japaneast"

# 既存サブネットの確認
az network vnet subnet list `
  --resource-group $RESOURCE_GROUP `
  --vnet-name $VNET_NAME `
  --query "[].{Name:name, AddressPrefix:addressPrefix}" `
  --output table
```

**期待される出力**:
```
Name                    AddressPrefix
----------------------  ---------------
snet-private-endpoints  10.0.1.0/24
snet-app-integration    10.0.2.0/24
```

Gateway サブネットを作成します(名前は必ず `GatewaySubnet` である必要があります):

```powershell
# Gateway サブネット作成
az network vnet subnet create `
  --resource-group $RESOURCE_GROUP `
  --vnet-name $VNET_NAME `
  --name GatewaySubnet `
  --address-prefixes 10.0.20.0/27
```

**所要時間**: 約1分

**確認**:
```powershell
az network vnet subnet show `
  --resource-group $RESOURCE_GROUP `
  --vnet-name $VNET_NAME `
  --name GatewaySubnet `
  --query "{name:name, addressPrefix:addressPrefix}"
```

## Step 2: Public IP アドレスの作成

VPN Gateway用のパブリックIPアドレスを作成します。

```powershell
az network public-ip create `
  --resource-group $RESOURCE_GROUP `
  --name pip-vpn-gateway `
  --location $LOCATION `
  --allocation-method Static `
  --sku Standard `
  --zone 1 2 3
```

**所要時間**: 約1分

**確認**:
```powershell
az network public-ip show `
  --resource-group $RESOURCE_GROUP `
  --name pip-vpn-gateway `
  --query "{name:name, ipAddress:ipAddress, allocationMethod:publicIPAllocationMethod}"
```

## Step 3: VPN Gateway の作成

**重要**: このステップは30-45分かかります。時間に余裕があるときに実行してください。

```powershell
az network vnet-gateway create `
  --resource-group $RESOURCE_GROUP `
  --name vng-internal-rag `
  --location $LOCATION `
  --public-ip-address pip-vpn-gateway `
  --vnet $VNET_NAME `
  --gateway-type Vpn `
  --vpn-type RouteBased `
  --sku VpnGw1AZ `
  --vpn-gateway-generation Generation1 `
  --no-wait
```

**デプロイ状況の確認**:
```powershell
# デプロイ状況を確認（5-10分ごとに実行）
az network vnet-gateway show `
  --resource-group $RESOURCE_GROUP `
  --name vng-internal-rag `
  --query "{name:name, provisioningState:provisioningState}" `
  --output table
```

`provisioningState` が `Succeeded` になるまで待ちます。

## Step 4: ルート証明書の作成（Windows）

Point-to-Site VPN接続には、クライアント認証用の証明書が必要です。

### 4.1 管理者権限でPowerShellを起動

1. スタートメニューで「PowerShell」を検索
2. 右クリック → **管理者として実行**
3. 以下のコマンドで環境変数を設定:

**重要**: 新しいPowerShellウィンドウを開いた場合は、必ず環境変数を再設定してください。

```powershell
# 環境変数の設定（新しいPowerShellセッションの場合は必須）
$RESOURCE_GROUP = "rg-internal-rag-dev"
$VNET_NAME = "vnet-internal-rag-dev"
$LOCATION = "japaneast"
```

**注意**: 既に同じPowerShellセッションで作業している場合は、この手順はスキップできます。ただし、PowerShellを閉じて再度開いた場合は、必ず再設定が必要です。

### 4.2 ルート証明書の作成

```powershell
# ルート証明書の作成
$cert = New-SelfSignedCertificate `
  -Type Custom `
  -KeySpec Signature `
  -Subject "CN=P2SRootCert" `
  -KeyExportPolicy Exportable `
  -HashAlgorithm sha256 `
  -KeyLength 2048 `
  -CertStoreLocation "Cert:\CurrentUser\My" `
  -KeyUsageProperty Sign `
  -KeyUsage CertSign

# 証明書のサムプリントを表示（確認用）
$cert.Thumbprint
```

### 4.3 クライアント証明書の作成

```powershell
# クライアント証明書の作成
New-SelfSignedCertificate `
  -Type Custom `
  -DnsName P2SChildCert `
  -KeySpec Signature `
  -Subject "CN=P2SChildCert" `
  -KeyExportPolicy Exportable `
  -HashAlgorithm sha256 `
  -KeyLength 2048 `
  -CertStoreLocation "Cert:\CurrentUser\My" `
  -Signer $cert `
  -TextExtension @("2.5.29.37={text}1.3.6.1.5.5.7.3.2")
```

### 4.4 ルート証明書の公開鍵をエクスポート

```powershell
# 証明書をBase64形式でエクスポート
$exportPath = "$env:USERPROFILE\P2SRootCert.cer"
Export-Certificate -Cert $cert -FilePath $exportPath -Type CERT

Write-Host "証明書ファイルが作成されました: $exportPath" -ForegroundColor Green
```

**確認**: ユーザープロファイルのフォルダ(C:\Users\{ユーザー})に `P2SRootCert.cer` ファイルが作成されています。

## Step 5: VPN クライアント設定の構成

VPN接続時にクライアントに割り当てるIPアドレス範囲を設定します。

```powershell
az network vnet-gateway update `
  --resource-group $RESOURCE_GROUP `
  --name vng-internal-rag `
  --address-prefixes 172.16.0.0/24
```

**所要時間**: 約2-3分

## Step 6: VPN Gateway へのルート証明書登録

VPN Gatewayにルート証明書を登録します。

```powershell
# 証明書ファイルからBase64データを取得
$exportPath = "$env:USERPROFILE\P2SRootCert.cer"

# VPN Gateway に証明書を登録
az network vnet-gateway root-cert create `
  --resource-group $RESOURCE_GROUP `
  --gateway-name vng-internal-rag `
  --name P2SRootCert `
  --public-cert-data $exportPath

Write-Host "証明書の登録が完了しました" -ForegroundColor Green
```

**所要時間**: 約2-3分

**確認**:
```powershell
az network vnet-gateway show `
  --resource-group $RESOURCE_GROUP `
  --name vng-internal-rag `
  --query "vpnClientConfiguration.vpnClientRootCertificates[].name" `
  --output table
```

## Step 7: VPN プロトコルの設定

Azure VPN Client を使用するため、OpenVPN プロトコルを設定します。

```powershell
az network vnet-gateway update `
  --resource-group $RESOURCE_GROUP `
  --name vng-internal-rag `
  --vpn-auth-type Certificate `
  --client-protocol OpenVPN

Write-Host "OpenVPN プロトコルの設定が完了しました" -ForegroundColor Green
```

**所要時間**: 約5-10分

**確認**:
```powershell
az network vnet-gateway show `
  --resource-group $RESOURCE_GROUP `
  --name vng-internal-rag `
  --query "{name:name, vpnClientProtocols:vpnClientConfiguration.vpnClientProtocols}" `
  --output json
```

**期待される出力**:
```json
{
  "name": "vng-internal-rag",
  "vpnClientProtocols": [
    "OpenVPN"
  ]
}
```

## Step 8: Azure DNS Private Resolver の作成

Point-to-Site VPN クライアントから Private DNS Zone を利用するために、Azure DNS Private Resolver を作成します。

**重要**: Azure VPN Client (OpenVPN) では、DNS 設定は NRPT (Name Resolution Policy Table) で適用されます。そのため、`ipconfig /all` には DNS サーバーが表示されませんが、これは正常な動作です。DNS 設定の確認には `Get-DnsClientNrptPolicy` コマンドを使用します。

### 8.1 DNS Private Resolver 用サブネットの作成

DNS Private Resolver の Inbound Endpoint 用のサブネットを作成します。

```powershell
# DNS Resolver 用サブネット作成(/28 以上が必要)
az network vnet subnet create `
  --resource-group $RESOURCE_GROUP `
  --vnet-name $VNET_NAME `
  --name snet-dns-resolver `
  --address-prefixes 10.0.11.0/28 `
  --delegations Microsoft.Network/dnsResolvers

Write-Host "DNS Resolver用サブネットを作成しました" -ForegroundColor Green
```

**所要時間**: 約1分

### 8.2 DNS Private Resolver の作成

```powershell
az dns-resolver create `
  --resource-group $RESOURCE_GROUP `
  --name dnspr-internal-rag `
  --location $LOCATION `
  --id "/subscriptions/$(az account show --query id -o tsv)/resourceGroups/$RESOURCE_GROUP/providers/Microsoft.Network/virtualNetworks/$VNET_NAME"

Write-Host "DNS Private Resolverを作成しました" -ForegroundColor Green
```

**所要時間**: 約1-2分

### 8.3 Inbound Endpoint の作成

```powershell
# サブスクリプションIDを取得
$SUBSCRIPTION_ID = az account show --query id -o tsv

# サブネットIDを構築
$SUBNET_ID = "/subscriptions/$SUBSCRIPTION_ID/resourceGroups/$RESOURCE_GROUP/providers/Microsoft.Network/virtualNetworks/$VNET_NAME/subnets/snet-dns-resolver"

# IP構成をJSON形式で作成（private-ip-addressは省略してDynamic割り当て）
$ipConfig = @{
  'private-ip-allocation-method' = 'Dynamic'
  'id' = $SUBNET_ID
} | ConvertTo-Json -Compress

# Inbound Endpoint を作成
az dns-resolver inbound-endpoint create `
  --resource-group $RESOURCE_GROUP `
  --dns-resolver-name dnspr-internal-rag `
  --name inbound-endpoint `
  --location $LOCATION `
  --ip-configurations "[$ipConfig]"

Write-Host "Inbound Endpointを作成しました" -ForegroundColor Green
```

**所要時間**: 約2-3分

### 8.4 Inbound Endpoint の IP アドレスを取得

```powershell
# Inbound EndpointのIPアドレスを取得
$DNS_RESOLVER_IP = az dns-resolver inbound-endpoint show `
  --resource-group $RESOURCE_GROUP `
  --dns-resolver-name dnspr-internal-rag `
  --name inbound-endpoint `
  --query "ipConfigurations[0].privateIpAddress" `
  --output tsv

Write-Host "DNS Resolver IP: $DNS_RESOLVER_IP" -ForegroundColor Green
Write-Host "この IP アドレスは Step 9.3 で VPN クライアント構成ファイルに設定します" -ForegroundColor Yellow

# PowerShell変数に保存（後続ステップで使用）
Write-Host "`n重要: この IP アドレスをメモしてください: $DNS_RESOLVER_IP" -ForegroundColor Cyan
Write-Host "PowerShellセッションを継続する場合、変数 `$DNS_RESOLVER_IP にこの値が保存されています" -ForegroundColor Cyan
```

**重要**: 取得した IP アドレス(通常は `10.0.11.4`)を必ずメモしておいてください。Step 9.3 で VPN クライアント構成ファイル(XML)に記述します。PowerShellセッションを閉じると変数が失われるため、確実に記録してください。

## Step 9: VPN クライアント構成パッケージのダウンロードと編集

Azure VPN Client 用の構成ファイルをダウンロードし、DNS 設定を追加します。

### 9.1 構成パッケージのダウンロード

```powershell
# VPN クライアント構成パッケージのURLを取得
$vpnClientUrl = az network vnet-gateway vpn-client generate `
  --resource-group $RESOURCE_GROUP `
  --name vng-internal-rag `
  --processor-architecture Amd64 `
  --output tsv

Write-Host "VPN クライアント構成URL: $vpnClientUrl" -ForegroundColor Green

# ダウンロード先の設定
$downloadPath = "$env:USERPROFILE\Downloads\VpnClientConfig.zip"

# URLからダウンロード
Invoke-WebRequest -Uri $vpnClientUrl -OutFile $downloadPath

Write-Host "ダウンロード完了: $downloadPath" -ForegroundColor Green

# ダウンロードフォルダを開く
explorer.exe $env:USERPROFILE\Downloads
```

### 9.2 パッケージの解凍

1. ダウンロードした `VpnClientConfig.zip` を右クリック
2. **すべて展開** を選択
3. 展開先を選択して **展開** をクリック

### 9.3 Azure VPN Client 用の構成ファイルを編集

OpenVPN プロトコル用の構成ファイルに DNS 設定とクライアント証明書情報を追加します。これにより、VPN 接続時に Private DNS Resolver を使用して Private Endpoint の名前解決ができるようになります。

#### 9.3.1 クライアント証明書のサムプリントを取得

PowerShell で以下を実行してクライアント証明書のサムプリントを取得します:

```powershell
# クライアント証明書のサムプリントを取得
$clientCert = Get-ChildItem Cert:\CurrentUser\My |
  Where-Object { $_.Subject -eq "CN=P2SChildCert" } |
  Sort-Object NotBefore -Descending |
  Select-Object -First 1

$thumbprint = $clientCert.Thumbprint
Write-Host "クライアント証明書のサムプリント: $thumbprint" -ForegroundColor Green
Write-Host "このサムプリントを次の手順で使用します" -ForegroundColor Yellow
```

**重要**: 表示されたサムプリント（英数字の文字列）をメモしておいてください。

#### 9.3.2 XML ファイルの編集

1. 展開されたフォルダ内の **AzureVPN** フォルダを開く
2. **azurevpnconfig.xml** ファイルをテキストエディタ（VS Code、メモ帳など）で開く
3. ファイル内の `<clientconfig>` セクションを見つける
4. `<clientconfig>` と `</clientconfig>` の間に、以下の設定を追加:

```xml
<azvpnprofile>
  <clientconfig>
    <!-- DNS サーバー設定を追加 -->
    <dnsservers>
      <dnsserver>10.0.11.4</dnsserver>
    </dnsservers>
    <!-- クライアント証明書のサムプリントを追加 -->
    <clientcertificate>YOUR_THUMBPRINT_HERE</clientcertificate>
  </clientconfig>
</azvpnprofile>
```

5. `YOUR_THUMBPRINT_HERE` を、Step 9.3.1 で取得したサムプリントに置き換える

**例** (サムプリントが `A1B2C3D4E5F6789012345678901234567890ABCD` の場合):
```xml
<clientcertificate>A1B2C3D4E5F6789012345678901234567890ABCD</clientcertificate>
```

**重要**: 
- `10.0.11.4` の部分は、Step 8.4 で取得した DNS Private Resolver の IP アドレスに置き換えてください
- サムプリントは大文字・小文字を区別しませんが、スペースや改行を含めないでください

6. ファイルを保存して閉じる

**参考**:
- [Azure VPN Client – optional DNS settings (Microsoft Learn)](https://learn.microsoft.com/azure/vpn-gateway/azure-vpn-client-optional-configurations-windows#dns)

#### 9.3.3 トラブルシューティング: 「クライアント証明書には発行者が含まれている必要があります」エラー

**症状**: Step 10.2 でプロファイルをインポートする際、エラーが表示される

**原因**: XML ファイルに `<clientcertificate>` セクションが含まれていないか、サムプリントが正しくない

**対処法**:
1. Step 9.3.1 でサムプリントが正しく取得できているか確認
2. Step 9.3.2 で `<clientcertificate>YOUR_THUMBPRINT_HERE</clientcertificate>` の行が追加されているか確認
3. サムプリントにスペースや改行が含まれていないか確認
4. XML ファイルを保存し、Azure VPN Client でプロファイルを再インポート

## Step 10: Azure VPN Client のインストール

Azure VPN Client をインストールして、編集した構成ファイルをインポートします。

### 10.1 Azure VPN Client のダウンロード

1. Microsoft Store から Azure VPN Client をインストール、または以下のリンクからダウンロード:
   - [Azure VPN Client (Microsoft Download Center)](https://www.microsoft.com/store/productId/9NP355QT2SQB)
   - [Azure VPN Client ダウンロード](https://aka.ms/azvpnclientdownload)

2. ダウンロードしたインストーラーを実行し、指示に従ってインストール

**所要時間**: 約2-3分

### 10.2 VPN プロファイルのインポート

1. Azure VPN Client を起動
2. 画面下部の **+** ボタン（または **インポート**）をクリック
3. **Import from File** を選択
4. Step 9.3.2 で編集した **azurevpnconfig.xml** ファイルを選択
5. インポート画面で以下の項目が正しく表示されることを確認:
   - **接続名**: vnet-internal-rag-dev
   - **VPN サーバー**: azuregateway-xxxxxxxxx.vpn.azure.com
   - **証明書の種類**: 証明書
   - **クライアント証明書**: P2SChildCert（ドロップダウンに表示されるはず）
6. **保存** をクリック

**確認**: プロファイル名（例: vnet-internal-rag-dev）が Azure VPN Client に表示されます。

**トラブルシューティング**: 
- 「クライアント証明書には発行者が含まれている必要があります」というエラーが表示される場合は、Step 9.3.3 を参照してください
- クライアント証明書のドロップダウンが空の場合は、Step 9.3.1 と 9.3.2 を再実行してください

## Step 11: VPN 接続

### 11.1 VPN 接続の開始

1. Azure VPN Client で作成したプロファイルを選択
2. **接続** ボタンをクリック
3. 証明書の選択を求められた場合、Step 4 で作成した **P2SChildCert** を選択

### 11.2 接続の確認

接続が成功したことを確認します。

**方法1: Azure VPN Client で確認**
- クライアントのステータスが「接続済み」と表示されることを確認

**方法2: PowerShell で IP アドレスを確認**

```powershell
# VPN接続時に割り当てられたIPアドレスを確認
Get-NetIPAddress | Where-Object {$_.IPAddress -like "172.16.*"} | Select-Object IPAddress, InterfaceAlias, PrefixLength
```

172.16.0.x の IP アドレスが表示されていれば接続成功です。

**方法3: NRPT で DNS 設定を確認**

OpenVPN (Azure VPN Client) では、DNS 設定は NRPT (Name Resolution Policy Table) で適用されるため、`ipconfig /all` には表示されません。以下のコマンドで確認します:

```powershell
# NRPT ポリシーを確認
Get-DnsClientNrptPolicy

# DNS Private Resolver (10.0.11.4) が GenericDNSServers に設定されていることを確認
```

**期待される出力例**:
```
Namespace                  : .blob.core.windows.net
QueryPolicy                : QueryIPv6Only
SecureNameQueryFallback    : FallbackPrivate
DirectAccessIPsecCARestrict: 
DirectAccessProxyName      : 
DirectAccessDnsServers     : 
DirectAccessEnabled        : False
DirectAccessProxyType      : NoProxy
DirectAccessQueryIPsecEncryption : 
DirectAccessQueryIPsecRequired  : False
NameServers                : 
DnsSecIPsecCARestrict      : 
DnsSecQueryIPsecEncryption : 
DnsSecQueryIPsecRequired   : False
DnsSecValidationRequired   : False
NameEncoding               : Utf8WithoutMapping
GenericDNSServers          : 10.0.11.4
```

### 11.3 Private Endpoint への接続テスト

VPN 接続と DNS 設定後、Private Endpoint への接続をテストします。

```powershell
# まずリソース名を確認
$RESOURCE_GROUP = "rg-internal-rag-dev"

# Storage Account名を取得
$STORAGE_NAME = az storage account list `
  --resource-group $RESOURCE_GROUP `
  --query "[0].name" `
  --output tsv

Write-Host "Storage Account名: $STORAGE_NAME" -ForegroundColor Green

# 1. DNS解決テスト（NRPT設定を尊重）
Write-Host "`n[1] DNS解決テスト:" -ForegroundColor Yellow
$dnsResult = Resolve-DnsName "$STORAGE_NAME.blob.core.windows.net" -Type A

# 結果を表示
$dnsResult | Format-Table -AutoSize

# プライベートIPアドレスを取得
$privateIP = ($dnsResult | Where-Object {$_.Type -eq 'A'}).IP4Address

if ($privateIP -like "10.0.*") {
    Write-Host "✅ プライベートIPアドレス ($privateIP) に正しく解決されています" -ForegroundColor Green
} else {
    Write-Host "❌ パブリックIPアドレス ($privateIP) に解決されています。DNS設定を確認してください" -ForegroundColor Red
}

# 2. 接続テスト
Write-Host "`n[2] HTTPS接続テスト:" -ForegroundColor Yellow
$connectionTest = Test-NetConnection "$STORAGE_NAME.blob.core.windows.net" -Port 443

if ($connectionTest.TcpTestSucceeded) {
    Write-Host "✅ Private Endpointへの接続に成功しました" -ForegroundColor Green
    Write-Host "   リモートアドレス: $($connectionTest.RemoteAddress)" -ForegroundColor Cyan
    Write-Host "   インターフェイス: $($connectionTest.InterfaceAlias)" -ForegroundColor Cyan
    Write-Host "   ソースアドレス: $($connectionTest.SourceAddress)" -ForegroundColor Cyan
} else {
    Write-Host "❌ Private Endpointへの接続に失敗しました" -ForegroundColor Red
}
```

**期待される結果**:
```
[1] DNS解決テスト:
Name                                    Type TTL  Section IPAddress
----                                    ---- ---  ------- ---------
stinternalragdev.blob.core.windows.net  CNAME 60  Answer  stinternalragdev.privatelink.blob.core.windows.net
stinternalragdev.privatelink.blob.co... A     10  Answer  10.0.1.4

✅ プライベートIPアドレス (10.0.1.4) に正しく解決されています

[2] HTTPS接続テスト:
✅ Private Endpointへの接続に成功しました
   リモートアドレス: 10.0.1.4
   インターフェイス: vnet-internal-rag-dev
   ソースアドレス: 172.16.0.2
```

**重要**: 
- `nslookup`コマンドでDNSサーバーを明示指定すると、WindowsのNRPT設定がバイパスされるため、正しい結果が得られません
- `Resolve-DnsName`を使用することで、NRPT設定が正しく適用されます
- `Test-NetConnection`で実際の接続が成功することを確認してください

もしパブリックIPアドレスが返る場合は、以下を確認してください:

1. **NRPT 設定の確認**:
```powershell
# NRPT ポリシーが適用されているか確認
Get-DnsClientNrptPolicy | Where-Object {$_.Namespace -like "*.blob.core.windows.net"}
```

2. **XML ファイルの DNS 設定を確認**:
   - Step 9.3 で編集した `azurevpnconfig.xml` に `<dnsservers>` が正しく記述されているか確認
   - DNS Private Resolver の IP アドレス(10.0.11.x)が正しいか確認

3. **VPN 接続を再接続**:
   - Azure VPN Client で一度切断し、再接続してみる

詳細は[トラブルシューティング](#問題3-接続はできるがリソースにアクセスできない)を参照してください。

## Step 12: リソースへのアクセス確認

VPN接続後、各リソースにアクセスできることを確認します。

**重要**: このプロジェクトで構築したリソースは、すべてパブリックアクセスが無効化されています。そのため、VPN接続なしではアクセスできません。VPN接続中であることを確認してから以下の操作を行ってください。

### 12.1 Azure Portal経由でのアクセス

VPN接続中にブラウザでAzure Portalにアクセスし、以下のリソースが操作できることを確認します:

#### Storage Account
- Azure Portal → Storage Account → コンテナ
- コンテナの作成、ファイルのアップロードが可能
- **確認方法**: 「documents」コンテナを開いてファイル一覧が表示されることを確認

#### Microsoft Foundry (Azure Machine Learning)
**注意**: Microsoft Foundryポータル (https://ml.azure.com) はパブリックエンドポイント経由でアクセスするため、パブリックアクセスが無効化されている場合は接続できません。

代わりに以下の方法でアクセスします:
- **Azure Portal**: リソースグループ → Machine Learning ワークスペース → 概要
  - モデルのデプロイ状況、エンドポイント情報などを確認可能
- **Azure CLI**: コマンドラインからワークスペース情報を取得
  ```powershell
  # ワークスペース情報の取得
  az ml workspace show --name <workspace-name> --resource-group rg-internal-rag-dev
  
  # デプロイ済みモデルの一覧
  az ml online-endpoint list --resource-group rg-internal-rag-dev --workspace-name <workspace-name>
  ```
- **Azure ML SDK/CLI**: Python SDKまたはCLIを使用してプログラム経由で操作

#### AI Search
- Azure Portal → AI Search → インデックス
- インデックスの作成、検索テストが可能
- **確認方法**: 「Search explorer」でインデックスを検索して結果が返ることを確認

#### App Service
- Azure Portal → App Service → 構成/ログストリーム
- アプリケーションの設定、ログ確認が可能
- **確認方法**: 「概要」タブでアプリケーションのURLにアクセスして応答があることを確認

### 12.2 Azure Storage Explorerでのアクセス

Azure Storage Explorerを使用してStorage Accountに接続し、ファイル操作ができることを確認します。

**手順**:
1. Azure Storage Explorerを起動
2. アカウントに接続（Azure ADでサインイン）
3. サブスクリプション → リソースグループ → Storage Account を展開
4. Blob Containers → documents を開く
5. ファイルのアップロード/ダウンロードが可能なことを確認

**注意**: VPN接続なしではStorage Accountに接続できません。接続エラーが発生する場合はVPN接続を確認してください。

### 12.3 VS Codeでのアクセス

VS CodeのAzure拡張機能から各リソースにアクセスできることを確認します。

**推奨拡張機能**:
- Azure Storage
- Azure App Service
- Azure Machine Learning

**確認方法**:
1. VS Codeを起動
2. Azure拡張機能でサインイン
3. Storage Account、App Serviceなどのリソースツリーが表示されることを確認
4. Storage Accountからファイルをアップロード/ダウンロードできることを確認

### 12.4 Azure CLIでのアクセステスト

PowerShellからAzure CLIを使用して各リソースの状態を確認します。

```powershell
$RESOURCE_GROUP = "rg-internal-rag-dev"

# Storage Accountの一覧取得
Write-Host "[Storage Account]" -ForegroundColor Yellow
az storage account list --resource-group $RESOURCE_GROUP --query "[].{Name:name, Location:location, Status:statusOfPrimary}" --output table

# Azure OpenAI Serviceの状態確認
Write-Host "`n[Azure OpenAI]" -ForegroundColor Yellow
az cognitiveservices account show `
  --resource-group $RESOURCE_GROUP `
  --name (az cognitiveservices account list --resource-group $RESOURCE_GROUP --query "[?kind=='OpenAI'].name" -o tsv) `
  --query "{Name:name, Endpoint:properties.endpoint, CustomDomain:properties.customSubDomainName, PublicAccess:properties.publicNetworkAccess}" `
  --output table

# カスタムドメインが設定されていることを確認（Private Endpoint経由でのアクセスに必須）

# デプロイ済みモデルの確認
Write-Host "`n[Deployed Models]" -ForegroundColor Yellow
$openAiName = az cognitiveservices account list --resource-group $RESOURCE_GROUP --query "[?kind=='OpenAI'].name" -o tsv
if ($openAiName) {
  az cognitiveservices account deployment list `
    --resource-group $RESOURCE_GROUP `
    --name $openAiName `
    --query "[].{Name:name, Model:properties.model.name, Version:properties.model.version, Capacity:sku.capacity}" `
    --output table
}

# AI Searchの状態確認
Write-Host "`n[AI Search]" -ForegroundColor Yellow
az search service list --resource-group $RESOURCE_GROUP --query "[].{Name:name, Status:status, ProvisioningState:provisioningState}" --output table

# App Serviceの状態確認
Write-Host "`n[App Service]" -ForegroundColor Yellow
az webapp list --resource-group $RESOURCE_GROUP --query "[].{Name:name, State:state, DefaultHostName:defaultHostName}" --output table

Write-Host "`n✅ VPN経由でリソース情報を取得できていればアクセスは正常です" -ForegroundColor Green
```

## トラブルシューティング

### 問題1: Azure VPN Client でプロファイルが表示されない

**症状**: Azure VPN Client にインポートしたプロファイルが表示されない

**対処法**:
1. `azurevpnconfig.xml` ファイルの形式が正しいか確認
2. Azure VPN Client を再起動
3. XML ファイルを再度インポート

### 問題2: 証明書エラーが発生する

**症状**: 接続時に「証明書が見つかりません」エラー

**対処法**:

証明書が正しくインストールされているか確認します。

```powershell
# 証明書の確認
Get-ChildItem -Path Cert:\CurrentUser\My | Where-Object {$_.Subject -like "*P2S*"}
```

証明書が見つからない場合は、Step 4から再実行してください。

### 問題3: 接続はできるがリソースにアクセスできない

**症状**: VPN接続済みだが、Private Endpointに到達できない

**原因**: DNS設定が正しくないため、プライベートIPアドレスに名前解決できていません。

**対処法**:

**1. DNS 解決の確認**:
```powershell
# DNS解決テスト
nslookup stinternalragdev.blob.core.windows.net
```

プライベートIPアドレス(10.0.1.x)が返らない場合は、以下を確認します。

**2. NRPT ポリシーの確認**:
```powershell
# NRPT ポリシーが適用されているか確認
Get-DnsClientNrptPolicy

# GenericDNSServers に 10.0.11.4 (DNS Private Resolver) が設定されているか確認
```

NRPT ポリシーが表示されない、または DNS サーバーが正しくない場合:
- Step 9.3 の `azurevpnconfig.xml` の編集内容を確認
- `<dnsservers>` セクションに DNS Private Resolver の IP (10.0.11.4) が正しく記述されているか確認
- VPN 接続を切断し、再接続

**3. Private DNS Zone VNet リンクの確認**:
```powershell
# Private DNS Zone VNetリンクの確認
az network private-dns link vnet list `
  --resource-group $RESOURCE_GROUP `
  --zone-name privatelink.blob.core.windows.net `
  --output table
```

VNetリンクが存在しない場合は作成します:

```powershell
az network private-dns link vnet create `
  --resource-group $RESOURCE_GROUP `
  --zone-name privatelink.blob.core.windows.net `
  --name link-to-vnet `
  --virtual-network $VNET_NAME `
  --registration-enabled false
```

**4. DNS Private Resolver の確認**:
```powershell
# DNS Private Resolver の Inbound Endpoint が正しく動作しているか確認
az dns-resolver inbound-endpoint show `
  --resource-group $RESOURCE_GROUP `
  --dns-resolver-name dnspr-internal-rag `
  --name inbound-endpoint `
  --query "{name:name, provisioningState:provisioningState, ipAddress:ipConfigurations[0].privateIpAddress}" `
  --output json
```

### 問題4: VPN Gateway作成が失敗する

**症状**: `az network vnet-gateway create` でエラーが発生

**対処法**:

デプロイ状況を確認します。

```powershell
az network vnet-gateway show `
  --resource-group $RESOURCE_GROUP `
  --name vng-internal-rag `
  --query "{name:name, provisioningState:provisioningState}"
```

失敗している場合は削除して再作成します:

```powershell
# VPN Gatewayの削除
az network vnet-gateway delete `
  --resource-group $RESOURCE_GROUP `
  --name vng-internal-rag `
  --yes

# Step 3から再実行
```

### 問題5: IPアドレスが取得できない

**症状**: 接続後も172.16.0.xのIPが割り当てられない

**対処法**:
1. VPN接続を切断
2. Windowsを再起動
3. VPN接続を再試行

## VPN接続の切断

作業終了後は、VPN接続を切断できます。

**Azure VPN Client から切断**:
1. Azure VPN Client を開く
2. 接続中のプロファイルの **切断** ボタンをクリック

## コスト管理

### VPN Gateway のコスト

- **VpnGw1 SKU**: 約 ¥4,000-5,000/月（Japan East）
- **データ転送**: 送信データに応じて課金

### コスト削減のヒント

開発中のみ使用する場合は、使用しない時間帯にVPN Gatewayを削除することでコストを削減できます。

```powershell
# VPN Gatewayの削除
az network vnet-gateway delete `
  --resource-group $RESOURCE_GROUP `
  --name vng-internal-rag `
  --yes
```

**注意**: 削除すると証明書設定も含めて再設定が必要になります（30-45分かかります）。

## 次のステップ

VPN接続が完了したら、以下の作業を進めることができます:

1. **Microsoft Foundryでモデルをデプロイ**
   - https://ml.azure.com にアクセス
   - gpt-4o-mini、Embeddingモデルをデプロイ

2. **AI Searchでインデックスを作成**
   - Azure Portal → AI Search
   - インデックス、インデクサー、データソースを設定

3. **Storage Accountにドキュメントをアップロード**
   - Azure Storage Explorer または Azure Portal
   - `documents` コンテナにファイルをアップロード

4. **App Serviceにアプリケーションをデプロイ**
   - VS Codeから直接デプロイ
   - GitHub Actionsでデプロイ

## 参考資料

- [Azure VPN Gateway について](https://learn.microsoft.com/azure/vpn-gateway/vpn-gateway-about-vpngateways)
- [ポイント対サイト VPN 接続の構成 - OpenVPN](https://learn.microsoft.com/azure/vpn-gateway/vpn-gateway-howto-openvpn)
- [Azure VPN Client - オプション設定（DNS など）](https://learn.microsoft.com/azure/vpn-gateway/azure-vpn-client-optional-configurations-windows#dns)
- [自己署名証明書の生成](https://learn.microsoft.com/azure/vpn-gateway/vpn-gateway-certificates-point-to-site)
- [Azure DNS Private Resolver](https://learn.microsoft.com/azure/dns/dns-private-resolver-overview)
- [P2S VPN + DNS Private Resolver 構成ガイド](https://charbelnemnom.com/how-to-configure-azure-point-to-site-vpn-with-dns-private-resolver/)
