#!/bin/bash

# Script auxiliar para documentar configurações de recursos do Docker Desktop
# Uso: ./document_docker_resources.sh

set -euo pipefail

# Carregar funções comuns de output
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/common_output.sh"

# Este script usa emojis, então sobrescrevemos as funções para usar emojis
print_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

print_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# Diretórios (SCRIPT_DIR já definido acima)
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
DOCS_DIR="$PROJECT_ROOT/docs/system_info"
DOCKER_CONFIG_FILE="$DOCS_DIR/docker_configuration.md"

# =============================================================================
# CABEÇALHO
# =============================================================================

echo ""
echo "╔════════════════════════════════════════════════════════════════════════╗"
echo "║  📝 DOCUMENTAÇÃO DE RECURSOS DO DOCKER DESKTOP                         ║"
echo "╚════════════════════════════════════════════════════════════════════════╝"
echo ""

# =============================================================================
# VERIFICAÇÕES INICIAIS
# =============================================================================

print_step "📋 Verificando Pré-requisitos"
echo ""

# Verificar se Docker está rodando
if ! docker info >/dev/null 2>&1; then
    print_error "Docker não está rodando!"
    print_info "Execute: open -a Docker"
    exit 1
fi

print_success "  ✓ Docker Desktop: Rodando"

# Obter versão do Docker
DOCKER_VERSION=$(docker --version | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)
print_info "  ℹ Versão: $DOCKER_VERSION"

# Obter data e hora atual
CURRENT_DATE=$(date +"%Y-%m-%d")
CURRENT_DATETIME=$(date +"%Y-%m-%d %H:%M:%S")

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

# =============================================================================
# INSTRUÇÕES
# =============================================================================

print_step "📖 Instruções"
echo ""
print_info "  Este script irá ajudá-lo a documentar as configurações de recursos."
echo ""
print_warning "  IMPORTANTE: Verifique manualmente as configurações no Docker Desktop"
echo ""
echo "  Passos (na ordem que aparecem no Docker Desktop):"
echo ""
echo "  📍 PARTE 1: Settings → General"
echo "    1. Abra Docker Desktop"
echo "    2. Vá em Settings (⚙️) → General"
echo "    3. Na seção 'Virtual Machine Options', verifique:"
echo "       • Qual é o Virtual Machine Manager (VMM) utilizado"
echo "       • Se o Rosetta está desabilitado"
echo "    4. Na seção acima da seção 'Virtual Machine Options', verifique:"
echo "       • Se o uso do Containerd está desabilitado para pull e storage de imagens"
echo ""
echo "  📍 PARTE 2: Settings → Resources"
echo "    4. Vá em Settings (⚙️) → Resources"
echo "    5. Anote os valores de:"
echo "       • CPUs alocados"
echo "       • Memória alocada (GB)"
echo "       • Disco alocado (GB)"
echo ""

# Tentar abrir Docker Desktop (macOS)
if [[ "$OSTYPE" == "darwin"* ]]; then
    print_info "  Tentando abrir Docker Desktop..."
    open -a "Docker" 2>/dev/null || print_warning "  Não foi possível abrir automaticamente"
    sleep 2
fi

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

# =============================================================================
# COLETA DE INFORMAÇÕES
# =============================================================================

print_step "📝 Coletando Informações de Recursos"
echo ""
print_info "  Vamos coletar as informações na ordem que aparecem no Docker Desktop"
echo ""

# =============================================================================
# PARTE 1: SETTINGS → GENERAL (Virtual Machine)
# =============================================================================

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
print_step "📍 PARTE 1: Settings → General → Virtual Machine Options"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

# Solicitar Virtual Machine Manager (VMM)
print_info "  Virtual Machine Manager (VMM):"
echo ""
echo "    1) Apple Virtualization framework (RECOMENDADO)"
echo "    2) Docker VMM (Beta)"
read -p "  Escolha (1 ou 2) [padrão: 1]: " VMM_MODE
VMM_MODE=${VMM_MODE:-1}
if [[ "$VMM_MODE" == "1" ]]; then
    VMM_MODE_TEXT="Apple Virtualization framework"
else
    VMM_MODE_TEXT="Docker VMM (Beta)"
fi
echo ""

