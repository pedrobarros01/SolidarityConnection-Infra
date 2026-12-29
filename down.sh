#!/bin/bash

set -e

NAMESPACE="solidarity"

echo "======================================"
echo "Descendo infraestrutura..."
echo "======================================"

echo "Descendo rabbitmq..."

kubectl delete -f ./k8s/rabbitmq/ --ignore-not-found

echo "RabbitMq desceu"

echo "======================================"

echo "Descendo postgres..."

kubectl delete -f ./k8s/postgres/ --ignore-not-found

echo "Postgres desceu"

echo "======================================"

echo "Descendo keycloak..."

kubectl delete -f ./k8s/keycloak/ --ignore-not-found
kubectl delete secret keycloak-secret -n "${NAMESPACE}" --ignore-not-found

echo "Keycloak desceu"

echo "======================================"

echo "Descendo redis..."

kubectl delete -f ./k8s/redis/ --ignore-not-found

echo "Redis desceu"

echo "======================================"

echo "Descendo mongo..."

kubectl delete -f ./k8s/mongo/ --ignore-not-found

echo "Mongo desceu"

echo "======================================"

echo "Descendo tempo..."

kubectl delete -f ./k8s/tempo/ --ignore-not-found

echo "Tempo desceu"

echo "======================================"

echo "Descendo logs..."

kubectl delete -f ./k8s/logs/ --ignore-not-found

echo "Logs desceu"

echo "======================================"

echo "Descendo prometheus..."

kubectl delete -f ./k8s/prometheus/configmap.yaml --ignore-not-found
kubectl delete -f ./k8s/prometheus/deployment.yaml --ignore-not-found

echo "Prometheus desceu"

echo "======================================"

echo "Descendo grafana..."

kubectl delete -k ./k8s/grafana --ignore-not-found

echo "Grafana desceu"

echo "======================================"

echo "Descendo kong..."

echo "======================================"
echo "RESETANDO KONG / KONGA"
echo "======================================"

echo ""
echo "1. Removendo recursos do Kustomize..."

kubectl delete -k ./k8s/kong || true

echo ""
echo "2. Removendo Kong Restore Job..."

kubectl delete job kong-restore -n "${NAMESPACE}" --ignore-not-found

echo ""
echo "3. Removendo Kong Migrations Job..."

kubectl delete job kong-migrations -n "${NAMESPACE}" --ignore-not-found

echo ""
echo "4. Removendo Konga Prepare Job..."

kubectl delete job konga-prepare -n "${NAMESPACE}" --ignore-not-found

echo ""
echo "5. Removendo PVC do PostgreSQL..."

kubectl delete pvc kong-postgres-pvc -n "${NAMESPACE}" --ignore-not-found

echo ""
echo "6. Aguardando remoção dos recursos..."

sleep 5

echo ""
echo "======================================"
echo "RECURSOS RESTANTES (${NAMESPACE})"
echo "======================================"

echo ""
echo "Pods:"
kubectl get pods -n "${NAMESPACE}"

echo ""
echo "Deployments:"
kubectl get deployments -n "${NAMESPACE}"

echo ""
echo "Services:"
kubectl get services -n "${NAMESPACE}"

echo ""
echo "Jobs:"
kubectl get jobs -n "${NAMESPACE}"

echo ""
echo "PVCs:"
kubectl get pvc -n "${NAMESPACE}"

echo ""
echo "======================================"
echo "RESET CONCLUÍDO"
echo "======================================"
