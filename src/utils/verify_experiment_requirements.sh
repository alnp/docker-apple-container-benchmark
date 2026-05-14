#!/bin/bash

# =============================================================================
# SCRIPT DE VERIFICAÇÃO COMPLETA DOS REQUISITOS DO EXPERIMENTO
# =============================================================================
# RESPONSABILIDADE: VALIDAÇÃO
# Verifica se todos os requisitos estão instalados e funcionando corretamente
# para execução dos experimentos. Retorna status de sucesso/falha.
#
# Uso: Antes de executar experimentos para garantir que tudo está pronto
# Saída: Relatório de validação com contadores (passou/falhou/avisos)
#
# Scripts relacionados:
# - show_system_info.sh: Exibe informações resumidas (visualização rápida)
# - collect_system_info.sh: Coleta e salva informações detalhadas (documentação)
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

# Contadores
TOTAL_CHECKS=0
PASSED_CHECKS=0
FAILED_CHECKS=0
WARNINGS=0

# Função para verificar e contar
check_pass() {
    TOTAL_CHECKS=$((TOTAL_CHECKS + 1))
    PASSED_CHECKS=$((PASSED_CHECKS + 1))
    print_success "$1"
}

check_fail() {
    TOTAL_CHECKS=$((TOTAL_CHECKS + 1))
    FAILED_CHECKS=$((FAILED_CHECKS + 1))
    print_error "$1"
}

check_warn() {
    TOTAL_CHECKS=$((TOTAL_CHECKS + 1))
    WARNINGS=$((WARNINGS + 1))
    print_warning "$1"
}

print_step "Verificação Completa dos Requisitos do Experimento"
echo ""

# =============================================================================
# 1. DOCKER
# =============================================================================
print_step "1. Verificação do Docker"
echo ""

if command -v docker &> /dev/null; then
    check_pass "Docker instalado: $(docker --version)"
    
    # Verificar contexto
    CURRENT_CONTEXT=$(docker context show 2>/dev/null || echo "unknown")
    if [ "$CURRENT_CONTEXT" = "desktop-linux" ]; then
        check_pass "Contexto Docker correto: ${CURRENT_CONTEXT}"
    else
        check_fail "Contexto Docker incorreto: ${CURRENT_CONTEXT} (deve ser 'desktop-linux')"
        print_detail "Execute: ./src/utils/check_docker_context.sh para corrigir"
    fi
    
    # Verificar se está rodando
    if docker info &> /dev/null; then
        check_pass "Docker está rodando"
        
        # Informações do Docker
        DOCKER_NAME=$(docker info 2>/dev/null | grep -i "Name:" | head -1 | sed 's/.*Name: *//' || echo "N/A")
        if [[ "$DOCKER_NAME" == *"docker-desktop"* ]] || [[ "$DOCKER_NAME" == *"Docker Desktop"* ]]; then
            print_detail "Docker Desktop confirmado: ${DOCKER_NAME}"
        fi
    else
        check_fail "Docker não está rodando"
        print_detail "Execute: open -a Docker"
    fi
else
    check_fail "Docker não encontrado. Instale Docker Desktop."
fi

echo ""

# =============================================================================
# 2. APPLE CONTAINER
# =============================================================================
print_step "2. Verificação do Apple Container"
echo ""

if command -v container &> /dev/null; then
    check_pass "Apple Container instalado: $(container --version 2>&1 | head -1)"
    
    # Verificar se está rodando
    if container system status &> /dev/null; then
        check_pass "Apple Container está rodando"
    else
        check_warn "Apple Container não está rodando"
        print_detail "Tentando iniciar..."
        if container system start &> /dev/null; then
            sleep 2
            if container system status &> /dev/null; then
                check_pass "Apple Container iniciado com sucesso"
            else
                check_fail "Falha ao iniciar Apple Container"
            fi
        else
            check_fail "Falha ao iniciar Apple Container"
        fi
    fi
else
    check_fail "Apple Container não encontrado"
    print_detail "Instale Apple Container: https://github.com/apple/container/releases"
fi

echo ""

# =============================================================================
# 3. IMAGENS DOCKER NECESSÁRIAS
# =============================================================================
print_step "3. Verificação de Imagens Docker"
echo ""

# Imagens de registry — podem ser obtidas via docker pull
REGISTRY_IMAGES=("alpine:3.19" "nginx:stable" "severalnines/sysbench:1.0.20")
# Imagens locais — precisam ser buildadas antes do experimento
LOCAL_IMAGES=("mestrado-fio:alpine-3.19")
MISSING_IMAGES=()

