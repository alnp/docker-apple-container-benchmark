FROM alpine:3.19

# Imagem mínima e determinística para o benchmark:
# - Remove "setup noise" (apk add) dentro das iterações
# - Fornece fio + jq para extração de métricas em JSON
RUN apk add --no-cache fio jq

CMD ["sh", "-c", "sleep 1000000"]

