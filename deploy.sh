#!/bin/bash

set -e

NAMESPACE="solidarity"

echo "======================================"
echo "Aplicando infraestrutura..."
echo "======================================"

echo "Garantindo namespace ${NAMESPACE}"

kubectl apply -f ./k8s/namespace.yml

echo "Aplicando storageclass"

kubectl apply -f ./k8s/storageclass.yml

echo "Aplicando rabbitmq"

kubectl create secret generic rabbitmq-secret \
  -n "${NAMESPACE}" \
  --from-literal=rabbitmq-username="${RABBITMQ_USERNAME:-solid_user}" \
  --from-literal=rabbitmq-password="${RABBITMQ_PASSWORD:-solid_password}" \
  --dry-run=client -o yaml | kubectl apply -f -

kubectl apply -f ./k8s/rabbitmq

echo "Aguardando rabbitmq ficar disponivel"

kubectl rollout status \
  deployment/rabbitmq \
  -n "${NAMESPACE}" \
  --timeout=120s

echo "Rabbitmq ficou disponivel"

echo "======================================"
echo "Aplicando postgres da aplicação"

kubectl create secret generic postgres-secret \
  -n "${NAMESPACE}" \
  --from-literal=postgres-username="${POSTGRES_USERNAME:-solid_user}" \
  --from-literal=postgres-password="${POSTGRES_PASSWORD:-solid_password}" \
  --from-literal=connection-string-users="${POSTGRES_CONNECTION_USER:-Host=solidaritydb;Port=5432;Database=solidarity_connection_users;Username=${POSTGRES_USERNAME:-solid_user};Password=${POSTGRES_PASSWORD:-solid_password}}" \
  --from-literal=connection-string-catalog="${POSTGRES_CONNECTION_CATALOG:-Host=solidaritydb;Port=5432;Database=campaign;Username=${POSTGRES_USERNAME:-solid_user};Password=${POSTGRES_PASSWORD:-solid_password}}" \
  --from-literal=connection-string-payments="${POSTGRES_CONNECTION_PAYMENTS:-Host=solidaritydb;Port=5432;Database=solid_main;Username=${POSTGRES_USERNAME:-solid_user};Password=${POSTGRES_PASSWORD:-solid_password}}" \
  --dry-run=client -o yaml | kubectl apply -f -

kubectl apply -f ./k8s/postgres

echo "Aguardando postgres ficar disponivel"

kubectl rollout status \
  deployment/postgres \
  -n "${NAMESPACE}" \
  --timeout=120s

echo "Postgres ficou disponivel"

echo "======================================"
echo "Aplicando keycloak da aplicação"

kubectl create secret generic keycloak-secret \
  -n "${NAMESPACE}" \
  --from-literal=keycloak-admin-username="${KEYCLOAK_ADMIN_USERNAME:-admin}" \
  --from-literal=keycloak-admin-password="${KEYCLOAK_ADMIN_PASSWORD:-admin}" \
  --dry-run=client -o yaml | kubectl apply -f -

kubectl apply -f ./k8s/keycloak

echo "Aguardando keycloak ficar disponivel"

kubectl rollout status \
  deployment/keycloak \
  -n "${NAMESPACE}" \
  --timeout=180s

echo "Keycloak ficou disponivel"

echo "======================================"
echo "Aplicando redis da aplicação"

kubectl create secret generic redis-secret \
  -n "${NAMESPACE}" \
  --from-literal=redis-connection-string="${REDIS_CONNECTION:-redis:6379}" \
  --dry-run=client -o yaml | kubectl apply -f -

kubectl apply -f ./k8s/redis

echo "Aguardando redis ficar disponivel"

kubectl rollout status \
  deployment/redis \
  -n "${NAMESPACE}" \
  --timeout=120s

echo "Redis ficou disponivel"

echo "======================================"
echo "Aplicando mongo da aplicação"

kubectl create secret generic mongo-secret \
  -n "${NAMESPACE}" \
  --from-literal=mongo-username="${MONGO_USERNAME:-solid_user}" \
  --from-literal=mongo-password="${MONGO_PASSWORD:-solid_password}" \
  --from-literal=connection-string-catalog="${MONGO_CONNECTION:-mongodb://${MONGO_USERNAME:-solid_user}:${MONGO_PASSWORD:-solid_password}@mongo:27017/solid_campaign?authSource=admin}" \
  --dry-run=client -o yaml | kubectl apply -f -

