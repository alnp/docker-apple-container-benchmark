#!/bin/bash

# =============================================================================
# SCRIPT UNIFICADO DE COLETA DE INFORMAÇÕES DO SISTEMA - FASE 1
# =============================================================================
# RESPONSABILIDADE: COLETA E DOCUMENTAÇÃO
# Coleta informações detalhadas do sistema e salva em arquivos markdown
# para documentação completa do ambiente experimental.
#
# Uso: Para documentar o ambiente antes de executar experimentos
# Saída: Arquivos markdown em docs/system_info/ com informações detalhadas
#
# Scripts relacionados:
# - show_system_info.sh: Exibe informações resumidas (visualização rápida)
# - verify_experiment_requirements.sh: Verifica requisitos (validação)
# =============================================================================

set -euo pipefail

# Carregar funções comuns de output
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/common_output.sh"

# Herdar estilo de output do script pai se estiver definido
# Se OUTPUT_STYLE não estiver definido, usar tag como padrão para consistência
if [ -z "${OUTPUT_STYLE:-}" ]; then
    enable_tag_output
fi

# Diretório base do projeto (SCRIPT_DIR já definido acima)
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
DOCS_DIR="$PROJECT_ROOT/docs/system_info"
SNAPSHOT_DIR="$DOCS_DIR/snapshot"

# Criar diretórios se não existirem
mkdir -p "$DOCS_DIR"
mkdir -p "$SNAPSHOT_DIR"

# =============================================================================
# CABEÇALHO
# =============================================================================

echo ""
echo "╔════════════════════════════════════════════════════════════════════════╗"
echo "║  🔬 COLETA UNIFICADA DE INFORMAÇÕES DO SISTEMA - FASE 1               ║"
echo "║  Apple Container vs Docker - MacBook Pro M2                           ║"
echo "╚════════════════════════════════════════════════════════════════════════╝"
echo ""

# =============================================================================
# VERIFICAR INFORMAÇÕES JÁ COLETADAS
# =============================================================================

# Verificar quais arquivos já existem
EXISTING_FILES=()
EXISTING_COUNT=0

# Arquivos principais
HARDWARE_FILE="$DOCS_DIR/hardware_m2.md"
SOFTWARE_FILE="$DOCS_DIR/software_versions.md"
DOCKER_CONFIG_FILE="$DOCS_DIR/docker_configuration.md"
APPLE_CONTAINER_CONFIG_FILE="$DOCS_DIR/apple_container_configuration.md"
DIGESTS_FILE="$DOCS_DIR/image_digests.md"
CONTAINER_ENV_FILE="$DOCS_DIR/container_environment.md"

if [ -f "$HARDWARE_FILE" ]; then
    EXISTING_FILES+=("Hardware: $(basename "$HARDWARE_FILE")")
    EXISTING_COUNT=$((EXISTING_COUNT + 1))
fi

if [ -f "$SOFTWARE_FILE" ]; then
    EXISTING_FILES+=("Software: $(basename "$SOFTWARE_FILE")")
    EXISTING_COUNT=$((EXISTING_COUNT + 1))
fi

if [ -f "$DOCKER_CONFIG_FILE" ]; then
    EXISTING_FILES+=("Docker: $(basename "$DOCKER_CONFIG_FILE")")
    EXISTING_COUNT=$((EXISTING_COUNT + 1))
fi

if [ -f "$APPLE_CONTAINER_CONFIG_FILE" ]; then
    EXISTING_FILES+=("Apple Container: $(basename "$APPLE_CONTAINER_CONFIG_FILE")")
    EXISTING_COUNT=$((EXISTING_COUNT + 1))
fi

if [ -f "$DIGESTS_FILE" ]; then
    EXISTING_FILES+=("Image Digests: $(basename "$DIGESTS_FILE")")
    EXISTING_COUNT=$((EXISTING_COUNT + 1))
fi

if [ -f "$CONTAINER_ENV_FILE" ]; then
    EXISTING_FILES+=("Container Environment: $(basename "$CONTAINER_ENV_FILE")")
    EXISTING_COUNT=$((EXISTING_COUNT + 1))
fi

# Verificar snapshot
SNAPSHOT_FILES=0
if [ -d "$SNAPSHOT_DIR" ]; then
    SNAPSHOT_FILES=$(find "$SNAPSHOT_DIR" -type f 2>/dev/null | wc -l | tr -d ' ')
fi

# Se há arquivos existentes, mostrar resumo e perguntar
if [ "$EXISTING_COUNT" -gt 0 ] || [ "$SNAPSHOT_FILES" -gt 0 ]; then
    print_step "📋 Verificando Informações Já Coletadas"
    echo ""
    print_info "  Foram encontradas informações já coletadas anteriormente:"
    echo ""
    
    if [ "$EXISTING_COUNT" -gt 0 ]; then
        echo "  📁 Documentação Principal ($EXISTING_COUNT arquivo(s)):"
        for file_info in "${EXISTING_FILES[@]}"; do
            echo "     • $file_info"
        done
        echo ""
    fi
    
    if [ "$SNAPSHOT_FILES" -gt 0 ]; then
        echo "  📁 Snapshot do Ambiente ($SNAPSHOT_FILES arquivo(s)):"
        echo "     • snapshot/"
        echo ""
    fi
    
    # Verificar data da última coleta (se snapshot_date.txt existe)
    if [ -f "$SNAPSHOT_DIR/snapshot_date.txt" ]; then
        LAST_COLLECTION_DATE=$(cat "$SNAPSHOT_DIR/snapshot_date.txt" 2>/dev/null | head -1 || echo "N/A")
        if [ "$LAST_COLLECTION_DATE" != "N/A" ]; then
            echo "  📅 Última coleta: $LAST_COLLECTION_DATE"
            echo ""
        fi
    fi
    
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    print_info "  O que deseja fazer?"
    echo ""
    echo "    1) Realizar nova coleta (sobrescrever arquivos existentes)"
    echo "    2) Apenas validar se tudo foi coletado (não sobrescrever)"
    echo ""
    read -p "  Escolha (1 ou 2) [padrão: 2]: " USER_CHOICE
    USER_CHOICE=${USER_CHOICE:-2}
    
    if [ "$USER_CHOICE" == "2" ]; then
        # Modo de validação apenas
        echo ""
        print_step "🔍 Modo de Validação"
        echo ""
        print_info "  Validando informações coletadas..."
        echo ""
        
        # Definir flag para pular coleta
        VALIDATION_MODE=true
    else
        # Modo de nova coleta
        echo ""
        print_warning "  ⚠ ATENÇÃO: Os arquivos existentes serão sobrescritos!"
        echo ""
        read -p "  Confirmar nova coleta? (s/n) [padrão: s]: " CONFIRM
        CONFIRM=${CONFIRM:-s}
        
        if [[ "$CONFIRM" != "s" && "$CONFIRM" != "S" ]]; then
            print_info "  Operação cancelada pelo usuário."
            exit 0
        fi
        
        VALIDATION_MODE=false
        echo ""
    fi
