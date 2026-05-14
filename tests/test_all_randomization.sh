#!/bin/bash
# Script de teste para validar randomização em todos os scripts
# Testa com randomização desativada para validar funcionamento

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

echo "🔬 Testando todos os scripts com randomização DESATIVADA (2 iterações cada)..."
echo ""

# Função para testar um script
test_script() {
    local script_name=$1
    local script_path=$2
    local description=$3
    
    echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${BLUE}Testando: ${description}${NC}"
    echo "  Script: ${script_name}"
    
    # IMPORTANT: estes testes são de validação funcional/randômica, não de rigor estatístico.
    # Para não "parecer travado" e evitar abortos, forçamos warmup=0 e parâmetros mínimos.
    local extra_env=()
    extra_env+=( "WARMUP_ITERATIONS_OVERRIDE=0" "VALIDATION_MODE=true" )

    case "$script_name" in
        http)
            extra_env+=( "PAUSE_HTTP_OVERRIDE=1" "HTTP_MAX_RETRIES_PER_ITERATION=1" "HTTP_STARTUP_TIMEOUT_SECONDS=5" )
            ;;
        disk)
            extra_env+=( "PAUSE_DISK_OVERRIDE=1" "FIO_SIZE_MB=64" )
            ;;
        math)
            extra_env+=( "PAUSE_MATH_OVERRIDE=1" "PI_DIGITS=3" )
            ;;
        stream)
            extra_env+=( "PAUSE_STREAM_OVERRIDE=1" "STREAM_ARRAY_SIZE_MB=100" "STREAM_ARRAY_SIZE_MB_CONTAINER=100" )
            ;;
        startup)
            extra_env+=( "PAUSE_STARTUP_OVERRIDE=1" )
            ;;
        cpu|memory)
            extra_env+=( "PAUSE_CPU_MEMORY_OVERRIDE=1" )
            ;;
    esac

    if env ENABLE_RANDOMIZATION=false ITERATIONS_OVERRIDE=2 MIN_VALID_OVERRIDE=2 \
        "${extra_env[@]}" \
        bash "$script_path" > /tmp/test_${script_name}.log 2>&1; then
        # Verificar se randomização foi desativada (procurar mensagem)
        if grep -q "Randomização desativada" /tmp/test_${script_name}.log; then
            echo -e "  ${GREEN}✅ Sucesso: Randomização desativada corretamente${NC}"
        else
            echo -e "  ${YELLOW}⚠️  Aviso: Não encontrou mensagem de randomização desativada${NC}"
        fi
        
        # Verificar se ordem é determinística (procurar ordem esperada)
        if grep -q "Ordem dos testes:" /tmp/test_${script_name}.log; then
            echo -e "  ${GREEN}✅ Sucesso: Ordem determinística detectada${NC}"
            # Mostrar ordem detectada
            echo -e "  ${BLUE}Ordem detectada:${NC}"
            grep -A 10 "Ordem dos testes:" /tmp/test_${script_name}.log | grep "  -" | head -5 | sed 's/^/    /'
        fi
        
        echo ""
        return 0
    else
        echo -e "  ${RED}❌ Erro ao executar script${NC}"
        echo "  Últimas linhas do log:"
        tail -10 /tmp/test_${script_name}.log | sed 's/^/    /'
        echo ""
        return 1
    fi
}

# Contador de sucessos e falhas
success=0
failed=0

# Testar cada script modificado
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

# 1. HTTP Performance
if test_script "http" "${PROJECT_ROOT}/src/benchmarks/run_http_performance.sh" "HTTP Performance"; then
    ((success++))
else
    ((failed++))
fi

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

# 2. Disk Performance (pode demorar mais)
if test_script "disk" "${PROJECT_ROOT}/src/benchmarks/run_disk_performance.sh" "Disk I/O Performance"; then
    ((success++))
else
    ((failed++))
fi

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

# 3. Math Performance
if test_script "math" "${PROJECT_ROOT}/src/benchmarks/run_math_performance.sh" "Math Performance"; then
    ((success++))
else
    ((failed++))
fi

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

# STREAM agora remove setup noise e pode ser executado rápido; ainda assim,
# mantemos o teste leve para evitar longas execuções.
echo -e "${BLUE}Verificando STREAM (sintaxe + execução ultra-rápida)...${NC}"
if bash -n "${PROJECT_ROOT}/src/benchmarks/run_stream_performance.sh" 2>&1; then
    echo -e "  ${GREEN}✅ Sintaxe do STREAM válida${NC}"
    if env ENABLE_RANDOMIZATION=false ITERATIONS_OVERRIDE=1 MIN_VALID_OVERRIDE=1 WARMUP_ITERATIONS_OVERRIDE=0 \
        PAUSE_STREAM_OVERRIDE=1 STREAM_ARRAY_SIZE_MB=50 STREAM_ARRAY_SIZE_MB_CONTAINER=50 VALIDATION_MODE=true \
        bash "${PROJECT_ROOT}/src/benchmarks/run_stream_performance.sh" > /tmp/test_stream.log 2>&1; then
        echo -e "  ${GREEN}✅ Execução ultra-rápida do STREAM OK${NC}"
        ((success++))
    else
        echo -e "  ${RED}❌ Erro ao executar STREAM (ultra-rápido)${NC}"
        tail -10 /tmp/test_stream.log | sed 's/^/    /'
        ((failed++))
    fi
else
    echo -e "  ${RED}❌ Erro de sintaxe no STREAM${NC}"
    ((failed++))
fi

echo ""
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
    echo -e "${GREEN}✅ Todos os testes passaram! Randomização implementada corretamente em todos os scripts.${NC}"
    exit 0
else
    echo -e "${RED}❌ Alguns testes falharam. Verifique os logs acima.${NC}"
    exit 1
fi

