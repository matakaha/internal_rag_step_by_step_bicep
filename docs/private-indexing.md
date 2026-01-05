# プライベートインデックス構成ガイド

このガイドでは、Azure AI SearchがShared Private Linkを使用してStorage Accountに安全にアクセスし、閉域環境でドキュメントをインデックス化する方法を説明します。

## 概要

閉域環境でのインデックス作成には以下の要素が必要です：

1. **Shared Private Link**: AI SearchからStorage Accountへのプライベート接続
2. **Managed Identity**: AI SearchがStorage Accountにアクセスするための認証
3. **RBAC**: 適切な権限の付与

## アーキテクチャ

```
[AI Search Service]
    |
    | (Shared Private Link)
    v
[Storage Account] <-- [Private Endpoint] --> [VNet]
    |
    v
[Blob Container: documents]
```

## Shared Private Linkの設定

### 1. Shared Private Linkの作成

Bicepテンプレート (`step4-search.bicep`) では自動的に作成されますが、手動で作成する場合：

```bash
SEARCH_NAME="ragclosed-dev-search"
STORAGE_ID="/subscriptions/.../resourceGroups/.../providers/Microsoft.Storage/storageAccounts/ragcloseddevst"

az search shared-private-link-resource create \
  --resource-group rg-rag-closed-dev \
  --service-name $SEARCH_NAME \
  --name storage-spl \
  --group-id blob \
  --resource-id $STORAGE_ID \
  --request-message "Shared Private Link for AI Search indexing"
```

### 2. 接続の承認

Shared Private Linkは作成後、Storage Account側で承認が必要です。

#### Azure Portalから承認

1. Azure Portalで対象のStorage Accountを開く
2. **ネットワーク** > **プライベートエンドポイント接続** に移動
3. 保留中の接続を見つける（`storage-spl` という名前）
4. **承認** をクリック

#### Azure CLIから承認

```bash
STORAGE_NAME="ragcloseddevst"

# 保留中の接続を確認
az network private-endpoint-connection list \
  --name $STORAGE_NAME \
  --resource-group rg-rag-closed-dev \
  --type Microsoft.Storage/storageAccounts

# 接続を承認
PENDING_CONNECTION_ID=$(az network private-endpoint-connection list \
  --name $STORAGE_NAME \
  --resource-group rg-rag-closed-dev \
  --type Microsoft.Storage/storageAccounts \
  --query "[?properties.privateLinkServiceConnectionState.status=='Pending'].id" -o tsv)

az network private-endpoint-connection approve \
  --id $PENDING_CONNECTION_ID \
  --description "Approved for AI Search indexing"
```

### 3. 接続状態の確認

```bash
az search shared-private-link-resource show \
  --resource-group rg-rag-closed-dev \
  --service-name $SEARCH_NAME \
  --name storage-spl \
  --query "{Name:name, Status:properties.status, State:properties.provisioningState}"
```

**期待される出力**:
- `Status`: "Approved"
- `State`: "Succeeded"

## RBACの設定

### AI SearchのManaged Identityに権限を付与

Bicepテンプレートでは自動的に設定されますが、手動で設定する場合：

```bash
# AI SearchのManaged Identity Principal IDを取得
SEARCH_IDENTITY=$(az search service show \
  --resource-group rg-rag-closed-dev \
  --name $SEARCH_NAME \
  --query identity.principalId -o tsv)

# Storage Blob Data Readerロールを付与
STORAGE_ID=$(az storage account show \
  --resource-group rg-rag-closed-dev \
  --name $STORAGE_NAME \
  --query id -o tsv)

az role assignment create \
  --assignee $SEARCH_IDENTITY \
  --role "Storage Blob Data Reader" \
  --scope $STORAGE_ID
```

### 確認

```bash
az role assignment list \
  --assignee $SEARCH_IDENTITY \
  --all \
  --output table
```

## インデックスの作成

### 1. データソースの作成

Managed Identityを使用してStorage Accountに接続するデータソースを作成します。

