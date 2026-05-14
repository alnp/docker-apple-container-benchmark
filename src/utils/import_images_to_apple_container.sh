#!/bin/bash

# =============================================================================
# SCRIPT DE IMPORTAÇÃO DE IMAGENS DO DOCKER PARA APPLE CONTAINER
# =============================================================================
# Importa as imagens necessárias do Docker para o Apple Container
# Garante que ambas as ferramentas usem exatamente as mesmas imagens
# =============================================================================

set -euo pipefail

# Carregar funções comuns de output
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/common_output.sh"

print_step "🔬 Importação de Imagens: Docker → Apple Container"
echo ""

# =============================================================================
# VERIFICAÇÕES INICIAIS
# =============================================================================

print_info "Verificando pré-requisitos..."

# Verificar Docker
if ! command -v docker &> /dev/null; then
    print_error "Docker não encontrado. Instale Docker Desktop primeiro."
    exit 1
fi

if ! docker info &> /dev/null; then
    print_error "Docker não está rodando. Inicie Docker Desktop primeiro."
    print_info "Execute: open -a Docker"
    exit 1
fi
print_success "✅ Docker está rodando"

# Verificar Apple Container
if ! command -v container &> /dev/null; then
    print_error "Apple Container não encontrado."
    exit 1
fi

if ! container system status &> /dev/null; then
    print_warning "Apple Container não está rodando. Tentando iniciar..."
    if container system start &> /dev/null; then
        sleep 3
        print_success "✅ Apple Container iniciado"
    else
        print_error "Falha ao iniciar Apple Container"
        exit 1
    fi
else
    print_success "✅ Apple Container está rodando"
fi

echo ""

# =============================================================================
# IMAGENS A IMPORTAR
# =============================================================================

# IMPORTANTE: Usar tags fixas (não "latest") para reprodutibilidade científica
# Nota: sysbench é instalado dinamicamente dentro do alpine:3.19 durante execução
# Se precisar de imagem pré-construída, será construída localmente
IMAGES=(
    "alpine:3.19"
    "nginx:stable"
)

# Imagem opcional que será construída localmente se necessário
# Tag baseada na versão do sysbench (1.0.20) e base (alpine:3.19)
SYSBENCH_IMAGE="local/sysbench:1.0.20-alpine3.19"
BUILD_SYSBENCH=false

# Diretório temporário para arquivos TAR
TMP_DIR="/tmp/docker_images_import"
mkdir -p "$TMP_DIR"

# =============================================================================
# FUNÇÃO PARA IMPORTAR UMA IMAGEM
# =============================================================================

import_image() {
    local image=$1
    local image_name=$(echo "$image" | tr '/:' '_')
    local tar_file="$TMP_DIR/${image_name}.tar"
    
    print_info "Processando: $image"
    
    # Verificar se imagem existe no Docker
    if ! docker image ls --format '{{.Repository}}:{{.Tag}}' | grep -q "^${image}$"; then
        print_warning "  Imagem $image não encontrada no Docker. Fazendo pull..."
        if ! docker pull "$image" &> /dev/null; then
            print_error "  ❌ Falha ao baixar $image do Docker Hub"
            return 1
        fi
        print_success "  ✅ $image baixada no Docker"
    else
        print_success "  ✅ $image já existe no Docker"
    fi
    
    # Verificar se imagem já existe no Apple Container
    if container image ls | awk '{print $1":"$2}' | grep -q "^${image}$"; then
        print_warning "  ⚠️  $image já existe no Apple Container"
        print_info "  Verificando se é a mesma imagem..."
        
        # Capturar digests
        local docker_digest=$(docker image inspect "$image" --format '{{index .RepoDigests 0}}' 2>/dev/null || echo "")
        local apple_digest=$(container image inspect "$image" --format '{{index .RepoDigests 0}}' 2>/dev/null || echo "")
        
        if [ -n "$docker_digest" ] && [ -n "$apple_digest" ] && [ "$docker_digest" = "$apple_digest" ]; then
            print_success "  ✅ Digests idênticos - mesma imagem já importada"
            return 0
        else
            print_warning "  ⚠️  Digests diferentes ou não disponíveis - re-importando..."
            # Remover imagem existente
            container image rm "$image" &> /dev/null || true
        fi
    fi
    
    # Exportar do Docker
    print_info "  Exportando $image do Docker..."
    if ! docker save "$image" -o "$tar_file" &> /dev/null; then
        print_error "  ❌ Falha ao exportar $image do Docker"
        return 1
    fi
    print_success "  ✅ $image exportada do Docker"
    
    # Importar no Apple Container
    print_info "  Importando $image no Apple Container..."
    if ! container image load --input "$tar_file" &> /dev/null; then
        print_error "  ❌ Falha ao importar $image no Apple Container"
        rm -f "$tar_file" &> /dev/null || true
        return 1
    fi
    print_success "  ✅ $image importada no Apple Container"
    
    # Limpar arquivo temporário
    rm -f "$tar_file" &> /dev/null || true
    
    # Verificar digests após importação
    print_info "  Verificando digests..."
    local docker_digest=$(docker image inspect "$image" --format '{{index .RepoDigests 0}}' 2>/dev/null || echo "")
    local apple_digest=$(container image inspect "$image" --format '{{index .RepoDigests 0}}' 2>/dev/null || echo "")
    
    if [ -n "$docker_digest" ] && [ -n "$apple_digest" ]; then
        if [ "$docker_digest" = "$apple_digest" ]; then
            print_success "  ✅ Digests idênticos confirmados - mesma imagem em ambos os sistemas"
        else
            print_error "  ⚠️  ATENÇÃO: Digests diferentes!"
            print_warning "  Docker: ${docker_digest:0:50}..."
            print_warning "  Apple Container: ${apple_digest:0:50}..."
            print_warning "  As imagens podem não ser idênticas"
        fi
    else
        print_warning "  ⚠️  Não foi possível verificar digests (imagens locais)"
    fi
    
    echo ""
    return 0
}