kubectl apply -f ./k8s/mongo

echo "Aguardando mongo ficar disponivel"

kubectl rollout status \
  deployment/mongo \
  -n "${NAMESPACE}" \
  --timeout=120s

echo "Mongo ficou disponivel"

echo "======================================"
echo "Aplicando prometheus da aplicação"

kubectl apply -f ./k8s/prometheus/configmap.yaml
kubectl apply -f ./k8s/prometheus/deployment.yaml
kubectl rollout restart deployment/prometheus -n "${NAMESPACE}"

echo "Aguardando prometheus ficar disponivel"

kubectl rollout status \
  deployment/prometheus \
  -n "${NAMESPACE}" \
  --timeout=120s

echo "Prometheus ficou disponivel"

echo "======================================"
echo "Aplicando tempo da aplicação"

kubectl apply -f ./k8s/tempo --validate=false

echo "Aguardando tempo ficar disponivel"

kubectl rollout status \
  deployment/tempo \
  -n "${NAMESPACE}" \
  --timeout=120s

echo "Tempo ficou disponivel"

echo "======================================"
echo "Aplicando logs da aplicação"

kubectl apply -f ./k8s/logs --validate=false

echo "Logs ficou disponivel"

echo "======================================"
echo "Aplicando grafana da aplicação"

kubectl create secret generic grafana-secret \
  -n "${NAMESPACE}" \
  --from-literal=grafana-username="${GRAFANA_USERNAME:-admin}" \
  --from-literal=grafana-password="${GRAFANA_PASSWORD:-admin}" \
  --dry-run=client -o yaml | kubectl apply -f -

kubectl apply -k ./k8s/grafana --validate=false

echo "Aguardando grafana ficar disponivel"

kubectl rollout status \
  deployment/grafana \
  -n "${NAMESPACE}" \
  --timeout=120s

echo "Grafana ficou disponivel"

echo "======================================"
echo "Subindo kong da aplicação"
echo "======================================"

kubectl create secret generic kong-secrets \
  -n "${NAMESPACE}" \
  --from-literal=KONG_DB_PASSWORD="${KONG_DB_PASSWORD:-kong}" \
  --from-literal=KONGA_TOKEN_SECRET="${KONGA_TOKEN_SECRET:-konga}" \
  --from-literal=JWT_SECRET="${KONGA_JWT_TOKEN_SECRET:-ChaveSuperSecretaECompridaDeExemplo123!}" \
  --dry-run=client -o yaml | kubectl apply -f -

kubectl apply -k ./k8s/kong

echo "Parando Kong temporariamente..."

kubectl scale deployment/kong -n "${NAMESPACE}" --replicas=0

echo "Removendo restore anterior..."

kubectl delete job kong-restore -n "${NAMESPACE}" --ignore-not-found

echo "Aguardando PostgreSQL do Kong..."

kubectl rollout status \
  deployment/kong-database \
  -n "${NAMESPACE}" \
  --timeout=120s

echo "Aguardando Kong migrations..."

kubectl wait \
  -n "${NAMESPACE}" \
  --for=condition=complete \
  job/kong-migrations \
  --timeout=180s

echo "Criando Kong restore..."

kubectl apply -n "${NAMESPACE}" -f ./k8s/kong/kong-service/restore-job.yaml

echo "Aguardando restore..."

kubectl wait \
  -n "${NAMESPACE}" \
  --for=condition=complete \
  job/kong-restore \
  --timeout=180s

echo "Iniciando Kong..."

kubectl scale deployment/kong -n "${NAMESPACE}" --replicas=1

echo "Aguardando Kong..."

kubectl rollout status \
  deployment/kong \
  -n "${NAMESPACE}" \
  --timeout=180s

echo "Aguardando Konga prepare..."

kubectl wait \
  -n "${NAMESPACE}" \
  --for=condition=complete \
  job/konga-prepare \
  --timeout=180s

echo "Aguardando Konga..."

kubectl rollout status \
  deployment/konga \
  -n "${NAMESPACE}" \
  --timeout=180s

echo "======================================"
echo "Kong stack iniciado com sucesso!"
echo "======================================"

echo "Infraestrutura da aplicação subiu"
