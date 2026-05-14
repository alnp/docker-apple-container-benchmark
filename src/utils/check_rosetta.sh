#!/bin/bash

# Script de Verificação do Rosetta
# Desenvolvido para o experimento de benchmark Docker vs Apple Container
# Garante que o Rosetta não está interferindo nos testes de performance

echo "=== Verificação Rosetta ==="
echo "Data: $(date)"
echo ""

echo "1. Status Rosetta:"
if arch -x86_64 /usr/bin/true 2>/dev/null; then
    echo "❌ Rosetta ATIVO - Pode afetar performance do benchmark"
    echo "   Recomendação: Desativar Rosetta no Docker Desktop"
    ROSETTA_ACTIVE=true
else
    echo "✅ Rosetta INATIVO - Ideal para benchmark"
    ROSETTA_ACTIVE=false
fi
echo ""

echo "2. Processos Rosetta:"
ROSETTA_PROCS=$(ps aux | grep -i rosetta | grep -v grep | wc -l)
if [ $ROSETTA_PROCS -gt 0 ]; then
    echo "❌ $ROSETTA_PROCS processo(s) Rosetta encontrado(s):"
    ps aux | grep -i rosetta | grep -v grep
else
    echo "✅ Nenhum processo Rosetta ativo"
fi
echo ""

echo "3. Docker Status:"
if docker version >/dev/null 2>&1; then
    DOCKER_ARCH=$(docker version --format '{{.Server.Arch}}' 2>/dev/null)
    echo "✅ Docker rodando - Arquitetura: $DOCKER_ARCH"
    if [ "$DOCKER_ARCH" = "x86_64" ]; then
        echo "⚠️  Docker está usando x86_64 (possivelmente via Rosetta)"
    elif [ "$DOCKER_ARCH" = "arm64" ]; then
        echo "✅ Docker está usando ARM64 nativo"
        
        # Verificação adicional: testar container real
        echo "   Testando container ARM64 nativo..."
        if CONTAINER_ARCH=$(docker run --rm alpine:3.19 uname -m 2>/dev/null); then
            if [ "$CONTAINER_ARCH" = "aarch64" ]; then
                echo "✅ Containers Docker funcionando nativamente em ARM64"
            elif [ "$CONTAINER_ARCH" = "x86_64" ]; then
                echo "❌ Containers Docker usando emulação x86_64"
            else
                echo "⚠️  Não foi possível verificar arquitetura do container"
            fi
        else
            echo "❌ Falha ao executar container Docker - Docker daemon pode não estar rodando"
        fi
    fi
else
    echo "❌ Docker não está rodando"
fi
echo ""

echo "4. Apple Container Status:"
if command -v container >/dev/null 2>&1; then
    CONTAINER_VERSION=$(container --version 2>/dev/null)
    echo "✅ Apple Container disponível: $CONTAINER_VERSION"
else
    echo "❌ Apple Container não encontrado"
fi
echo ""

echo "5. Recomendações:"
if [ "$ROSETTA_ACTIVE" = true ]; then
    # Verificar se Docker está funcionando nativamente
    if docker version >/dev/null 2>&1; then
        DOCKER_ARCH=$(docker version --format '{{.Server.Arch}}' 2>/dev/null)
        if [ "$DOCKER_ARCH" = "arm64" ]; then
            if CONTAINER_ARCH=$(docker run --rm alpine:3.19 uname -m 2>/dev/null); then
                if [ "$CONTAINER_ARCH" = "aarch64" ]; then
                    echo "✅ DOCKER FUNCIONANDO NATIVAMENTE EM ARM64"
                    echo "   O Rosetta ativo não afetará o benchmark do Docker."
                    echo "   Você pode prosseguir com segurança."
                    echo ""
                    echo "💡 Rosetta está ativo para outros processos do sistema,"
                    echo "   mas o Docker está usando ARM64 nativo (ideal)."
                else
                    echo "❌ Docker usando emulação x86_64 - PROBLEMA REAL"
                    echo "🔧 Para desativar Rosetta:"
                    echo "   1. Docker Desktop → Settings → Virtualization"
                    echo "   2. Desmarcar 'Use Rosetta for x86/amd64 emulation'"
                    echo "   3. Apply & Restart Docker Desktop"
                fi
            else
                echo "❌ Falha ao testar container Docker - Docker daemon pode não estar rodando"
                echo "🔧 Inicie o Docker Desktop primeiro"
            fi
        else
            echo "❌ Docker usando x86_64 - PROBLEMA REAL"
            echo "🔧 Para desativar Rosetta:"
            echo "   1. Docker Desktop → Settings → Virtualization"
            echo "   2. Desmarcar 'Use Rosetta for x86/amd64 emulation'"
            echo "   3. Apply & Restart Docker Desktop"
        fi
    else
        echo "❌ Docker não está rodando"
        echo "🔧 Inicie o Docker Desktop primeiro"
    fi
    echo ""
    echo "⚠️  IMPORTANTE: Se Docker estiver usando ARM64 nativo,"
    echo "    o Rosetta ativo não afetará os resultados do benchmark."
else
    echo "✅ Sistema configurado corretamente para benchmark"
    echo "   Você pode prosseguir com a execução dos testes."
fi
echo ""

echo "6. Comandos de Verificação Rápida:"
echo "   Verificar Rosetta: arch -x86_64 /usr/bin/true && echo 'Ativo' || echo 'Inativo'"
echo "   Ver Docker: docker version --format '{{.Server.Arch}}'"
echo "   Ver processos: ps aux | grep -i rosetta | grep -v grep"
echo ""

# Retornar código de saída baseado no status real do Docker
if [ "$ROSETTA_ACTIVE" = true ]; then
    if docker version >/dev/null 2>&1; then
        DOCKER_ARCH=$(docker version --format '{{.Server.Arch}}' 2>/dev/null)
        if [ "$DOCKER_ARCH" = "arm64" ]; then
            if CONTAINER_ARCH=$(docker run --rm alpine:3.19 uname -m 2>/dev/null); then
                if [ "$CONTAINER_ARCH" = "aarch64" ]; then
                    echo "✅ Sistema pronto para benchmark (Docker ARM64 nativo)"
                    exit 0
                else
                    echo "❌ Docker usando emulação x86_64 - Problema real"
                    exit 1
                fi
            else
                echo "❌ Falha ao testar container Docker - Docker daemon não está rodando"
                exit 1
            fi
        else
            echo "❌ Docker usando x86_64 - Problema real"
            exit 1
        fi
    else
        echo "❌ Docker não está rodando"
        exit 1
    fi
else
    echo "✅ Sistema pronto para benchmark"
    exit 0
fi