# Verificar Rosetta automaticamente (macOS)
ROSETTA=""
ROSETTA_DETECTED=""
if [[ "$OSTYPE" == "darwin"* ]]; then
    echo ""
    print_step "🔍 Verificando Rosetta"
    print_info "  Processando verificação automática..."
    
    # Verificar se Rosetta está funcional
    if arch -x86_64 /usr/bin/true 2>/dev/null; then
        ROSETTA_DETECTED="funcional"
        # Verificar se Docker está usando ARM64 nativo
        DOCKER_ARCH=$(docker version --format '{{.Server.Arch}}' 2>/dev/null || echo "")
        CONTAINER_ARCH=$(docker run --rm alpine:3.19 uname -m 2>/dev/null || echo "")
        
        if [[ "$DOCKER_ARCH" == "arm64" ]] && [[ "$CONTAINER_ARCH" == "aarch64" ]]; then
            print_success "  Rosetta está ativo no sistema, mas Docker usando ARM64 nativo (ideal)"
            print_info "    Docker não está sendo afetado pelo Rosetta (ideal)"
            ROSETTA_DETECTED_STATUS="ativo_mas_nao_afeta_docker"
        else
            print_warning "  Rosetta ativo e Docker pode estar usando emulação x86_64"
            ROSETTA_DETECTED_STATUS="ativo_e_pode_afetar"
        fi
    else
        ROSETTA_DETECTED="inativo"
        print_success "  Rosetta não está ativo no sistema"
        ROSETTA_DETECTED_STATUS="inativo"
    fi
    
    echo ""
    print_info "  Confirme no Docker Desktop (Settings → General → Virtual Machine Options):"
    print_warning "  IMPORTANTE: Para comparação justa, Rosetta deve estar DESABILITADO"
    echo ""
    print_info "  Verificação automática: Rosetta está $ROSETTA_DETECTED no sistema"
    read -p "  No Docker Desktop (Settings → General), Rosetta está habilitado? (s/n) [padrão: n]: " ROSETTA_INPUT
    ROSETTA_INPUT=${ROSETTA_INPUT:-n}
    if [[ "$ROSETTA_INPUT" == "s" || "$ROSETTA_INPUT" == "S" ]]; then
        ROSETTA="Habilitado"
        print_warning "  IMPORTANTE: Rosetta habilitado pode afetar comparação justa!"
    else
        ROSETTA="Desabilitado"
        print_success "  Rosetta desabilitado (recomendado)"
    fi
    echo ""
fi

# Verificar Containerd automaticamente
echo ""
print_step "🔍 Verificando Containerd"
print_info "  Processando verificação automática..."

# Verificar se containerd está disponível
CONTAINERD_AVAILABLE=false
CONTAINERD_VERSION=""
if docker info 2>/dev/null | grep -q "containerd version"; then
    CONTAINERD_AVAILABLE=true
    CONTAINERD_VERSION=$(docker info 2>/dev/null | grep "containerd version" | sed 's/.*containerd version: //' | awk '{print $1}')
    print_success "  Containerd disponível (versão: $CONTAINERD_VERSION)"
else
    print_warning "  Containerd não encontrado nas informações do Docker"
fi

# Verificar runtime containerd
if docker info 2>/dev/null | grep -q "io.containerd.runc.v2"; then
    print_success "  Runtime containerd (io.containerd.runc.v2) disponível"
    CONTAINERD_RUNTIME_AVAILABLE=true
else
    print_warning "  Runtime containerd não encontrado"
    CONTAINERD_RUNTIME_AVAILABLE=false
fi

echo ""
print_info "  Confirme no Docker Desktop (Settings → General → Virtual Machine):"
print_info "    Procure por: 'Use containerd for pulling and storing images'"
echo ""
if [[ "$CONTAINERD_AVAILABLE" == true ]]; then
    print_info "  Verificação automática: Containerd disponível no Docker"
    read -p "  No painel do Docker Desktop, Containerd está habilitado? (s/n) [padrão: n]: " CONTAINERD_INPUT
    CONTAINERD_INPUT=${CONTAINERD_INPUT:-s}
else
    print_warning "  Verificação automática: Containerd não foi detectado"
    read -p "  No painel do Docker Desktop, Containerd está habilitado? (s/n) [padrão: n]: " CONTAINERD_INPUT
    CONTAINERD_INPUT=${CONTAINERD_INPUT:-n}
fi

if [[ "$CONTAINERD_INPUT" == "s" || "$CONTAINERD_INPUT" == "S" ]]; then
    CONTAINERD="Habilitado"
    print_success "  Containerd habilitado"