# =============================================================================
# CONSTRUIR IMAGEM SYSBENCH LOCALMENTE (se necessário)
# =============================================================================

build_sysbench_image() {
    print_info "Construindo imagem sysbench localmente..."
    
    local build_dir="$TMP_DIR/sysbench_build"
    mkdir -p "$build_dir"
    
    cat > "$build_dir/Dockerfile" << 'EOF'
FROM alpine:3.19
RUN apk add --no-cache sysbench
ENTRYPOINT ["/usr/bin/sysbench"]
LABEL version="1.0.20"
LABEL base="alpine:3.19"
LABEL description="sysbench 1.0.20 on Alpine Linux 3.19"
EOF
    
    # Construir no Docker
    print_info "  Construindo no Docker..."
    if docker build -q -t "$SYSBENCH_IMAGE" "$build_dir" &> /dev/null; then
        print_success "  ✅ Imagem sysbench construída no Docker: $SYSBENCH_IMAGE"
        
        # Exportar e importar no Apple Container
        local tar_file="$TMP_DIR/sysbench.tar"
        print_info "  Exportando do Docker..."
        if docker save "$SYSBENCH_IMAGE" -o "$tar_file" &> /dev/null; then
            print_info "  Importando no Apple Container..."
            if container image load --input "$tar_file" &> /dev/null; then
                print_success "  ✅ Imagem sysbench importada no Apple Container"
                rm -f "$tar_file" &> /dev/null || true
                return 0
            else
                print_error "  ❌ Falha ao importar no Apple Container"
                rm -f "$tar_file" &> /dev/null || true
                return 1
            fi
        else
            print_error "  ❌ Falha ao exportar do Docker"
            return 1
        fi
    else
        print_error "  ❌ Falha ao construir imagem sysbench"
        return 1
    fi
}

# =============================================================================
# IMPORTAR TODAS AS IMAGENS
# =============================================================================

print_step "📦 Importando imagens do Docker para Apple Container..."
echo ""

failed_images=()
successful_images=()

for image in "${IMAGES[@]}"; do
    if import_image "$image"; then
        successful_images+=("$image")
    else
        failed_images+=("$image")
    fi
done

# Construir sysbench localmente (opcional, mas recomendado para reprodutibilidade)
print_info ""
print_info "Nota: sysbench é instalado dinamicamente durante execução dos benchmarks."
print_info "Construindo imagem pré-construída para reprodutibilidade..."
echo ""

if build_sysbench_image; then
    successful_images+=("$SYSBENCH_IMAGE (construída localmente)")
    BUILD_SYSBENCH=true
else
    print_warning "⚠️  Falha ao construir imagem sysbench (não crítico - será instalado dinamicamente)"
fi

# Limpar diretório temporário
rm -rf "$TMP_DIR" &> /dev/null || true

# =============================================================================
# RESUMO
# =============================================================================

echo ""
print_step "📋 Resumo da Importação"
echo ""

if [ ${#successful_images[@]} -gt 0 ]; then
    print_success "✅ Imagens importadas com sucesso (${#successful_images[@]}):"
    for img in "${successful_images[@]}"; do
        echo "   - $img"
    done
    echo ""
fi

if [ ${#failed_images[@]} -gt 0 ]; then
    print_error "❌ Imagens que falharam (${#failed_images[@]}):"
    for img in "${failed_images[@]}"; do
        echo "   - $img"
    done
    echo ""
fi

# =============================================================================
# VERIFICAÇÃO FINAL
# =============================================================================

print_info "Verificando imagens no Apple Container..."
echo ""

all_present=true
for image in "${IMAGES[@]}"; do
    if container image ls | awk '{print $1":"$2}' | grep -q "^${image}$"; then
        print_success "  ✅ $image presente no Apple Container"
    else
        print_error "  ❌ $image NÃO está no Apple Container"
        all_present=false
    fi
done

# Verificar sysbench (se foi construída)
if [ "$BUILD_SYSBENCH" = true ]; then
    if container image ls | awk '{print $1":"$2}' | grep -q "^${SYSBENCH_IMAGE}$"; then
        print_success "  ✅ $SYSBENCH_IMAGE presente no Apple Container"
    else
        print_warning "  ⚠️  $SYSBENCH_IMAGE não está no Apple Container (não crítico)"
    fi
fi

echo ""

if [ "$all_present" = true ]; then
    print_success "✅ Todas as imagens essenciais estão presentes no Apple Container!"
    echo ""
    if [ "$BUILD_SYSBENCH" = true ]; then
        print_info "ℹ️  Nota: Imagem sysbench foi construída localmente (opcional)."
        print_info "   Os benchmarks instalam sysbench dinamicamente durante execução."
    fi
    echo ""
    print_info "Próximos passos:"
    print_info "  1. Executar script de coleta: ./src/utils/collect_system_info.sh"
    print_info "  2. Verificar digests em: docs/system_info/image_digests.md"
    print_info "  3. Confirmar que digests são idênticos em Docker e Apple Container"
else
    print_error "❌ Algumas imagens essenciais não foram importadas. Verifique os erros acima."
    exit 1
fi

echo ""

