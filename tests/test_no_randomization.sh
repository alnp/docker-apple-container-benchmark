#!/bin/bash
# Script de teste rápido para validar scripts sem randomização
# Executa cada teste com apenas 2 iterações para validação rápida

set -e

# Resolver caminhos de forma robusta (independente do cwd)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

# Cores
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

echo "🔬 Testando scripts sem randomização (2 iterações cada)..."
echo ""

# Função para testar um script
test_script() {
    local script_name=$1
    local script_path=$2
    local description=$3
    
    echo -e "${BLUE}Testando: ${description}${NC}"
    echo "  Script: ${script_name}"
    
    # Teste funcional: reduzir tempo (warmup=0 + pausas mínimas)
    local extra_env=()
    extra_env+=( "WARMUP_ITERATIONS_OVERRIDE=0" "VALIDATION_MODE=true" )
    case "$script_name" in
        startup) extra_env+=( "PAUSE_STARTUP_OVERRIDE=1" ) ;;
        cpu|memory) extra_env+=( "PAUSE_CPU_MEMORY_OVERRIDE=1" ) ;;
    esac

    if env ENABLE_RANDOMIZATION=false ITERATIONS_OVERRIDE=2 MIN_VALID_OVERRIDE=2 \
        "${extra_env[@]}" \
        bash "$script_path" > /tmp/test_output_${script_name}.log 2>&1; then
        # Verificar se randomização foi desativada (procurar mensagem)
        if grep -q "Randomização desativada" /tmp/test_output_${script_name}.log; then
            echo -e "  ${GREEN}✅ Sucesso: Randomização desativada corretamente${NC}"
        else
            echo -e "  ${YELLOW}⚠️  Aviso: Não encontrou mensagem de randomização desativada${NC}"
        fi
        
        # Verificar se ordem é determinística (procurar ordem esperada)
        if grep -q "docker:.*container:" /tmp/test_output_${script_name}.log || grep -q "docker:startup_warm" /tmp/test_output_${script_name}.log; then
            echo -e "  ${GREEN}✅ Sucesso: Ordem determinística detectada${NC}"
        fi
        
        echo ""
        return 0
    else
        echo -e "  ${RED}❌ Erro ao executar script${NC}"
        echo "  Últimas linhas do log:"
        tail -5 /tmp/test_output_${script_name}.log | sed 's/^/    /'
        echo ""
        return 1
    fi
}

# Contador de sucessos e falhas
success=0
failed=0

# Testar cada script
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

# 1. Startup Performance
if test_script "startup" "${PROJECT_ROOT}/src/benchmarks/run_startup_performance.sh" "Startup Performance"; then
    ((success++))
else
    ((failed++))
fi

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

# 2. CPU Performance
if test_script "cpu" "${PROJECT_ROOT}/src/benchmarks/run_cpu_performance.sh" "CPU Performance"; then
    ((success++))
else
    ((failed++))
fi

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

# 3. Memory Performance
if test_script "memory" "${PROJECT_ROOT}/src/benchmarks/run_memory_performance.sh" "Memory Performance"; then
    ((success++))
else
    ((failed++))
fi

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

# Resumo
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
echo "📊 Resumo dos Testes:"
echo -e "  ${GREEN}✅ Sucessos: ${success}${NC}"
echo -e "  ${RED}❌ Falhas: ${failed}${NC}"
echo ""

if [ $failed -eq 0 ]; then
    echo -e "${GREEN}✅ Todos os testes passaram! Randomização pode ser desativada corretamente.${NC}"
    exit 0
else
    echo -e "${RED}❌ Alguns testes falharam. Verifique os logs acima.${NC}"
    exit 1
fi

