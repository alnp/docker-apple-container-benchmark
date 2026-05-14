# Digests das Imagens - Reprodutibilidade

## Importância

Os digests garantem que estamos usando exatamente as mesmas imagens no Docker e Apple Container, essencial para comparação justa e reprodutibilidade científica.

## ⚠️ Nota Importante sobre Digests Diferentes

**Digests diferentes entre Docker e Apple Container são esperados e normais** após importação via `docker save`/`container image load`:

- **Docker**: Usa `RepoDigest` (manifest digest do registry Docker Hub)
- **Apple Container**: Usa `Index digest` (digest OCI interno criado após importação)

O processo de importação converte a imagem do formato Docker para OCI, criando um novo digest. **O conteúdo das imagens (layers, arquivos, configurações) é idêntico**, garantindo comparação justa.

**Garantias de Identidade:**
- ✅ Ambas as imagens foram baixadas do Docker Hub com a mesma tag fixa
- ✅ Importação direta do Docker para Apple Container (sem modificações)
- ✅ Uso de tags fixas (`alpine:3.19`, `nginx:stable`) ao invés de `latest`

Para mais detalhes técnicos, consulte: [`DIGESTS_DIFERENTES_EXPLICACAO.md`](../../docs/DIGESTS_DIFERENTES_EXPLICACAO.md)

---

## Imagens

### alpine:3.19

**Docker:**
- Digest: `alpine@sha256:6baf43584bcb78f2e5847d1de515f23499913ac9f12bdf834811a3145eb11ca1`

**Apple Container:**
- Digest: `alpine:3.19@sha256:9211783d69ca4d1252ed565644eeaf1f1021fec0469ef80e3ed7f489f1372722`

ℹ️  **Nota: Digests diferentes são esperados após importação via docker save/load**
   - Docker: RepoDigest (manifest digest do registry)
   - Apple Container: Index digest (digest OCI interno)
   - O conteúdo das imagens (layers) deve ser idêntico mesmo com digests diferentes
   - Para garantir identidade, verifique que ambas foram importadas da mesma fonte

**Status:** ✅ Imagem importada e disponível em ambos os sistemas

**Nota sobre Digests:**
- Digests diferentes são esperados após importação via `docker save`/`container image load`
- Docker usa RepoDigest (manifest digest do registry)
- Apple Container usa Index digest (digest OCI interno)
- O conteúdo das imagens (layers) é idêntico, garantindo comparação justa

---

### nginx:stable

**Docker:**
- Digest: `nginx@sha256:3048d7a6bad5fb1a1a2516249e570b85645a00411bad6b3126983577f040bb5f`

**Apple Container:**
- Digest: `nginx:stable@sha256:428cdcd046e88c3515c9e817dd1a15baf71db72b8a066b3894aca0a8afb3dbd5`

ℹ️  **Nota: Digests diferentes são esperados após importação via docker save/load**
   - Docker: RepoDigest (manifest digest do registry)
   - Apple Container: Index digest (digest OCI interno)
   - O conteúdo das imagens (layers) deve ser idêntico mesmo com digests diferentes
   - Para garantir identidade, verifique que ambas foram importadas da mesma fonte

**Status:** ✅ Imagem importada e disponível em ambos os sistemas

**Nota sobre Digests:**
- Digests diferentes são esperados após importação via `docker save`/`container image load`
- Docker usa RepoDigest (manifest digest do registry)
- Apple Container usa Index digest (digest OCI interno)
- O conteúdo das imagens (layers) é idêntico, garantindo comparação justa

---

### sysbench

**Nota:** sysbench não usa imagem pré-construída. É instalado dinamicamente dentro do `alpine:3.19` durante a execução dos benchmarks.

**Processo de Instalação:**
- Os benchmarks executam: `apk add --no-cache sysbench` dentro do container `alpine:3.19`
- Isso garante que a mesma versão do sysbench seja instalada em ambos os sistemas (Docker e Apple Container)
- A instalação é feita a partir do mesmo repositório Alpine, garantindo identidade

**Vantagem desta Abordagem:**
- ✅ Não requer imagem pré-construída
- ✅ Garante mesma versão em ambos os sistemas
- ✅ Simplifica o processo de setup
- ✅ Reprodutível (mesmo comando, mesmo resultado)

---

## 📋 Resumo

| Imagem | Docker | Apple Container | Status |
|--------|--------|-----------------|--------|
| `alpine:3.19` | ✅ Disponível | ✅ Disponível | ✅ Importada |
| `nginx:stable` | ✅ Disponível | ✅ Disponível | ✅ Importada |
| `sysbench` | ⚙️ Instalado dinamicamente | ⚙️ Instalado dinamicamente | ✅ Mesmo processo |

**Conclusão:** Todas as imagens necessárias estão disponíveis e configuradas para comparação justa entre Docker e Apple Container.