else
    CONTAINERD="Desabilitado"
    print_info "  Containerd desabilitado"
fi

# =============================================================================
# PARTE 2: SETTINGS → RESOURCES
# =============================================================================

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
print_step "📍 PARTE 2: Settings → Resources"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
print_info "  Agora vamos coletar os recursos alocados:"
echo ""

# Solicitar CPUs
read -p "CPUs alocados (ex: 12): " CPUS
if [[ -z "$CPUS" ]]; then
    print_error "CPUs não pode estar vazio!"
    exit 1
fi

# Solicitar Memória
read -p "Memória alocada em GB (ex: 8): " MEMORY
if [[ -z "$MEMORY" ]]; then
    print_error "Memória não pode estar vazia!"
    exit 1
fi

# Solicitar Disco
read -p "Disco alocado em GB (ex: 64): " DISK
if [[ -z "$DISK" ]]; then
    print_error "Disco não pode estar vazio!"
    exit 1
fi

# Obter informações do sistema para contexto
TOTAL_CPUS=$(sysctl -n hw.ncpu 2>/dev/null || echo "N/A")
TOTAL_MEMORY=$(sysctl -n hw.memsize 2>/dev/null)
if [[ "$TOTAL_MEMORY" != "N/A" && -n "$TOTAL_MEMORY" ]]; then
    TOTAL_MEMORY_GB=$((TOTAL_MEMORY / 1024 / 1024 / 1024))
else
    TOTAL_MEMORY_GB="N/A"
fi

# Criar backup do arquivo original
if [[ -f "$DOCKER_CONFIG_FILE" ]]; then
    BACKUP_FILE="${DOCKER_CONFIG_FILE}.backup.$(date +%Y%m%d_%H%M%S)"
    cp "$DOCKER_CONFIG_FILE" "$BACKUP_FILE"
    print_info "  Backup criado: $(basename "$BACKUP_FILE")"
fi

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
print_step "💾 Salvando Configurações"
print_info "  Atualizando arquivo de documentação..."
echo ""