for image in "${REGISTRY_IMAGES[@]}"; do
    if docker image inspect "$image" &> /dev/null; then
        check_pass "Imagem Docker disponível: ${image}"
    else
        check_fail "Imagem Docker faltando: ${image}"
        MISSING_IMAGES+=("$image")
    fi
done

if [ ${#MISSING_IMAGES[@]} -gt 0 ]; then
    print_detail "Para baixar imagens faltantes:"
    for img in "${MISSING_IMAGES[@]}"; do
        print_detail "  docker pull ${img}"
    done
fi

for image in "${LOCAL_IMAGES[@]}"; do
    if docker image inspect "$image" &> /dev/null; then
        check_pass "Imagem Docker disponível: ${image}"
    else
        check_fail "Imagem Docker faltando (build local): ${image}"
        print_detail "  docker build -t ${image} src/benchmarks/images/fio/"
    fi
done

echo ""

# =============================================================================
# 4. IMAGENS APPLE CONTAINER NECESSÁRIAS
# =============================================================================
print_step "4. Verificação de Imagens Apple Container"
echo ""

for image in "${REGISTRY_IMAGES[@]}"; do
    if container image inspect "$image" &> /dev/null; then
        check_pass "Imagem Apple Container disponível: ${image}"
    else
        check_warn "Imagem Apple Container faltando: ${image}"
        print_detail "Execute: ./src/utils/import_images_to_apple_container.sh"
    fi
done

for image in "${LOCAL_IMAGES[@]}"; do
    if container image inspect "$image" &> /dev/null; then
        check_pass "Imagem Apple Container disponível: ${image}"
    else
        check_warn "Imagem Apple Container faltando (build local): ${image}"
        print_detail "  docker build -t ${image} src/benchmarks/images/fio/"
        print_detail "  Execute: ./src/utils/import_images_to_apple_container.sh"
    fi
done

echo ""

# =============================================================================
# 5. FERRAMENTAS DO SISTEMA
# =============================================================================
print_step "5. Verificação de Ferramentas do Sistema"
echo ""

REQUIRED_TOOLS=("python3" "pip3" "sysbench" "wrk" "fio" "jq" "bc")
MISSING_TOOLS=()

for tool in "${REQUIRED_TOOLS[@]}"; do
    if command -v "$tool" &> /dev/null; then
        VERSION=""
        case "$tool" in
            python3)
                VERSION=$(python3 --version 2>&1)
                ;;
            pip3)
                VERSION=$(pip3 --version 2>&1 | head -1)
                ;;
            sysbench)
                VERSION=$(sysbench --version 2>&1 | head -1)
                ;;
            wrk)
                VERSION=$(wrk --version 2>&1 | grep -i "wrk" | head -1 || echo "installed")
                ;;
            fio)
                VERSION=$(fio --version 2>&1 | head -1)
                ;;
            jq)
                VERSION=$(jq --version 2>&1)
                ;;
            bc)
                VERSION=$(bc --version 2>&1 | head -1)
                ;;
        esac
        check_pass "${tool} instalado: ${VERSION}"
    else
        check_fail "${tool} não encontrado"
        MISSING_TOOLS+=("$tool")
    fi
done