```bash
SEARCH_ENDPOINT="https://${SEARCH_NAME}.search.windows.net"
SEARCH_KEY=$(az search admin-key show \
  --resource-group rg-rag-closed-dev \
  --service-name $SEARCH_NAME \
  --query primaryKey -o tsv)

# データソース定義JSON
cat > datasource.json << EOF
{
  "name": "ragdocs-datasource",
  "type": "azureblob",
  "credentials": {
    "connectionString": null
  },
  "container": {
    "name": "documents"
  },
  "dataChangeDetectionPolicy": {
    "@odata.type": "#Microsoft.Azure.Search.HighWaterMarkChangeDetectionPolicy",
    "highWaterMarkColumnName": "_ts"
  },
  "identity": {
    "@odata.type": "#Microsoft.Azure.Search.DataUserAssignedIdentity"
  }
}
EOF

# データソースの作成
curl -X PUT \
  "$SEARCH_ENDPOINT/datasources/ragdocs-datasource?api-version=2023-11-01" \
  -H "Content-Type: application/json" \
  -H "api-key: $SEARCH_KEY" \
  -d @datasource.json
```

### 2. インデックスの作成

ベクトル検索対応のインデックスを作成します。

```bash
cat > index.json << EOF
{
  "name": "ragdocs-index",
  "fields": [
    {
      "name": "id",
      "type": "Edm.String",
      "key": true,
      "searchable": false,
      "filterable": false,
      "sortable": false,
      "facetable": false
    },
    {
      "name": "content",
      "type": "Edm.String",
      "searchable": true,
      "filterable": false,
      "sortable": false,
      "facetable": false
    },
    {
      "name": "metadata_storage_name",
      "type": "Edm.String",
      "searchable": true,
      "filterable": true,
      "sortable": true,
      "facetable": false
    },
    {
      "name": "metadata_storage_path",
      "type": "Edm.String",
      "searchable": false,
      "filterable": true,
      "sortable": false,
      "facetable": false
    },
    {
      "name": "contentVector",
      "type": "Collection(Edm.Single)",
      "searchable": true,
      "filterable": false,
      "sortable": false,
      "facetable": false,
      "dimensions": 1536,
      "vectorSearchProfile": "vector-profile"
    }
  ],
  "vectorSearch": {
    "algorithms": [
      {
        "name": "vector-algorithm",
        "kind": "hnsw",
        "hnswParameters": {
          "metric": "cosine",
          "m": 4,
          "efConstruction": 400,
          "efSearch": 500
        }
      }
    ],
    "profiles": [
      {
        "name": "vector-profile",
        "algorithm": "vector-algorithm"
      }
    ]
  },
  "semantic": {
    "configurations": [
      {
        "name": "semantic-config",
        "prioritizedFields": {
          "contentFields": [
            {
              "fieldName": "content"
            }
          ]
        }
      }
    ]
  }
}
EOF

curl -X PUT \
  "$SEARCH_ENDPOINT/indexes/ragdocs-index?api-version=2023-11-01" \
  -H "Content-Type: application/json" \
  -H "api-key: $SEARCH_KEY" \
  -d @index.json
```

### 3. スキルセットの作成（ベクトル化）

OpenAIを使用してドキュメントをベクトル化するスキルセットを作成します。

```bash
OPENAI_NAME="ragclosed-dev-openai"
OPENAI_ENDPOINT="https://${OPENAI_NAME}.openai.azure.com/"

cat > skillset.json << EOF
{
  "name": "ragdocs-skillset",
  "description": "Skillset for document vectorization",
  "skills": [
    {
      "@odata.type": "#Microsoft.Skills.Text.SplitSkill",
      "name": "text-splitter",
      "context": "/document",
      "textSplitMode": "pages",
      "maximumPageLength": 2000,
      "pageOverlapLength": 200,
      "inputs": [
        {
          "name": "text",
          "source": "/document/content"
        }
      ],
      "outputs": [
        {
          "name": "textItems",
          "targetName": "pages"
        }
      ]
    },
    {
      "@odata.type": "#Microsoft.Skills.Text.AzureOpenAIEmbeddingSkill",
      "name": "vectorizer",
      "context": "/document/pages/*",
      "resourceUri": "$OPENAI_ENDPOINT",
      "deploymentId": "text-embedding-ada-002",
      "inputs": [
        {
          "name": "text",
          "source": "/document/pages/*"
        }
      ],
      "outputs": [
        {
          "name": "embedding",
          "targetName": "vector"
        }
      ],
      "authIdentity": {
        "@odata.type": "#Microsoft.Azure.Search.DataUserAssignedIdentity"
      }
    }
  ]
}
EOF

curl -X PUT \
  "$SEARCH_ENDPOINT/skillsets/ragdocs-skillset?api-version=2023-11-01" \
  -H "Content-Type: application/json" \
  -H "api-key: $SEARCH_KEY" \
  -d @skillset.json
```

### 4. インデクサーの作成

