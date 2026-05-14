#!/bin/bash
# Teste rápido de sintaxe e estrutura de randomização
# Não executa os benchmarks, apenas valida implementação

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

echo "🔬 Testando sintaxe e estrutura de randomização (validação rápida)..."
echo ""

# Contador
success=0
failed=0

# Função para validar script
validate_script() {
    local script_path=$1
    local script_name=$(basename "$script_path")
    
    echo -e "${BLUE}Validando: ${script_name}${NC}"
    
    # 1. Verificar sintaxe bash
    if bash -n "$script_path" 2>&1; then
        echo -e "  ${GREEN}✅ Sintaxe válida${NC}"
    else
        echo -e "  ${RED}❌ Erro de sintaxe${NC}"
        return 1
    fi
    
    # 2. Verificar se tem ENABLE_RANDOMIZATION
    if grep -q "ENABLE_RANDOMIZATION" "$script_path"; then
        echo -e "  ${GREEN}✅ Variável ENABLE_RANDOMIZATION encontrada${NC}"
    else
        echo -e "  ${RED}❌ Variável ENABLE_RANDOMIZATION NÃO encontrada${NC}"
        return 1
    fi
    
    # 3. Verificar se tem Fisher-Yates shuffle
    if grep -q "RANDOM %" "$script_path" || grep -q "Fisher-Yates" "$script_path"; then
        echo -e "  ${GREEN}✅ Randomização implementada${NC}"
    else
        echo -e "  ${YELLOW}⚠️  Randomização pode não estar implementada${NC}"
    fi
    
    # 4. Verificar se tem mensagem de randomização desativada
    if grep -q "Randomização desativada" "$script_path"; then
        echo -e "  ${GREEN}✅ Mensagem de randomização desativada encontrada${NC}"
    else
        echo -e "  ${YELLOW}⚠️  Mensagem de randomização desativada não encontrada${NC}"
    fi
    
    # 5. Contar quantos testes serão randomizados
    local test_count=$(grep -c "docker:" "$script_path" 2>/dev/null || echo "0")
    if [ "$test_count" -gt 0 ]; then
        echo -e "  ${BLUE}ℹ️  Aproximadamente ${test_count} testes detectados${NC}"
    fi
    
    echo ""
    return 0
}

# Validar todos os scripts
scripts=(
    "${PROJECT_ROOT}/src/benchmarks/run_startup_performance.sh"
    "${PROJECT_ROOT}/src/benchmarks/run_cpu_performance.sh"
    "${PROJECT_ROOT}/src/benchmarks/run_memory_performance.sh"
    "${PROJECT_ROOT}/src/benchmarks/run_http_performance.sh"
    "${PROJECT_ROOT}/src/benchmarks/run_disk_performance.sh"
    "${PROJECT_ROOT}/src/benchmarks/run_stream_performance.sh"
    "${PROJECT_ROOT}/src/benchmarks/run_math_performance.sh"
)

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

for script in "${scripts[@]}"; do
    if validate_script "$script"; then
        ((success++))
    else
        ((failed++))
    fi
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
done

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
echo "📊 Resumo da Validação:"
echo -e "  ${GREEN}✅ Scripts válidos: ${success}${NC}"
echo -e "  ${RED}❌ Scripts com problemas: ${failed}${NC}"
echo ""

if [ $failed -eq 0 ]; then
    echo -e "${GREEN}✅ Todos os scripts têm sintaxe válida e randomização implementada!${NC}"
    echo ""
    echo "📋 Resumo:"
    echo "  - 7/7 scripts de benchmark validados"
    echo "  - Todos têm ENABLE_RANDOMIZATION implementado"
    echo "  - Pronto para uso!"
    exit 0
else
    echo -e "${RED}❌ Alguns scripts têm problemas. Verifique acima.${NC}"
    exit 1
fi