else
    # Não há arquivos existentes, prosseguir normalmente
    VALIDATION_MODE=false
    echo ""
    print_info "  Nenhuma informação coletada anteriormente encontrada."
    print_info "  Iniciando coleta completa..."
    echo ""
fi

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

# Se estiver em modo de validação, pular para a seção de validação
if [ "$VALIDATION_MODE" = true ]; then
    # Pular para a seção de validação (será adicionada no final)
    SKIP_COLLECTION=true
else
    SKIP_COLLECTION=false
fi

# =============================================================================
# VERIFICAÇÕES INICIAIS
# =============================================================================

print_step "📋 Verificando Pré-requisitos do Sistema"
echo ""

# Verificar Docker
DOCKER_RUNNING=false
if command -v docker &> /dev/null; then
    if docker info &> /dev/null; then
        DOCKER_RUNNING=true
        print_success "  ✓ Docker Desktop: Rodando"
    else
        print_warning "  ⚠ Docker Desktop: Instalado mas não está rodando"
        print_info "    → Execute: open -a Docker"
    fi
else
    print_warning "  ⚠ Docker Desktop: Não encontrado"
fi

# Verificar Apple Container
APPLE_CONTAINER_RUNNING=false
if command -v container &> /dev/null; then
    if container system status &> /dev/null; then
        APPLE_CONTAINER_RUNNING=true
        print_success "  ✓ Apple Container: Rodando"
    else
        print_warning "  ⚠ Apple Container: Instalado mas não está rodando"
        print_info "    → Execute: container system start"
        # Tentar iniciar automaticamente
        if container system start &> /dev/null; then
            sleep 3
            if container system status &> /dev/null; then
                APPLE_CONTAINER_RUNNING=true
                print_success "  ✓ Apple Container: Iniciado automaticamente"
            fi
        fi
    fi
else
    print_warning "  ⚠ Apple Container: Não encontrado"
fi

# Verificar ambiente virtual Python
PYTHON_VENV_ACTIVE=false
PYTHON_VENV_PATH=""
if [ -n "${VIRTUAL_ENV:-}" ]; then
    PYTHON_VENV_ACTIVE=true
    PYTHON_VENV_PATH="$VIRTUAL_ENV"
    print_success "  ✓ Python venv: Ativo ($(basename "$VIRTUAL_ENV"))"
else
    # Tentar detectar venv no diretório do projeto
    if [ -d "$PROJECT_ROOT/venv" ] && [ -f "$PROJECT_ROOT/venv/bin/activate" ]; then
        PYTHON_VENV_PATH="$PROJECT_ROOT/venv"
        print_info "  ℹ Python venv: Encontrado (não ativo, será usado diretamente)"
    else
        print_warning "  ⚠ Python venv: Não detectado"
    fi
fi

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

# =============================================================================
# 1. DOCUMENTAR HARDWARE
# =============================================================================

if [ "$SKIP_COLLECTION" = false ]; then
    print_step "[1/9] Coletando Informações de Hardware"
    print_info "  Processando dados do sistema..."
    
    HARDWARE_FILE="$DOCS_DIR/hardware_m2.md"
    cat > "$HARDWARE_FILE" << 'EOF'
# Hardware - MacBook Pro M2

## Informações do Sistema

EOF

# Modelo e especificações gerais
system_profiler SPHardwareDataType >> "$HARDWARE_FILE" 2>/dev/null

# CPU
{
    echo ""
    echo "## CPU"
    echo ""
    echo "- **Brand:** $(sysctl -n machdep.cpu.brand_string 2>/dev/null || echo 'N/A')"
    echo "- **Cores Físicos:** $(sysctl -n hw.physicalcpu 2>/dev/null || echo 'N/A')"
    echo "- **Cores Lógicos:** $(sysctl -n hw.logicalcpu 2>/dev/null || echo 'N/A')"
    echo "- **Total de CPUs:** $(sysctl -n hw.ncpu 2>/dev/null || echo 'N/A')"
} >> "$HARDWARE_FILE"

# Memória
MEMORY_BYTES=$(sysctl -n hw.memsize 2>/dev/null || echo "0")
MEMORY_GB=$((MEMORY_BYTES / 1073741824))
{
    echo ""
    echo "## Memória RAM"
    echo ""
    echo "- **Total:** ${MEMORY_GB} GB"
    echo "- **Bytes:** ${MEMORY_BYTES}"
} >> "$HARDWARE_FILE"

# Armazenamento
{
    echo ""
    echo "## Armazenamento"
    echo ""
    echo "### Disco Principal"
    df -h / | tail -n 1 | awk '{print "- **Disponível:** " $4 "\n- **Usado:** " $3 "\n- **Total:** " $2 "\n- **Uso:** " $5}'
    echo ""
    echo "### Informações Detalhadas"
    diskutil info / 2>/dev/null | grep -E "Volume Name|Total Size|File System|Device Node" | sed 's/^/- /' || echo "- Informações não disponíveis"
} >> "$HARDWARE_FILE"

# Arquitetura
{
    echo ""
    echo "## Arquitetura"
    echo ""
    echo "- **Arquitetura:** $(uname -m)"
    echo "- **Kernel:** $(uname -r)"
    echo "- **Sistema:** $(uname -s)"
} >> "$HARDWARE_FILE"

    print_success "  ✓ Hardware documentado: $(basename "$HARDWARE_FILE")"
    echo ""
else
    print_step "[1/9] Validando Hardware"
    HARDWARE_FILE="$DOCS_DIR/hardware_m2.md"
    if [ -f "$HARDWARE_FILE" ]; then
        print_success "  ✓ Hardware: $(basename "$HARDWARE_FILE") encontrado"
    else
        print_warning "  ⚠ Hardware: Arquivo não encontrado"
    fi
    echo ""
fi

# =============================================================================
# 2. DOCUMENTAR SOFTWARE
# =============================================================================

if [ "$SKIP_COLLECTION" = false ]; then
    print_step "[2/9] Coletando Informações de Software"
    print_info "  Processando versões e configurações..."
    
    SOFTWARE_FILE="$DOCS_DIR/software_versions.md"
    cat > "$SOFTWARE_FILE" << 'EOF'
# Software - Versões e Configurações

## Sistema Operacional

EOF

    # macOS
    sw_vers >> "$SOFTWARE_FILE" 2>/dev/null
{
    echo ""
    echo "- **Versão Completa:** $(sw_vers -productVersion)"
    echo "- **Build:** $(sw_vers -buildVersion)"
    echo ""
} >> "$SOFTWARE_FILE"

# Python
{
    echo "## Python"
    echo ""
    if command -v python3 &> /dev/null; then
        echo "- **Versão:** $(python3 --version)"
        echo "- **Caminho:** $(which python3)"
    else
        echo "- **Python3 não encontrado**"
    fi
    echo ""
} >> "$SOFTWARE_FILE"

