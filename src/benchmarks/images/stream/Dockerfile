FROM alpine:3.19

# Imagem mínima e determinística para o benchmark STREAM:
# - Remove "setup noise" de toolchain dentro das iterações (sem apk add no loop)
# - Mantém a compilação do STREAM fora do loop (1x por cenário), pois STREAM_ARRAY_SIZE é compile-time
RUN apk add --no-cache gcc make libc-dev musl-dev libgomp wget ca-certificates

CMD ["sh", "-c", "sleep 1000000"]

