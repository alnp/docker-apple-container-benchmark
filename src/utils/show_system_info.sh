#!/bin/bash

# =============================================================================
# SCRIPT DE EXIBIÇÃO RÁPIDA DE INFORMAÇÕES DO SISTEMA
# =============================================================================
# Exibe informações resumidas do sistema de forma rápida e legível
# Uso: Para visualização rápida (ex: opção 11 do menu)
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

print_step "Informações do Sistema"
echo ""

# =============================================================================
# INFORMAÇÕES BÁSICAS DO SISTEMA
# =============================================================================
print_info "Sistema Operacional:"
echo "  Sistema: $(uname -s) $(uname -r)"
echo "  Arquitetura: $(uname -m)"
echo "  macOS: $(sw_vers -productVersion)"
echo "  Build: $(sw_vers -buildVersion)"
echo ""

# =============================================================================
# HARDWARE
# =============================================================================
print_info "Hardware:"
CPU_BRAND=$(sysctl -n machdep.cpu.brand_string 2>/dev/null || echo "N/A")
CPU_PHYSICAL=$(sysctl -n hw.physicalcpu 2>/dev/null || echo "N/A")
CPU_LOGICAL=$(sysctl -n hw.logicalcpu 2>/dev/null || echo "N/A")
MEMORY_BYTES=$(sysctl -n hw.memsize 2>/dev/null || echo "0")
MEMORY_GB=$((MEMORY_BYTES / 1073741824))
DISK_AVAILABLE=$(df -h / | tail -1 | awk '{print $4}')
DISK_TOTAL=$(df -h / | tail -1 | awk '{print $2}')

echo "  CPU: ${CPU_BRAND}"
echo "  Cores Físicos: ${CPU_PHYSICAL}"
echo "  Cores Lógicos: ${CPU_LOGICAL}"
echo "  Memória RAM: ${MEMORY_GB} GB"
echo "  Disco: ${DISK_AVAILABLE} disponíveis de ${DISK_TOTAL} total"
echo ""

# =============================================================================
# DOCKER
# =============================================================================
print_info "Docker:"
if command -v docker &> /dev/null; then
    DOCKER_VERSION=$(docker --version 2>/dev/null || echo "N/A")
    echo "  Versão: ${DOCKER_VERSION}"
    
    CURRENT_CONTEXT=$(docker context show 2>/dev/null || echo "unknown")
    echo "  Contexto: ${CURRENT_CONTEXT}"
    
    if docker info &> /dev/null; then
        DOCKER_NAME=$(docker info 2>/dev/null | grep -i "Name:" | head -1 | sed 's/.*Name: *//' || echo "N/A")
        DOCKER_CPUS=$(docker info 2>/dev/null | grep -i "CPUs:" | head -1 | sed 's/.*CPUs: *//' || echo "N/A")
        DOCKER_MEM=$(docker info 2>/dev/null | grep -i "Total Memory:" | head -1 | sed 's/.*Total Memory: *//' || echo "N/A")
        echo "  Status: Rodando"
        echo "  Nome: ${DOCKER_NAME}"
        echo "  CPUs Alocados: ${DOCKER_CPUS}"
        echo "  Memória Alocada: ${DOCKER_MEM}"
    else
        echo "  Status: Não está rodando"
    fi
else
    echo "  Docker não encontrado"
fi
echo ""

# =============================================================================
# APPLE CONTAINER
# =============================================================================
print_info "Apple Container:"
if command -v container &> /dev/null; then
    CONTAINER_VERSION=$(container --version 2>&1 | head -1 || echo "N/A")
    echo "  Versão: ${CONTAINER_VERSION}"
    
    if container system status &> /dev/null; then
        echo "  Status: Rodando"
    else
        echo "  Status: Não está rodando"
    fi
else
    echo "  Apple Container não encontrado"
fi
echo ""

# =============================================================================
# PYTHON
# =============================================================================
print_info "Python:"
if command -v python3 &> /dev/null; then
    PYTHON_VERSION=$(python3 --version 2>&1 || echo "N/A")
    echo "  Versão: ${PYTHON_VERSION}"
    echo "  Caminho: $(which python3)"
else
    echo "  Python3 não encontrado"
fi

# Ambiente virtual
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
VENV_DIR="${PROJECT_ROOT}/venv"
if [ -d "$VENV_DIR" ]; then
    echo "  Ambiente Virtual: Existe em ${VENV_DIR}"
    if [ -n "${VIRTUAL_ENV:-}" ]; then
        echo "  Status: Ativo (${VIRTUAL_ENV})"
    else
        echo "  Status: Não ativo"
    fi
else
    echo "  Ambiente Virtual: Não encontrado"
fi
echo ""

# =============================================================================
# FERRAMENTAS DE BENCHMARK
# =============================================================================
print_info "Ferramentas de Benchmark:"
TOOLS=("sysbench" "wrk" "fio" "jq" "bc")
for tool in "${TOOLS[@]}"; do
    if command -v "$tool" &> /dev/null; then
        echo "  ${tool}: instalado"
    else
        echo "  ${tool}: não encontrado"
    fi
done
echo ""

# =============================================================================
# IMAGENS DOCKER
# =============================================================================
print_info "Imagens Docker Essenciais:"
REQUIRED_IMAGES=("alpine:3.19" "nginx:stable")
for image in "${REQUIRED_IMAGES[@]}"; do
    # Verificar se Docker está rodando antes de tentar verificar imagens
    if docker info &> /dev/null; then
        if docker image inspect "$image" &> /dev/null; then
            echo "  ${image}: disponível"
        else
            echo "  ${image}: não encontrada"
        fi
    else
        print_warning "Não é possível verificar imagens (Docker não está rodando)"
        break
    fi
done
echo ""

# =============================================================================
# RESUMO RÁPIDO
# =============================================================================
print_separator
print_info "Resumo Rápido:"

# Contar status
READY_COUNT=0
ISSUES=()

if command -v docker &> /dev/null && docker info &> /dev/null; then
    READY_COUNT=$((READY_COUNT + 1))
else
    ISSUES+=("Docker")
fi

if command -v container &> /dev/null && container system status &> /dev/null; then
    READY_COUNT=$((READY_COUNT + 1))
else
    ISSUES+=("Apple Container")
fi

if [ -d "$VENV_DIR" ]; then
    READY_COUNT=$((READY_COUNT + 1))
else
    ISSUES+=("Ambiente Virtual Python")
fi

if [ ${#ISSUES[@]} -eq 0 ]; then
    print_success "Sistema pronto para experimentos"
else
    print_warning "Atenção necessária:"
    for issue in "${ISSUES[@]}"; do
        print_detail "${issue}"
    done
fi

echo ""