# Ler o arquivo atual e substituir a seção de recursos
if [[ -f "$DOCKER_CONFIG_FILE" ]]; then
    # Criar arquivo temporário
    TEMP_FILE=$(mktemp)
    
    # Processar o arquivo linha por linha
    IN_RESOURCES_SECTION=false
    RESOURCES_SECTION_ENDED=false
    
    while IFS= read -r line; do
        # Detectar início da seção de recursos
        if [[ "$line" == "## Configurações de Recursos" ]]; then
            IN_RESOURCES_SECTION=true
            echo "$line" >> "$TEMP_FILE"
            echo "" >> "$TEMP_FILE"
            continue
        fi
        
        # Se estamos na seção de recursos, pular até encontrar próxima seção ou fim
        if [[ "$IN_RESOURCES_SECTION" == true ]]; then
            # Se encontrar próxima seção (##) ou fim do arquivo, parar de pular
            if [[ "$line" =~ ^##[[:space:]] ]] && [[ "$RESOURCES_SECTION_ENDED" == false ]]; then
                RESOURCES_SECTION_ENDED=true
                IN_RESOURCES_SECTION=false
                # Escrever nova seção de recursos antes da próxima seção
                cat >> "$TEMP_FILE" << EOF
### Recursos Alocados (Settings → Resources)

- **CPUs:** $CPUS cores (de $TOTAL_CPUS disponíveis no sistema)
- **Memória:** $MEMORY GB (de $TOTAL_MEMORY_GB GB disponíveis no sistema)
- **Disco:** $DISK GB
- **Virtual Machine Manager (VMM):** $VMM_MODE_TEXT
EOF
                if [[ -n "$ROSETTA" ]]; then
                    echo "- **Rosetta:** $ROSETTA (para emulação x86/amd64)" >> "$TEMP_FILE"
                fi
                echo "- **Containerd:** $CONTAINERD (para pull e storage de imagens)" >> "$TEMP_FILE"
                echo "" >> "$TEMP_FILE"
                echo "### Data da Documentação" >> "$TEMP_FILE"
                echo "" >> "$TEMP_FILE"
                echo "- **Data e Hora:** $CURRENT_DATETIME" >> "$TEMP_FILE"
                echo "- **Docker Desktop Version:** $DOCKER_VERSION" >> "$TEMP_FILE"
                if [[ "$OSTYPE" == "darwin"* ]]; then
                    MACOS_VERSION=$(sw_vers -productVersion)
                    echo "- **macOS Version:** $MACOS_VERSION" >> "$TEMP_FILE"
                fi
                echo "" >> "$TEMP_FILE"
                echo "---" >> "$TEMP_FILE"
                echo "" >> "$TEMP_FILE"
                # Continuar escrevendo a próxima seção
                echo "$line" >> "$TEMP_FILE"
                continue
            fi
            # Continuar pulando linhas da seção antiga
            continue
        fi
        
        # Escrever linha normalmente
        echo "$line" >> "$TEMP_FILE"
    done < "$DOCKER_CONFIG_FILE"
    
    # Se a seção de recursos estava no final do arquivo
    if [[ "$IN_RESOURCES_SECTION" == true && "$RESOURCES_SECTION_ENDED" == false ]]; then
        cat >> "$TEMP_FILE" << EOF

### Recursos Alocados (Settings → Resources)

- **CPUs:** $CPUS cores (de $TOTAL_CPUS disponíveis no sistema)
- **Memória:** $MEMORY GB (de $TOTAL_MEMORY_GB GB disponíveis no sistema)
- **Disco:** $DISK GB
- **Virtual Machine Manager (VMM):** $VMM_MODE_TEXT
EOF
        if [[ -n "$ROSETTA" ]]; then
            echo "- **Rosetta:** $ROSETTA (para emulação x86/amd64)" >> "$TEMP_FILE"
        fi
        echo "- **Containerd:** $CONTAINERD (para pull e storage de imagens)" >> "$TEMP_FILE"
        echo "" >> "$TEMP_FILE"
        echo "### Data da Documentação" >> "$TEMP_FILE"
        echo "" >> "$TEMP_FILE"
        echo "- **Data e Hora:** $CURRENT_DATETIME" >> "$TEMP_FILE"
        echo "- **Docker Desktop Version:** $DOCKER_VERSION" >> "$TEMP_FILE"
        if [[ "$OSTYPE" == "darwin"* ]]; then
            MACOS_VERSION=$(sw_vers -productVersion)
            echo "- **macOS Version:** $MACOS_VERSION" >> "$TEMP_FILE"
        fi
        echo "" >> "$TEMP_FILE"
    fi
    
    # Substituir arquivo original
    mv "$TEMP_FILE" "$DOCKER_CONFIG_FILE"
else
    print_error "Arquivo $DOCKER_CONFIG_FILE não encontrado!"
    exit 1
fi

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
print_success "✅ Configurações documentadas com sucesso!"
echo ""
print_step "📋 Resumo das Configurações Documentadas"
echo ""
echo "  📁 Arquivo: $(basename "$DOCKER_CONFIG_FILE")"
echo ""
echo "  📍 Settings → General → Virtual Machine:"
echo "    • VMM: $VMM_MODE_TEXT"
if [[ -n "$ROSETTA" ]]; then
    echo "    • Rosetta: $ROSETTA"
    if [[ -n "$ROSETTA_DETECTED_STATUS" ]]; then
        case "$ROSETTA_DETECTED_STATUS" in
            "ativo_mas_nao_afeta_docker")
                echo "      └─ Verificação: Rosetta ativo, mas Docker usando ARM64 nativo ✓"
                ;;
            "ativo_e_pode_afetar")
                echo "      └─ Verificação: Rosetta ativo e pode estar afetando Docker ⚠"
                ;;
            "inativo")
                echo "      └─ Verificação: Rosetta inativo no sistema ✓"
                ;;
        esac
    fi
fi
echo "    • Containerd: $CONTAINERD"
if [[ "$CONTAINERD_AVAILABLE" == true ]]; then
    echo "      └─ Verificação: Containerd disponível (versão: $CONTAINERD_VERSION)"
fi
echo ""
echo "  📍 Settings → Resources:"
echo "    • CPUs: $CPUS cores (de $TOTAL_CPUS disponíveis)"
echo "    • Memória: $MEMORY GB (de $TOTAL_MEMORY_GB GB disponíveis)"
echo "    • Disco: $DISK GB"
echo ""
echo "  📅 Data e Hora: $CURRENT_DATETIME"
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
print_info "📖 Localização: $DOCS_DIR"
echo ""

