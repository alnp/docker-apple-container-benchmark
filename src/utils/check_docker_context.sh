#!/bin/bash

# =============================================================================
# SCRIPT DE VERIFICAÇÃO E CONFIGURAÇÃO DE CONTEXTO DOCKER
# =============================================================================
# Verifica o contexto Docker atual e permite mudança para o contexto correto
# para execução de experimentos.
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

# Contexto recomendado para experimentos
RECOMMENDED_CONTEXT="desktop-linux"

print_step "Verificação de Contexto Docker"
echo ""

# Verificar se Docker está instalado
if ! command -v docker &> /dev/null; then
    print_critical "Docker não encontrado. Instale Docker Desktop primeiro."
    exit 1
fi

# Verificar se Docker está rodando PRIMEIRO (antes de qualquer outro comando docker)
# Isso evita que o script saia silenciosamente quando Docker não está rodando
if ! docker info &> /dev/null; then
    print_critical "Docker não está rodando"
    print_detail "Inicie o Docker Desktop: open -a Docker"
    print_detail "Após iniciar o Docker Desktop, execute o script novamente"
    exit 1
fi

# Obter contexto atual (agora sabemos que Docker está rodando)
CURRENT_CONTEXT=$(docker context show 2>/dev/null || echo "unknown")

print_info "Contexto atual: ${CURRENT_CONTEXT}"

# Verificar se é o contexto recomendado
if [ "$CURRENT_CONTEXT" = "$RECOMMENDED_CONTEXT" ]; then
    print_success "Contexto correto para experimentos: ${RECOMMENDED_CONTEXT}"
    echo ""
    
    # Mostrar informações do Docker (agora sabemos que está rodando)
    print_info "Informações do Docker:"
    if docker info 2>/dev/null | grep -E "(Context|Name|Operating System|Server Version)" | head -5 | sed 's/^/  /'; then
        : # Comando executado com sucesso
    else
        print_warning "Não foi possível obter informações detalhadas do Docker"
    fi
    echo ""
    
    print_success "Docker está rodando"
    exit 0
else
    print_warning "Contexto atual: ${CURRENT_CONTEXT}"
    print_warning "Contexto recomendado para experimentos: ${RECOMMENDED_CONTEXT}"
    echo ""
    
    # Mostrar informações do contexto atual (Docker já está rodando, verificado acima)
    print_info "Informações do contexto atual:"
    if docker info 2>/dev/null | grep -E "(Context|Name|Operating System)" | head -3 | sed 's/^/  /'; then
        : # Comando executado com sucesso
    else
        print_warning "Não foi possível obter informações detalhadas do Docker"
    fi
    echo ""
    
    # Verificar se o contexto recomendado existe (Docker já está rodando)
    if docker context ls 2>/dev/null | grep -q "^${RECOMMENDED_CONTEXT}"; then
        print_info "O contexto '${RECOMMENDED_CONTEXT}' está disponível."
        echo ""
        
        # Perguntar se deseja mudar
        if [ "${1:-}" = "--auto" ]; then
            # Modo automático: muda sem perguntar
            print_info "Modo automático: mudando para ${RECOMMENDED_CONTEXT}..."
            if docker context use "${RECOMMENDED_CONTEXT}" 2>/dev/null; then
                print_success "Contexto alterado para ${RECOMMENDED_CONTEXT}"
                echo ""
                print_info "Informações do Docker:"
                if docker info 2>/dev/null | grep -E "(Context|Name|Operating System|Server Version)" | head -5 | sed 's/^/  /'; then
                    : # Comando executado com sucesso
                else
                    print_warning "Não foi possível obter informações detalhadas do Docker"
                fi
                exit 0
            else
                print_critical "Falha ao mudar contexto"
                print_detail "Verifique se o Docker está rodando: docker info"
                exit 1
            fi
        else
            # Modo interativo: pergunta ao usuário
            read -p "Deseja mudar para '${RECOMMENDED_CONTEXT}' agora? (s/n) " -n 1 -r
            echo ""
            if [[ $REPLY =~ ^[Ss]$ ]]; then
                if docker context use "${RECOMMENDED_CONTEXT}" 2>/dev/null; then
                    print_success "Contexto alterado para ${RECOMMENDED_CONTEXT}"
                    echo ""
                    print_info "Informações do Docker:"
                    if docker info 2>/dev/null | grep -E "(Context|Name|Operating System|Server Version)" | head -5 | sed 's/^/  /'; then
                        : # Comando executado com sucesso
                    else
                        print_warning "Não foi possível obter informações detalhadas do Docker"
                    fi
                    exit 0
                else
                    print_critical "Falha ao mudar contexto"
                    print_detail "Verifique se o Docker está rodando: docker info"
                    exit 1
                fi
            else
                print_warning "Continuando com contexto '${CURRENT_CONTEXT}'"
                print_important "ATENÇÃO: Experimentos podem ter resultados inválidos!"
                print_detail "Os experimentos comparam Docker Desktop LOCAL vs Apple Container LOCAL"
                print_detail "Usar um contexto remoto invalida a comparação científica"
                exit 1
            fi
        fi
    else
        print_critical "Contexto '${RECOMMENDED_CONTEXT}' não encontrado"
        print_info "Contextos disponíveis:"
        if docker context ls 2>/dev/null | sed 's/^/  /'; then
            : # Comando executado com sucesso
        else
            print_warning "Não foi possível listar contextos Docker"
            print_detail "Verifique se o Docker está rodando: docker info"
        fi
        exit 1
    fi
fi