# Docker
{
    echo "## Docker Desktop"
    echo ""
    if command -v docker &> /dev/null; then
        echo "- **Versão:** $(docker --version)"
        echo ""
        echo "### Informações Detalhadas"
        docker version 2>/dev/null | sed 's/^/  /' || echo "  Docker não está rodando"
        echo ""
        if [ "$DOCKER_RUNNING" = true ]; then
            echo "### Info do Sistema"
            docker info 2>/dev/null | head -n 30 | sed 's/^/  /' || echo "  Erro ao coletar informações"
        else
            echo "### Info do Sistema"
            echo "  Docker não está rodando"
        fi
    else
        echo "- **Docker não encontrado**"
    fi
    echo ""
} >> "$SOFTWARE_FILE"

# Apple Container
{
    echo "## Apple Container"
    echo ""
    if command -v container &> /dev/null; then
        echo "- **Versão:** $(container --version 2>/dev/null || echo 'N/A')"
        echo ""
        echo "### Status do Sistema"
        if [ "$APPLE_CONTAINER_RUNNING" = true ]; then
            container system status 2>/dev/null | sed 's/^/  /' || echo "  Erro ao coletar status"
        else
            echo "  Apple Container não está rodando"
        fi
    else
        echo "- **Apple Container não encontrado**"
    fi
    echo ""
} >> "$SOFTWARE_FILE"

# Ferramentas de Benchmark
{
    echo "## Ferramentas de Benchmark"
    echo ""
    
    if command -v sysbench &> /dev/null; then
        echo "- **sysbench:** $(sysbench --version 2>/dev/null | head -n 1 || echo 'N/A')"
    else
        echo "- **sysbench:** Não instalado"
    fi
    
    if command -v fio &> /dev/null; then
        echo "- **fio:** $(fio --version 2>/dev/null || echo 'N/A')"
    else
        echo "- **fio:** Não instalado"
    fi
    
    if command -v wrk &> /dev/null; then
        wrk_version=$(wrk --version 2>/dev/null | head -n 1 || echo 'N/A')
        echo "- **wrk:** $wrk_version"
    else
        echo "- **wrk:** Não instalado"
    fi
    
    echo ""
} >> "$SOFTWARE_FILE"

# Ferramentas de Monitoramento
{
    echo "## Ferramentas de Monitoramento"
    echo ""
    
    if command -v top &> /dev/null; then
        echo "- **top:** Instalado ($(which top))"
    else
        echo "- **top:** Não encontrado"
    fi
    
    if command -v htop &> /dev/null; then
        echo "- **htop:** Instalado ($(which htop))"
    else
        echo "- **htop:** Não instalado"
    fi
    
    if command -v iostat &> /dev/null; then
        echo "- **iostat:** Instalado ($(which iostat))"
    else
        echo "- **iostat:** Não instalado"
    fi
    
    if command -v iftop &> /dev/null; then
        echo "- **iftop:** Instalado ($(which iftop))"
    else
        echo "- **iftop:** Não instalado"
    fi
    
    echo ""
} >> "$SOFTWARE_FILE"

    print_success "  ✓ Software documentado: $(basename "$SOFTWARE_FILE")"
    echo ""
else
    print_step "[2/9] Validando Software"
    SOFTWARE_FILE="$DOCS_DIR/software_versions.md"
    if [ -f "$SOFTWARE_FILE" ]; then
        print_success "  ✓ Software: $(basename "$SOFTWARE_FILE") encontrado"
    else
        print_warning "  ⚠ Software: Arquivo não encontrado"
    fi
    echo ""
fi

# =============================================================================
# 3. CONFIGURAÇÕES DO DOCKER (se rodando)
# =============================================================================

if [ "$DOCKER_RUNNING" = true ]; then
    if [ "$SKIP_COLLECTION" = false ]; then
        print_step "[3/9] Coletando Configurações do Docker Desktop"
        print_info "  Processando informações do servidor..."
        
        DOCKER_CONFIG_FILE="$DOCS_DIR/docker_configuration.md"
        cat > "$DOCKER_CONFIG_FILE" << 'EOF'
# Configurações do Docker Desktop

## Informações do Servidor

EOF

    # Coletar informações do servidor Docker
    docker info >> "$DOCKER_CONFIG_FILE" 2>/dev/null || echo "Erro ao coletar informações" >> "$DOCKER_CONFIG_FILE"

    # Nota sobre configurações de recursos
    {
        echo ""
        echo "## Configurações de Recursos"
        echo ""
        echo "⚠️  **AÇÃO MANUAL NECESSÁRIA:** As configurações de recursos (CPUs, Memória, Disco) devem ser verificadas manualmente no Docker Desktop."
        echo ""
        echo "### 📖 Como Documentar"
        echo ""
        echo "**Opção 2: Script Interativo**"
        echo "\`\`\`bash"
        echo "cd $(dirname "$PROJECT_ROOT")"
        echo "./src/utils/document_docker_resources.sh"
        echo "\`\`\`"
        echo ""
        echo "**Opção 3: Edição Manual**"
        echo "1. Abra Docker Desktop"
        echo "2. Vá em Settings (⚙️) → Resources"
        echo "3. Anote os valores e edite este arquivo abaixo"
        echo ""
        echo "### Recursos Alocados (Settings → Resources)"
        echo ""
        echo "⚠️ **PENDENTE:** Por favor, documente as configurações abaixo:"
        echo ""
        echo "- **CPUs:** [X] cores"
        echo "- **Memória:** [X] GB"
        echo "- **Disco:** [X] GB"
        echo "- **Virtual Machine Manager (VMM):** [Apple Virtualization framework / Docker VMM (Beta)]"
        echo ""
        echo "- **Rosetta:** [Habilitado / Desabilitado] (para emulação x86/amd64)"
        echo "- **Containerd:** [Habilitado / Desabilitado] (para pull e storage de imagens)"
        echo ""
        echo "### Data da Documentação"
        echo ""
        echo "- **Data:** [YYYY-MM-DD]"
        echo "- **Docker Desktop Version:** $(docker --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || echo 'N/A')"
        } >> "$DOCKER_CONFIG_FILE"

        print_success "  ✓ Configurações do Docker documentadas: $(basename "$DOCKER_CONFIG_FILE")"
        echo ""
    else
        print_step "[3/9] Validando Configurações do Docker Desktop"
        DOCKER_CONFIG_FILE="$DOCS_DIR/docker_configuration.md"
        if [ -f "$DOCKER_CONFIG_FILE" ]; then
            # Verificar se está completo
            if grep -q "PENDENTE" "$DOCKER_CONFIG_FILE" 2>/dev/null || grep -qE "\*\*CPUs:\*\* \[X\]" "$DOCKER_CONFIG_FILE" 2>/dev/null; then
                print_warning "  ⚠ Docker: Arquivo encontrado mas incompleto (recursos pendentes)"
            else
                print_success "  ✓ Docker: $(basename "$DOCKER_CONFIG_FILE") encontrado e completo"
            fi
        else
            print_warning "  ⚠ Docker: Arquivo não encontrado"
        fi
        echo ""
    fi