```bash
cat > indexer.json << EOF
{
  "name": "ragdocs-indexer",
  "dataSourceName": "ragdocs-datasource",
  "targetIndexName": "ragdocs-index",
  "skillsetName": "ragdocs-skillset",
  "parameters": {
    "batchSize": 10,
    "maxFailedItems": 0,
    "maxFailedItemsPerBatch": 0,
    "configuration": {
      "dataToExtract": "contentAndMetadata",
      "parsingMode": "default",
      "imageAction": "none"
    }
  },
  "fieldMappings": [
    {
      "sourceFieldName": "metadata_storage_path",
      "targetFieldName": "id",
      "mappingFunction": {
        "name": "base64Encode"
      }
    },
    {
      "sourceFieldName": "metadata_storage_name",
      "targetFieldName": "metadata_storage_name"
    }
  ],
  "outputFieldMappings": [
    {
      "sourceFieldName": "/document/pages/*/vector",
      "targetFieldName": "contentVector"
    }
  ]
}
EOF

curl -X PUT \
  "$SEARCH_ENDPOINT/indexers/ragdocs-indexer?api-version=2023-11-01" \
  -H "Content-Type: application/json" \
  -H "api-key: $SEARCH_KEY" \
  -d @indexer.json
```

### 5. インデクサーの実行

```bash
curl -X POST \
  "$SEARCH_ENDPOINT/indexers/ragdocs-indexer/run?api-version=2023-11-01" \
  -H "api-key: $SEARCH_KEY"
```

### 6. インデクサーのステータス確認

```bash
curl -X GET \
  "$SEARCH_ENDPOINT/indexers/ragdocs-indexer/status?api-version=2023-11-01" \
  -H "api-key: $SEARCH_KEY"
```

## 検索のテスト

### ベクトル検索

```bash
cat > search.json << EOF
{
  "search": "*",
  "vectorQueries": [
    {
      "vector": [0.1, 0.2, ...],  // クエリのベクトル表現
      "k": 5,
      "fields": "contentVector"
    }
  ],
  "select": "id,content,metadata_storage_name"
}
EOF

curl -X POST \
  "$SEARCH_ENDPOINT/indexes/ragdocs-index/docs/search?api-version=2023-11-01" \
  -H "Content-Type: application/json" \
  -H "api-key: $SEARCH_KEY" \
  -d @search.json
```

### ハイブリッド検索（テキスト + ベクトル）

```bash
cat > hybrid-search.json << EOF
{
  "search": "RAGとは何か",
  "vectorQueries": [
    {
      "vector": [0.1, 0.2, ...],
      "k": 5,
      "fields": "contentVector"
    }
  ],
  "select": "id,content,metadata_storage_name",
  "top": 5
}
EOF

curl -X POST \
  "$SEARCH_ENDPOINT/indexes/ragdocs-index/docs/search?api-version=2023-11-01" \
  -H "Content-Type: application/json" \
  -H "api-key: $SEARCH_KEY" \
  -d @hybrid-search.json
```

## トラブルシューティング

### Shared Private Linkが承認待ちのまま

**症状**: Shared Private Linkのステータスが "Pending" のまま

**解決方法**:
1. Storage Accountのネットワーク設定を確認
2. プライベートエンドポイント接続を手動で承認

### インデクサーが失敗する

**症状**: インデクサーのステータスが "Failed"

**確認ポイント**:
1. AI SearchのManaged IdentityにStorage Blob Data Readerロールが付与されているか
2. Shared Private Linkが承認済みか
3. OpenAIへの接続が可能か

```bash
# インデクサーのエラー詳細を確認
curl -X GET \
  "$SEARCH_ENDPOINT/indexers/ragdocs-indexer/status?api-version=2023-11-01" \
  -H "api-key: $SEARCH_KEY" | jq '.lastResult.errors'
```

### ベクトル化が失敗する

**症状**: スキルセットのベクトル化ステップでエラー

**確認ポイント**:
1. OpenAI ServiceへのShared Private Linkが承認済みか
2. AI SearchのManaged IdentityにCognitive Services OpenAI Userロールが付与されているか
3. OpenAIのデプロイメント名が正しいか

## 参考情報

- [Azure AI Search - Shared Private Link](https://learn.microsoft.com/azure/search/search-indexer-howto-access-private)
- [Azure AI Search - Vector Search](https://learn.microsoft.com/azure/search/vector-search-overview)
- [Azure OpenAI Embedding Skill](https://learn.microsoft.com/azure/search/cognitive-search-skill-azure-openai-embedding)