if [ ${#MISSING_TOOLS[@]} -gt 0 ]; then
    print_detail "Para instalar ferramentas faltantes:"
    print_detail "  brew install ${MISSING_TOOLS[*]}"
fi

echo ""

# =============================================================================
# 6. AMBIENTE VIRTUAL PYTHON
# =============================================================================
print_step "6. Verificação do Ambiente Virtual Python"
echo ""

PROJECT_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
VENV_DIR="${PROJECT_ROOT}/venv"

if [ -d "$VENV_DIR" ]; then
    check_pass "Ambiente virtual existe: ${VENV_DIR}"
    
    # Verificar dependências Python
    if [ -f "${VENV_DIR}/bin/python" ] || [ -f "${VENV_DIR}/bin/python3" ]; then
        PYTHON_CMD="${VENV_DIR}/bin/python3"
        [ -f "${VENV_DIR}/bin/python" ] && PYTHON_CMD="${VENV_DIR}/bin/python"
        
        PYTHON_VERSION=$($PYTHON_CMD --version 2>&1)
        print_detail "Python do venv: ${PYTHON_VERSION}"
        
        # Verificar dependências principais
        REQUIRED_PYTHON_PACKAGES=("pandas" "numpy" "matplotlib" "seaborn" "scipy" "statsmodels")
        MISSING_PACKAGES=()
        
        for package in "${REQUIRED_PYTHON_PACKAGES[@]}"; do
            if $PYTHON_CMD -c "import $package" 2>/dev/null; then
                check_pass "Pacote Python instalado: ${package}"
            else
                check_fail "Pacote Python faltando: ${package}"
                MISSING_PACKAGES+=("$package")
            fi
        done
        
        if [ ${#MISSING_PACKAGES[@]} -gt 0 ]; then
            print_detail "Para instalar pacotes faltantes:"
            print_detail "  source venv/bin/activate"
            print_detail "  pip install ${MISSING_PACKAGES[*]}"
        fi
    else
        check_fail "Python não encontrado no ambiente virtual"
    fi
else
    check_warn "Ambiente virtual não encontrado"
    print_detail "Para criar: python3 -m venv venv"
    print_detail "Para instalar dependências: pip install -r requirements.txt"
fi

echo ""

# =============================================================================
# 7. ESTRUTURA DE DIRETÓRIOS
# =============================================================================
print_step "7. Verificação da Estrutura de Diretórios"
echo ""

REQUIRED_DIRS=(
    "src/benchmarks"
    "src/analysis"
    "src/utils"
    "config"
    "docs"
    "bench_results"
)

for dir in "${REQUIRED_DIRS[@]}"; do
    FULL_PATH="${PROJECT_ROOT}/${dir}"
    if [ -d "$FULL_PATH" ]; then
        check_pass "Diretório existe: ${dir}"
    else
        check_fail "Diretório faltando: ${dir}"
    fi
done

echo ""

# =============================================================================
# 8. SCRIPTS DE BENCHMARK
# =============================================================================
print_step "8. Verificação de Scripts de Benchmark"
echo ""

BENCHMARK_SCRIPTS=(
    "run_startup_performance.sh"
    "run_cpu_performance.sh"
    "run_memory_performance.sh"
    "run_http_performance.sh"
    "run_disk_performance.sh"
    "run_stream_performance.sh"
    "run_math_performance.sh"
    "run_experiment.sh"
)

BENCHMARK_DIR="${PROJECT_ROOT}/src/benchmarks"
MISSING_SCRIPTS=()

for script in "${BENCHMARK_SCRIPTS[@]}"; do
    if [ -f "${BENCHMARK_DIR}/${script}" ] && [ -x "${BENCHMARK_DIR}/${script}" ]; then
        check_pass "Script existe e é executável: ${script}"
    elif [ -f "${BENCHMARK_DIR}/${script}" ]; then
        check_warn "Script existe mas não é executável: ${script}"
        print_detail "Execute: chmod +x ${BENCHMARK_DIR}/${script}"
    else
        check_fail "Script faltando: ${script}"
        MISSING_SCRIPTS+=("$script")
    fi
done

echo ""

# =============================================================================
# 9. ESPAÇO EM DISCO
# =============================================================================
print_step "9. Verificação de Espaço em Disco"
echo ""

AVAILABLE_SPACE_GB=$(df -g / | tail -1 | awk '{print $4}')

if [ "$AVAILABLE_SPACE_GB" -ge 50 ]; then
    check_pass "Espaço em disco suficiente: ${AVAILABLE_SPACE_GB}GB disponíveis"
else
    check_warn "Espaço em disco pode ser insuficiente: ${AVAILABLE_SPACE_GB}GB disponíveis"
    print_detail "Recomendado: pelo menos 50GB livres"
fi

echo ""

# =============================================================================
# RESUMO FINAL
# =============================================================================
print_separator
print_step "Resumo da Verificação"
echo ""

print_info "Total de verificações: ${TOTAL_CHECKS}"
print_success "Verificações passadas: ${PASSED_CHECKS}"
if [ $FAILED_CHECKS -gt 0 ]; then
    print_error "Verificações falhadas: ${FAILED_CHECKS}"
fi
if [ $WARNINGS -gt 0 ]; then
    print_warning "Avisos: ${WARNINGS}"
fi

echo ""

if [ $FAILED_CHECKS -eq 0 ] && [ $WARNINGS -eq 0 ]; then
    print_success "✅ Todos os requisitos estão adequados!"
    print_info "O ambiente está pronto para execução dos experimentos."
    exit 0
elif [ $FAILED_CHECKS -eq 0 ]; then
    print_warning "⚠️  Alguns avisos foram encontrados, mas o ambiente está funcional."
    print_info "Recomenda-se corrigir os avisos antes de executar experimentos completos."
    exit 0
else
    print_critical "❌ Alguns requisitos críticos estão faltando!"
    print_info "Corrija os problemas acima antes de executar os experimentos."
    exit 1
fi