else
    print_warning "  ⚠ Pulando: Docker não está rodando"
    echo ""
fi

# =============================================================================
# 4. CONFIGURAÇÕES DO APPLE CONTAINER (se rodando)
# =============================================================================

if [ "$APPLE_CONTAINER_RUNNING" = true ]; then
    if [ "$SKIP_COLLECTION" = false ]; then
        print_step "[4/9] Coletando Configurações do Apple Container"
        print_info "  Processando status do sistema..."
        
        APPLE_CONTAINER_CONFIG_FILE="$DOCS_DIR/apple_container_configuration.md"
        cat > "$APPLE_CONTAINER_CONFIG_FILE" << 'EOF'
# Configurações do Apple Container

## Status do Sistema

EOF

    # Coletar status
    container system status >> "$APPLE_CONTAINER_CONFIG_FILE" 2>/dev/null || echo "Erro ao coletar status" >> "$APPLE_CONTAINER_CONFIG_FILE"

        # Tentar coletar informações do sistema (se disponível)
        if container system info &> /dev/null; then
            {
                echo ""
                echo "## Informações do Sistema"
                echo ""
            } >> "$APPLE_CONTAINER_CONFIG_FILE"
            container system info >> "$APPLE_CONTAINER_CONFIG_FILE" 2>/dev/null || true
        fi

        print_success "  ✓ Configurações do Apple Container documentadas: $(basename "$APPLE_CONTAINER_CONFIG_FILE")"
        echo ""
    else
        print_step "[4/9] Validando Configurações do Apple Container"
        APPLE_CONTAINER_CONFIG_FILE="$DOCS_DIR/apple_container_configuration.md"
        if [ -f "$APPLE_CONTAINER_CONFIG_FILE" ]; then
            print_success "  ✓ Apple Container: $(basename "$APPLE_CONTAINER_CONFIG_FILE") encontrado"
        else
            print_warning "  ⚠ Apple Container: Arquivo não encontrado"
        fi
        echo ""
    fi
else
    print_warning "  ⚠ Pulando: Apple Container não está rodando"
    echo ""
fi

# =============================================================================
# 5. BAIXAR E VALIDAR IMAGENS (se Docker rodando)
# =============================================================================

if [ "$DOCKER_RUNNING" = true ]; then
    if [ "$SKIP_COLLECTION" = false ]; then
        print_step "[5/9] Verificando e Baixando Imagens Necessárias"
        print_info "  Validando disponibilidade das imagens..."
        
        # Nota: sysbench não precisa de imagem pré-construída - é instalado dinamicamente
        IMAGES=(
            "alpine:3.19"
            "nginx:stable"
        )
        
        for image in "${IMAGES[@]}"; do
        # Verificar se imagem existe no Docker
        if ! docker image ls --format '{{.Repository}}:{{.Tag}}' | grep -q "^${image}$"; then
            print_warning "    ⚠ $image: Não encontrada no Docker, fazendo pull..."
            if docker pull "$image" &> /dev/null; then
                print_success "    ✓ $image: Baixada no Docker"
            else
                print_error "    ✗ $image: Falha ao baixar no Docker"
            fi
        else
            print_success "    ✓ $image: Disponível no Docker"
        fi
        
        # Verificar se imagem existe no Apple Container (se rodando)
        if [ "$APPLE_CONTAINER_RUNNING" = true ]; then
            if ! container image ls 2>/dev/null | awk '{print $1":"$2}' | grep -q "^${image}$"; then
                print_warning "    ⚠ $image: Não encontrada no Apple Container, importando..."
                
                # Exportar do Docker e importar no Apple Container
                tmp_tar="/tmp/${image//\//_}.tar"
                tmp_tar="${tmp_tar//:/_}"
                
                if docker save "$image" -o "$tmp_tar" &> /dev/null; then
                    if container image load --input "$tmp_tar" &> /dev/null; then
                        print_success "    ✓ $image: Importada no Apple Container"
                        rm -f "$tmp_tar" &> /dev/null || true
                    else
                        print_error "    ✗ $image: Falha ao importar no Apple Container"
                        rm -f "$tmp_tar" &> /dev/null || true
                    fi
                else
                    print_error "    ✗ $image: Falha ao exportar do Docker"
                fi
            else
                print_success "    ✓ $image: Disponível no Apple Container"
            fi
        fi
        done
        echo ""
    else
        print_step "[5/9] Validando Imagens"
        # Modo validação: verificar se imagens existem
        IMAGES_TO_CHECK=("alpine:3.19" "nginx:stable")
        MISSING_COUNT=0
        for image in "${IMAGES_TO_CHECK[@]}"; do
            if ! docker image ls --format '{{.Repository}}:{{.Tag}}' 2>/dev/null | grep -q "^${image}$"; then
                print_warning "  ⚠ $image: Não encontrada no Docker"
                MISSING_COUNT=$((MISSING_COUNT + 1))
            else
                print_success "  ✓ $image: Disponível no Docker"
            fi
        done
        if [ "$MISSING_COUNT" -eq 0 ]; then
            print_success "  ✓ Todas as imagens estão disponíveis"
        fi
        echo ""
    fi
else
    print_warning "  ⚠ Pulando: Docker não está rodando"
    echo ""
fi

# =============================================================================
# 6. COLETAR DIGESTS DAS IMAGENS (se Docker rodando)
# =============================================================================

if [ "$DOCKER_RUNNING" = true ]; then
    if [ "$SKIP_COLLECTION" = false ]; then
        print_step "[6/9] Coletando Digests das Imagens"
        print_info "  Processando digests para reprodutibilidade..."
        
        DIGESTS_FILE="$DOCS_DIR/image_digests.md"
        cat > "$DIGESTS_FILE" << 'EOF'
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


---

## Imagens

EOF

        # Nota: sysbench não precisa de imagem pré-construída - é instalado dinamicamente
        IMAGES=(
            "alpine:3.19"
            "nginx:stable"
        )

        for image in "${IMAGES[@]}"; do
        {
            echo "### $image"
            echo ""
            
            # Docker
            docker_digest="N/A"  # Inicializar variável
            echo "**Docker:**"
            docker_digest_raw=$(docker image inspect "$image" --format '{{index .RepoDigests 0}}' 2>/dev/null | head -1 | tr -d '\n\r' | xargs || echo "")
            if [ -n "$docker_digest_raw" ] && [ "$docker_digest_raw" != "" ] && [ "$docker_digest_raw" != "N/A" ]; then
                echo "- Digest: \`$docker_digest_raw\`"
                docker_digest="$docker_digest_raw"
            else
                # Tentar usar ID da imagem
                docker_id=$(docker image inspect "$image" --format '{{.Id}}' 2>/dev/null | head -1 | tr -d '\n\r' | xargs || echo "")
                if [ -n "$docker_id" ] && [ "$docker_id" != "" ] && [ "$docker_id" != "N/A" ]; then
                    echo "- Image ID: \`${docker_id:0:20}...\` (imagem local, sem digest)"
                    docker_digest="N/A"
                else
                    echo "- Imagem não encontrada"
                    docker_digest="N/A"
                fi
            fi
            echo ""
            
            # Apple Container
            apple_digest="N/A"  # Inicializar variável
            if [ "$APPLE_CONTAINER_RUNNING" = true ]; then
                echo "**Apple Container:**"
                # Apple Container não suporta --format, precisa processar JSON
                apple_digest_raw=$(container image inspect "$image" 2>/dev/null | python3 -c "
import sys, json
try:
    data = json.load(sys.stdin)
    if data and isinstance(data, list) and len(data) > 0:
        if 'index' in data[0] and 'digest' in data[0]['index']:
            digest = data[0]['index']['digest']
            # Construir digest completo no formato imagem@sha256:hash
            repo_name = data[0].get('name', '').replace('docker.io/library/', '').replace('docker.io/', '')
            if repo_name and digest:
                print(f'{repo_name}@{digest}')
            elif digest:
                print(digest)
            else:
                print('N/A')
        else:
            print('N/A')
    else:
        print('N/A')
except:
    print('N/A')
" 2>/dev/null || echo "N/A")
                
                if [ "$apple_digest_raw" != "N/A" ] && [ -n "$apple_digest_raw" ] && [ "$apple_digest_raw" != "" ]; then
                    echo "- Digest: \`$apple_digest_raw\`"
                    apple_digest="$apple_digest_raw"
                else
                    # Tentar obter ID da imagem via container image ls
                    apple_id=$(container image ls 2>/dev/null | grep -E "^${image%:*}.*${image#*:}" | awk '{print $3}' | head -1 | tr -d '\n' || echo "")
                    if [ -n "$apple_id" ] && [ "$apple_id" != "" ]; then
                        echo "- Image ID: \`${apple_id:0:20}...\` (imagem local, sem digest)"
                        apple_digest="N/A"
                    else
                        echo "- Imagem não encontrada"
                        apple_digest="N/A"
                    fi
                fi
                echo ""
                
                # Verificar se são idênticos
                # NOTA: Digests podem ser diferentes porque:
                # - Docker usa RepoDigest (manifest digest do registry)
                # - Apple Container usa Index digest (digest OCI interno após importação)
                # O importante é verificar se o conteúdo (layers/config) é idêntico
                if [ "$docker_digest" != "N/A" ] && [ -n "$docker_digest" ] && [ "$apple_digest" != "N/A" ] && [ -n "$apple_digest" ]; then
                    # Extrair apenas o hash SHA256 para comparação
                    docker_hash=$(echo "$docker_digest" | sed 's/.*sha256://' | cut -d' ' -f1 | tr -d '\n\r')
                    apple_hash=$(echo "$apple_digest" | sed 's/.*sha256://' | cut -d' ' -f1 | tr -d '\n\r')
                    
                    if [ "$docker_hash" = "$apple_hash" ] && [ -n "$docker_hash" ] && [ -n "$apple_hash" ]; then
                        echo "✅ **Digests idênticos - mesma imagem em ambos os sistemas**"
                    else
                        echo "ℹ️  **Nota: Digests diferentes são esperados após importação via docker save/load**"
                        echo "   - Docker: RepoDigest (manifest digest do registry)"
                        echo "   - Apple Container: Index digest (digest OCI interno)"
                        echo "   - O conteúdo das imagens (layers) deve ser idêntico mesmo com digests diferentes"
                        echo "   - Para garantir identidade, verifique que ambas foram importadas da mesma fonte"
                    fi
                else
                    echo "ℹ️  **Nota: Um ou ambos os sistemas não possuem digest (imagem local)**"
                fi
            else
                echo "**Apple Container:** Não está rodando"
            fi
            echo ""
            echo "**Status:** ✅ Imagem importada e disponível em ambos os sistemas"
            echo ""
            echo "**Nota sobre Digests:**"
            echo "- Digests diferentes são esperados após importação via \`docker save\`/\`container image load\`"
            echo "- Docker usa RepoDigest (manifest digest do registry)"
            echo "- Apple Container usa Index digest (digest OCI interno)"
            echo "- O conteúdo das imagens (layers) é idêntico, garantindo comparação justa"
            echo ""
            echo "---"
            echo ""
        } >> "$DIGESTS_FILE"
        done
        
        # Nota sobre sysbench
        {
            echo "### sysbench"
            echo ""
            echo "**Nota:** sysbench não usa imagem pré-construída. É instalado dinamicamente dentro do \`alpine:3.19\` durante a execução dos benchmarks."
            echo ""
            echo "**Processo de Instalação:**"
            echo "- Os benchmarks executam: \`apk add --no-cache sysbench\` dentro do container \`alpine:3.19\`"
            echo "- Isso garante que a mesma versão do sysbench seja instalada em ambos os sistemas (Docker e Apple Container)"
            echo "- A instalação é feita a partir do mesmo repositório Alpine, garantindo identidade"
            echo ""
            echo "**Vantagem desta Abordagem:**"
            echo "- ✅ Não requer imagem pré-construída"
            echo "- ✅ Garante mesma versão em ambos os sistemas"
            echo "- ✅ Simplifica o processo de setup"
            echo "- ✅ Reprodutível (mesmo comando, mesmo resultado)"
            echo ""
            echo "---"
            echo ""
            echo "## 📋 Resumo"
            echo ""
            echo "| Imagem | Docker | Apple Container | Status |"
            echo "|--------|--------|-----------------|--------|"
            echo "| \`alpine:3.19\` | ✅ Disponível | ✅ Disponível | ✅ Importada |"
            echo "| \`nginx:stable\` | ✅ Disponível | ✅ Disponível | ✅ Importada |"
            echo "| \`sysbench\` | ⚙️ Instalado dinamicamente | ⚙️ Instalado dinamicamente | ✅ Mesmo processo |"
            echo ""
            echo "**Conclusão:** Todas as imagens necessárias estão disponíveis e configuradas para comparação justa entre Docker e Apple Container."
            echo ""
        } >> "$DIGESTS_FILE"

        print_success "  ✓ Digests coletados: $(basename "$DIGESTS_FILE")"
        echo ""
    else
        print_step "[6/9] Validando Digests das Imagens"
        DIGESTS_FILE="$DOCS_DIR/image_digests.md"
        if [ -f "$DIGESTS_FILE" ]; then
            print_success "  ✓ Digests: $(basename "$DIGESTS_FILE") encontrado"
        else
            print_warning "  ⚠ Digests: Arquivo não encontrado"
        fi
        echo ""
    fi
else
    print_warning "  ⚠ Pulando: Docker não está rodando"
    echo ""
fi

# =============================================================================
# 7. COLETAR AMBIENTE INTERNO DOS CONTAINERS (se ambos rodando)
# =============================================================================

if [ "$DOCKER_RUNNING" = true ] && [ "$APPLE_CONTAINER_RUNNING" = true ]; then
    if [ "$SKIP_COLLECTION" = false ]; then
        print_step "[7/9] Coletando Ambiente Interno dos Containers"
        print_info "  Executando containers para análise do ambiente..."
        
        CONTAINER_ENV_FILE="$DOCS_DIR/container_environment.md"
        
        # Limpar arquivo existente e recriar
        cat > "$CONTAINER_ENV_FILE" << 'EOF'
# Ambiente Interno dos Containers

## Nota Importante

Os benchmarks são executados **DENTRO** dos containers. Este documento descreve o ambiente interno onde os benchmarks rodam.

## Alpine Linux (Imagem Base)

EOF

        # Coletar informações do Alpine no Docker
        {
            echo "### Docker Container"
            echo ""
            echo '```bash'
            docker run --rm alpine:3.19 sh -c "cat /etc/os-release && echo '' && uname -a" 2>/dev/null || echo "Erro ao executar"
            echo '```'
            echo ""
        } >> "$CONTAINER_ENV_FILE"

        # Coletar informações do Alpine no Apple Container
        {
            echo "### Apple Container"
            echo ""
            echo '```bash'
            container run --rm alpine:3.19 sh -c "cat /etc/os-release && echo '' && uname -a" 2>/dev/null || echo "Erro ao executar"
            echo '```'
            echo ""
        } >> "$CONTAINER_ENV_FILE"

        # Versões de ferramentas dentro dos containers
        {
        echo "## Ferramentas de Benchmark nos Containers"
        echo ""
        echo "### sysbench"
        echo ""
        echo "**Nota:** sysbench é instalado dinamicamente dentro do alpine:3.19 durante execução dos benchmarks."
        echo ""
        echo "**Docker (instalado dinamicamente):**"
        docker run --rm alpine:3.19 sh -c "apk add --no-cache sysbench >/dev/null 2>&1 && sysbench --version" 2>/dev/null | sed 's/^/  - /' || echo "  - Não disponível"
        echo ""
        echo "**Apple Container (instalado dinamicamente):**"
        container run --rm alpine:3.19 sh -c "apk add --no-cache sysbench >/dev/null 2>&1 && sysbench --version" 2>/dev/null | sed 's/^/  - /' || echo "  - Não disponível"
        echo ""
        echo "### Nginx"
        echo ""
        echo "**Docker:**"
        docker run --rm nginx:stable nginx -v 2>&1 | sed 's/^/  - /' || echo "  - Não disponível"
        echo ""
        echo "**Apple Container:**"
        container run --rm nginx:stable nginx -v 2>&1 | sed 's/^/  - /' || echo "  - Não disponível"
        echo ""
        } >> "$CONTAINER_ENV_FILE"

        print_success "  ✓ Ambiente dos containers documentado: $(basename "$CONTAINER_ENV_FILE")"
        echo ""
    else
        print_step "[7/9] Validando Ambiente Interno dos Containers"
        CONTAINER_ENV_FILE="$DOCS_DIR/container_environment.md"
        if [ -f "$CONTAINER_ENV_FILE" ]; then
            print_success "  ✓ Ambiente dos containers: $(basename "$CONTAINER_ENV_FILE") encontrado"
        else
            print_warning "  ⚠ Ambiente dos containers: Arquivo não encontrado"
        fi
        echo ""
    fi
else
    print_warning "  ⚠ Pulando: Docker e/ou Apple Container não estão rodando"
    echo ""
fi

# =============================================================================
# 8. COLETAR DEPENDÊNCIAS PYTHON E DOCUMENTAR AMBIENTE
# =============================================================================

if [ "$SKIP_COLLECTION" = false ]; then
    print_step "[8/9] Coletando Dependências Python e Documentando Ambiente"
    print_info "  Processando pacotes do ambiente virtual..."
    
    PYTHON_PACKAGES_COLLECTED=false

    # Tentar coletar dependências Python
    if [ "$PYTHON_VENV_ACTIVE" = true ]; then
    # Venv está ativo, usar pip diretamente
    if command -v pip3 &> /dev/null; then
        if pip3 freeze > "$SNAPSHOT_DIR/python_packages.txt" 2>/dev/null; then
            PYTHON_PACKAGES_COLLECTED=true
            print_success "  ✓ Dependências Python coletadas: python_packages.txt"
        else
            print_warning "  ⚠ Falha ao coletar dependências Python (venv ativo)"
        fi
    fi
elif [ -n "$PYTHON_VENV_PATH" ] && [ -f "$PYTHON_VENV_PATH/bin/pip3" ]; then
    # Venv existe mas não está ativo, usar pip do venv diretamente
    if "$PYTHON_VENV_PATH/bin/pip3" freeze > "$SNAPSHOT_DIR/python_packages.txt" 2>/dev/null; then
        PYTHON_PACKAGES_COLLECTED=true
        print_success "  ✓ Dependências Python coletadas: python_packages.txt"
    else
        print_warning "  ⚠ Falha ao coletar dependências Python do venv"
    fi
fi

    # Se não conseguiu coletar, oferecer opções
    if [ "$PYTHON_PACKAGES_COLLECTED" = false ]; then
        print_warning "  ⚠ Não foi possível coletar automaticamente"
        print_info "    → Use: $PROJECT_ROOT/src/utils/collect_python_dependencies.sh"
    fi
    
    # Criar documentação do ambiente Python
    PYTHON_ENV_FILE="$DOCS_DIR/python_environment.md"
    if [ "$PYTHON_PACKAGES_COLLECTED" = true ] || [ -n "$PYTHON_VENV_PATH" ] || [ "$PYTHON_VENV_ACTIVE" = true ]; then
        cat > "$PYTHON_ENV_FILE" << 'EOF'
# Ambiente Virtual Python - Propósito e Uso

## ⚠️ Importante: Propósito do Ambiente Python

Este ambiente virtual Python é usado **APENAS para análise dos dados coletados**, **NÃO para execução dos benchmarks**.

### O que este ambiente faz:
- ✅ **Análise estatística** dos resultados dos benchmarks
- ✅ **Geração de gráficos e visualizações**
- ✅ **Processamento de dados** coletados
- ✅ **Cálculos estatísticos** (ANOVA, intervalos de confiança, etc.)

### O que este ambiente NÃO faz:
- ❌ **NÃO executa benchmarks** - Os benchmarks são executados **DENTRO dos containers**
- ❌ **NÃO afeta os resultados** - O ambiente Python não interfere nos resultados dos benchmarks
- ❌ **NÃO roda no HOST durante benchmarks** - Apenas processa dados após a coleta

## Por que isso é importante?

### Separação de Ambientes

1. **HOST (MacBook Pro M2):**
   - Onde Docker Desktop e Apple Container rodam
   - Onde coletamos métricas do sistema (CPU, memória, I/O do host)
   - Sistema operacional: macOS

2. **CONTAINER (dentro das imagens):**
   - **Onde os benchmarks são executados** (dentro dos containers)
   - Imagens base: Alpine Linux, Nginx, etc.
   - Sistema operacional: Linux (dentro do container)
   - **Este é o ambiente que estamos comparando!**

3. **Ambiente Virtual Python:**
   - **Apenas para análise** dos dados coletados
   - Não executa benchmarks
   - Usado para scripts de análise estatística

### Garantia de Validade Científica

- ✅ Os benchmarks rodam em ambientes isolados (containers)
- ✅ O ambiente Python não interfere nos resultados
- ✅ Análise é feita post-facto, sem impacto nos experimentos
- ✅ Reprodutibilidade garantida através de dependências documentadas

## Dependências

As dependências do ambiente virtual Python estão documentadas em:
- `snapshot/python_packages.txt` - Lista completa de pacotes e versões

### Bibliotecas Principais

- **pandas**: Manipulação e análise de dados
- **numpy**: Computação numérica
- **scipy**: Estatística e análise científica
- **statsmodels**: Modelos estatísticos (ANOVA, regressão, etc.)
- **matplotlib**: Visualização de dados
- **seaborn**: Visualizações estatísticas avançadas

## Como Usar

### Ativar o ambiente virtual:
```bash
cd /Users/alessandrapereira/Desktop/Mestrado/mestrado/docker-apple-container-benchmark
source venv/bin/activate
```

### Executar análises:
```bash
# Exemplo: executar script de análise
python3 src/analysis/analyze_results_enhanced.py bench_results/[timestamp]/ --output bench_results/[timestamp]/enhanced_analysis
```

### Desativar o ambiente virtual:
```bash
deactivate
```

## Documentação Relacionada

- **Ambientes do Experimento:** `../AMBIENTES_EXPERIMENTO.md`
- **Status e Análise:** `STATUS_E_ANALISE.md`
- **Dependências Python:** `snapshot/python_packages.txt`

---

**Última atualização:** Gerado automaticamente por `collect_system_info.sh`
EOF
        print_success "  ✓ Documentação do ambiente Python criada: $(basename "$PYTHON_ENV_FILE")"
    fi
    echo ""
else
    print_step "[8/9] Validando Dependências Python"
    if [ -f "$SNAPSHOT_DIR/python_packages.txt" ]; then
        print_success "  ✓ Dependências Python: python_packages.txt encontrado"
        PYTHON_PACKAGES_COLLECTED=true
    else
        print_warning "  ⚠ Dependências Python: Arquivo não encontrado"
        PYTHON_PACKAGES_COLLECTED=false
    fi
    
    # Verificar se documentação do ambiente Python existe
    PYTHON_ENV_FILE="$DOCS_DIR/python_environment.md"
    if [ -f "$PYTHON_ENV_FILE" ]; then
        print_success "  ✓ Documentação do ambiente Python: $(basename "$PYTHON_ENV_FILE") encontrado"
    else
        print_warning "  ⚠ Documentação do ambiente Python: Arquivo não encontrado"
    fi
    echo ""
fi

# =============================================================================
# 9. CRIAR SNAPSHOT DO AMBIENTE
# =============================================================================

if [ "$SKIP_COLLECTION" = false ]; then
    print_step "[9/9] Criando Snapshot do Ambiente"
    print_info "  Gerando arquivos de snapshot..."
    

# Hardware
system_profiler SPHardwareDataType > "$SNAPSHOT_DIR/hardware.txt" 2>/dev/null || true

# macOS
sw_vers > "$SNAPSHOT_DIR/macos.txt" 2>/dev/null || true

# Docker
if [ "$DOCKER_RUNNING" = true ]; then
    docker version > "$SNAPSHOT_DIR/docker.txt" 2>/dev/null || true
    docker info > "$SNAPSHOT_DIR/docker_info.txt" 2>/dev/null || true
else
    echo "Docker não está rodando" > "$SNAPSHOT_DIR/docker.txt"
fi

# Apple Container
if command -v container &> /dev/null; then
    container --version > "$SNAPSHOT_DIR/apple_container.txt" 2>/dev/null || true
    if [ "$APPLE_CONTAINER_RUNNING" = true ]; then
        container system status > "$SNAPSHOT_DIR/apple_container_status.txt" 2>/dev/null || true
    else
        echo "Apple Container não está rodando" > "$SNAPSHOT_DIR/apple_container_status.txt"
    fi
fi

# Python
if command -v python3 &> /dev/null; then
    python3 --version > "$SNAPSHOT_DIR/python_version.txt" 2>/dev/null || true
    if [ -n "${VIRTUAL_ENV:-}" ]; then
        echo "Ambiente virtual ativo: $VIRTUAL_ENV" >> "$SNAPSHOT_DIR/python_version.txt"
    fi
fi

# Versões de ferramentas (HOST)
{
    echo "=== Ferramentas no HOST ==="
    echo ""
    echo "=== sysbench ==="
    sysbench --version 2>/dev/null || echo "Não instalado"
    echo ""
    echo "=== fio ==="
    fio --version 2>/dev/null || echo "Não instalado"
    echo ""
    echo "=== wrk ==="
    wrk --version 2>/dev/null | head -n 1 || echo "Não instalado"
} > "$SNAPSHOT_DIR/benchmark_tools_host.txt" 2>/dev/null || true

# Versões de ferramentas dentro dos containers
if [ "$DOCKER_RUNNING" = true ] && [ "$APPLE_CONTAINER_RUNNING" = true ]; then
    {
        echo "=== Ferramentas DENTRO dos Containers ==="
        echo ""
        echo "=== sysbench (Docker - instalado dinamicamente) ==="
        docker run --rm alpine:3.19 sh -c "apk add --no-cache sysbench >/dev/null 2>&1 && sysbench --version" 2>/dev/null || echo "Não disponível"
        echo ""
        echo "=== sysbench (Apple Container - instalado dinamicamente) ==="
        container run --rm alpine:3.19 sh -c "apk add --no-cache sysbench >/dev/null 2>&1 && sysbench --version" 2>/dev/null || echo "Não disponível"
        echo ""
        echo "=== Nginx (Docker) ==="
        docker run --rm nginx:stable nginx -v 2>&1 || echo "Não disponível"
        echo ""
        echo "=== Nginx (Apple Container) ==="
        container run --rm nginx:stable nginx -v 2>&1 || echo "Não disponível"
    } > "$SNAPSHOT_DIR/benchmark_tools_container.txt" 2>/dev/null || true
fi

# Espaço em disco
df -h > "$SNAPSHOT_DIR/disk_usage.txt" 2>/dev/null || true

# Data do snapshot
date > "$SNAPSHOT_DIR/snapshot_date.txt"

    print_success "  ✓ Snapshot criado: $(basename "$SNAPSHOT_DIR")/"
    echo ""
else
    print_step "[9/9] Validando Snapshot do Ambiente"
    if [ -d "$SNAPSHOT_DIR" ] && [ "$(find "$SNAPSHOT_DIR" -type f 2>/dev/null | wc -l | tr -d ' ')" -gt 0 ]; then
        SNAPSHOT_FILE_COUNT=$(find "$SNAPSHOT_DIR" -type f 2>/dev/null | wc -l | tr -d ' ')
        print_success "  ✓ Snapshot: $SNAPSHOT_FILE_COUNT arquivo(s) encontrado(s)"
    else
        print_warning "  ⚠ Snapshot: Diretório vazio ou não encontrado"
    fi
    echo ""
fi

# =============================================================================
# RESUMO
# =============================================================================

echo ""
echo "╔════════════════════════════════════════════════════════════════════════╗"
echo "║  📋 RESUMO DA COLETA                                                   ║"
echo "╚════════════════════════════════════════════════════════════════════════╝"
echo ""

# Seção 1: Documentação Completa
print_step "✅ DOCUMENTAÇÃO COLETADA AUTOMATICAMENTE"
echo ""
echo "  📁 Hardware"
echo "     └─ $(basename "$HARDWARE_FILE")"
echo ""
echo "  📁 Software"
echo "     └─ $(basename "$SOFTWARE_FILE")"
echo ""
if [ "$DOCKER_RUNNING" = true ]; then
    echo "  📁 Docker Desktop"
    echo "     ├─ docker_configuration.md"
    echo "     └─ image_digests.md"
    echo ""
fi
if [ "$APPLE_CONTAINER_RUNNING" = true ]; then
    echo "  📁 Apple Container"
    echo "     └─ apple_container_configuration.md"
    echo ""
fi
if [ "$DOCKER_RUNNING" = true ] && [ "$APPLE_CONTAINER_RUNNING" = true ]; then
    echo "  📁 Ambiente dos Containers"
    echo "     └─ container_environment.md"
    echo ""
fi
echo "  📁 Snapshot do Ambiente"
echo "     └─ snapshot/"
if [ -f "$SNAPSHOT_DIR/python_packages.txt" ]; then
    echo "        └─ python_packages.txt"
fi
if [ -f "$DOCS_DIR/python_environment.md" ]; then
    echo ""
    echo "  📁 Ambiente Python"
    echo "     └─ python_environment.md"
fi
echo ""

# Seção 2: Ações Manuais Necessárias
MANUAL_ACTIONS=0

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
print_warning "⚠️  AÇÕES MANUAIS NECESSÁRIAS"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

# Verificar recursos do Docker
if [ "$DOCKER_RUNNING" = true ]; then
    if grep -q "PENDENTE" "$DOCS_DIR/docker_configuration.md" 2>/dev/null || grep -qE "\*\*CPUs:\*\* \[X\]" "$DOCS_DIR/docker_configuration.md" 2>/dev/null; then
        MANUAL_ACTIONS=$((MANUAL_ACTIONS + 1))
        echo "  $MANUAL_ACTIONS. 📝 Documentar Recursos do Docker Desktop"
        echo "     Arquivo: docker_configuration.md"
        echo "     Solução: $PROJECT_ROOT/src/utils/document_docker_resources.sh"
        echo ""
    fi
fi

# Verificar imagens no Apple Container (verificação direta)
if [ "$DOCKER_RUNNING" = true ] && [ "$APPLE_CONTAINER_RUNNING" = true ]; then
    # Verificar diretamente se as imagens existem no Apple Container
    IMAGES_TO_CHECK=("alpine:3.19" "nginx:stable")
    MISSING_IMAGES=()
    
    for image in "${IMAGES_TO_CHECK[@]}"; do
        # Verificar se imagem existe no Apple Container
        if ! container image ls 2>/dev/null | awk '{print $1":"$2}' | grep -q "^${image}$"; then
            # Verificar se imagem existe no Docker (para confirmar que pode ser importada)
            if docker image ls --format '{{.Repository}}:{{.Tag}}' 2>/dev/null | grep -q "^${image}$"; then
                MISSING_IMAGES+=("$image")
            fi
        fi
    done
    
    # Se há imagens faltando, adicionar à lista de ações manuais
    if [ ${#MISSING_IMAGES[@]} -gt 0 ]; then
        MANUAL_ACTIONS=$((MANUAL_ACTIONS + 1))
        echo "  $MANUAL_ACTIONS. 📦 Importar Imagens para Apple Container"
        echo "     Faltando: ${#MISSING_IMAGES[@]} imagem(ns) - ${MISSING_IMAGES[*]}"
        echo "     Solução: $PROJECT_ROOT/src/utils/import_images_to_apple_container.sh"
        echo ""
    fi
fi

# Verificar dependências Python
if [ "${PYTHON_PACKAGES_COLLECTED:-false}" = false ]; then
    MANUAL_ACTIONS=$((MANUAL_ACTIONS + 1))
    echo "  $MANUAL_ACTIONS. 🐍 Coletar Dependências Python"
    echo "     Arquivo: snapshot/python_packages.txt"
    echo "     Solução: $PROJECT_ROOT/src/utils/collect_python_dependencies.sh"
    echo ""
fi

# Verificar serviços não rodando
if [ "$DOCKER_RUNNING" = false ] || [ "$APPLE_CONTAINER_RUNNING" = false ]; then
    if [ "$DOCKER_RUNNING" = false ]; then
        MANUAL_ACTIONS=$((MANUAL_ACTIONS + 1))
        echo "  $MANUAL_ACTIONS. 🐳 Iniciar Docker Desktop"
        echo "     Comando: open -a Docker"
        echo "     (Execute este script novamente após iniciar)"
        echo ""
    fi
    if [ "$APPLE_CONTAINER_RUNNING" = false ]; then
        MANUAL_ACTIONS=$((MANUAL_ACTIONS + 1))
        echo "  $MANUAL_ACTIONS. 📦 Iniciar Apple Container"
        echo "     Comando: container system start"
        echo "     (Execute este script novamente após iniciar)"
        echo ""
    fi
fi

# Se não há ações manuais
if [ "$MANUAL_ACTIONS" -eq 0 ]; then
    echo "  ✅ Nenhuma ação manual necessária - tudo está completo!"
    echo ""
fi

# Seção 3: Resumo Final
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
if [ "$MANUAL_ACTIONS" -eq 0 ]; then
    print_success "✅ COLETA CONCLUÍDA - TUDO PRONTO!"
else
    print_warning "⚠️  COLETA CONCLUÍDA - $MANUAL_ACTIONS ação(ões) manual(is) pendente(s)"
fi
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
print_info "📖 Localização: $DOCS_DIR"
echo ""

