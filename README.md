# SC (Solidarity Connection) - Infraestrutura e Orquestração

Este repositório contém as configurações, manifestos e scripts de infraestrutura necessários para orquestrar e executar os microsserviços do projeto **SC (Solidarity Connection)**.

A solução é composta por **3 microsserviços** desenvolvidos em **.NET 10**:

1. **Users** (`users`): gerenciamento de usuários e autenticação via **Keycloak (OIDC)**, com os papéis `Doador` e `GestorONG`.
2. **Campaign** (`campaign`): gerenciamento de campanhas, painel de transparência e processo de doação.
3. **Doacao** (`doacao-worker-service`): worker de background para processamento assíncrono de doações via RabbitMQ/MassTransit.

---

## 🛠️ Tecnologias Utilizadas

| Camada | Tecnologia | Uso nesta infra |
| :--- | :--- | :--- |
| Aplicação | **.NET 10** (ASP.NET Core Web API / Worker Service) | Runtime das APIs `users` e `campaign` e do worker `doacao-worker-service` |
| Identidade | **Keycloak 26.1** | Provedor OIDC (realm `solidarity-connection`), clientes confidenciais, service account e papéis `Doador` / `GestorONG` |
| Mensageria | **RabbitMQ 3.12** + **MassTransit** | Comunicação assíncrona orientada a eventos (fila `payment.processed` consumida pelo worker de doação) |
| Banco relacional | **PostgreSQL 15-alpine** | Instância compartilhada (`solidaritydb`) com databases isolados por contexto |
| Banco NoSQL | **MongoDB 7** | Armazenamento de dados de campanha/doação (`solid_campaign`) |
| Cache | **Redis 7-alpine** | Cache distribuído da API de campanha (`solid:campaign:`, TTL padrão de 15 min) |
| API Gateway | **Kong 3.4** + **Konga** + **PostgreSQL 11.16** | Roteamento, transformação de URI, RBAC e interface gráfica de administração |
| Métricas | **Prometheus** + **prometheus-net / OpenTelemetry** | Coleta de `/metrics` das APIs .NET; no Kubernetes, também `/metrics/cadvisor` do kubelet |
| Logs | **Loki 2.9.3** + **Promtail 2.9.3** | Agregação e consulta de logs dos containers (Docker SD no Compose; DaemonSet no Kubernetes) |
| Traces | **Grafana Tempo** | Rastreamento distribuído via OTLP (gRPC `4317` / HTTP `4318`) |
| Visualização | **Grafana** | Dashboards provisionados com datasources Prometheus, Loki e Tempo |
| Orquestração local | **Docker Compose** | Stack completa de desenvolvimento em um único comando |
| Orquestração cluster | **Kubernetes** + **Kustomize** | Manifestos em `k8s/`, namespace `solidarity`, aplicados por `deploy.sh` |
| CI/CD | **GitHub Actions** + **AWS EKS** + **ALB Ingress** + **EBS CSI** | Deploy automatizado no push para `main` (`.github/workflows/action.yml`) |

> **Nota sobre cAdvisor**: não há serviço cAdvisor no `docker-compose.yml`. No Compose, o Prometheus coleta apenas as métricas HTTP expostas pelas APIs (`/metrics`). No Kubernetes, o Prometheus consulta o endpoint `/metrics/cadvisor` do kubelet via API server (job `kubernetes-cadvisor` em `k8s/prometheus/configmap.yaml`), sem deploy de um container cAdvisor separado.

---

## 📋 Pré-requisitos

1. [Docker](https://www.docker.com/products/docker-desktop/) com **Docker Compose** (obrigatório para rodar a stack local).
2. [Kubectl](https://kubernetes.io/docs/tasks/tools/) (para deploy em Kubernetes; o Kustomize já vem embutido em versões recentes do `kubectl`).
3. Cluster Kubernetes local ([Kind](https://kind.sigs.k8s.io/), [Minikube](https://minikube.sigs.k8s.io/) ou Docker Desktop) **ou** acesso a um cluster **AWS EKS** (usado pelo CI/CD).

---

## 🐳 Executando com Docker Compose

O `docker-compose.yml` na raiz sobe os **3 serviços da aplicação** junto com toda a infraestrutura de dados, identidade, observabilidade e API Gateway, na rede `solid-network`, com healthchecks e `depends_on` condicionais.

```bash
docker compose up -d
```

### Serviços e Endereços Locais

| Grupo | Serviço | Endereço / Porta | Observação |
| :--- | :--- | :--- | :--- |
| Aplicação | `users` | [http://localhost:8081](http://localhost:8081) | Imagem `igoranthony12/users-api:latest`; autenticação OIDC via Keycloak |
| Aplicação | `campaign` | [http://localhost:8082](http://localhost:8082) | Imagem `devsergioh/campaign-api:1.2.0` |
| Aplicação | `doacao-worker-service` | Sem porta HTTP | Imagem `drungas/solidcatalogworker:latest`; consome `payment.processed` |
| Dados | `solidaritydb` (PostgreSQL 15) | `localhost:5432` | `solid_main` + databases do `config/postgres/init.sql` |
| Dados | `keycloak` | [http://localhost:8080](http://localhost:8080) | Realm `solidarity-connection` importado de `config/keycloak/realm-export.json`; health na porta `9000` |
| Dados | `rabbitmq` | `5672` / [http://localhost:15672](http://localhost:15672) | Management UI habilitada |
| Dados | `redis` | `localhost:6379` | Sem autenticação |
| Dados | `mongo` | `localhost:27017` | `MONGO_INITDB_DATABASE=solid_campaign` |
| Observabilidade | `prometheus` | [http://localhost:9090](http://localhost:9090) | Scrape de `users:8080/metrics` e `campaign:8080/metrics` |
| Observabilidade | `grafana` | [http://localhost:3000](http://localhost:3000) | Datasources e dashboards provisionados |
| Observabilidade | `tempo` | `4317` (gRPC) / `4318` (HTTP) / `3200` (Query) | Storage local em `tempo_data` |
| Observabilidade | `loki` | [http://localhost:3100](http://localhost:3100) | Storage filesystem em `loki_data` |
| Observabilidade | `promtail` | [http://localhost:9080](http://localhost:9080) | Descobre containers via `/var/run/docker.sock` |
| Gateway | `kong` | Proxy `8000` / Admin `8001` / Admin GUI `8002` / TLS `8443`, `8444`, `8445` | RBAC e `basic-auth` habilitados |
| Gateway | `konga` | [http://localhost:1337](http://localhost:1337) | UI de gerenciamento do Kong |
| Gateway | `kong-database` (PostgreSQL 11.16) | `localhost:5433` | Databases `kong` e `konga` |
| Gateway | `kong-migrations`, `kong-restore`, `konga-prepare` | Jobs one-shot | Inicializam o banco e restauram `config/kong/kong-backup.yaml` |

### Credenciais Padrão (ambiente de desenvolvimento)

| Recurso | Usuário | Senha | Database / Realm |
| :--- | :--- | :--- | :--- |
| PostgreSQL (`solidaritydb`) | `solid_user` | `solid_password` | `solid_main`, `solidarity_connection_users`, `campaign` |
| RabbitMQ | `solid_user` | `solid_password` | Virtual host `/` |
| MongoDB | `solid_user` | `solid_password` | `solid_campaign` (`authSource=admin`) |
| Keycloak Admin | `admin` | `admin` | Realm `solidarity-connection` |
| Keycloak Client | `solidarity-connection-users-api` | `solidarity-connection-users-secret` | Service account `service-account-solidarity-connection-users-api` |
| Keycloak (usuário seed) | `gestor@esperancasolidaria.org` | `Gestor@123` | Papel `GestorONG` |
| Grafana | `admin` | `admin` | — |
| Kong Database | `kong` | `kong` | `kong`, `konga` |
| Konga (configuração inicial) | `admin` | `admin123` | — |

> **Bancos de dados**: `config/postgres/init.sql` cria `solidarity_connection_users` e `campaign` na inicialização do PostgreSQL; `config/kong/init.sql` cria `konga` e concede privilégios ao usuário `kong`. O realm do Keycloak é importado automaticamente com `start-dev --import-realm`.

---

## ☸️ Deploy no Kubernetes (k8s)

Os manifestos em `k8s/` sobem a infraestrutura compartilhada no namespace **`solidarity`** (`k8s/namespace.yml`): RabbitMQ, PostgreSQL, Keycloak, Redis, MongoDB, Prometheus, Tempo, Loki, Promtail, Grafana, Kong e Konga. A comunicação interna usa a resolução de nomes de serviço do Kubernetes (`rabbitmq:5672`, `solidaritydb:5432`, `redis:6379`, `mongo:27017`, `keycloak:8080`, etc.).

### Subir a Infraestrutura

```bash
./deploy.sh
```

O `deploy.sh` cria o namespace, aplica a StorageClass `ebs-gp3` (padrão, provisioner `ebs.csi.eks.amazonaws.com`), cria as Secrets e aguarda o rollout de cada serviço na seguinte ordem:

1. **RabbitMQ** (`rabbitmq-secret`) — `deployment/rabbitmq`.
2. **PostgreSQL** (`postgres-secret`) — `deployment/postgres`, com `init.sql` via ConfigMap.
3. **Keycloak** (`keycloak-secret`) — `deployment/keycloak`, importando o realm `solidarity-connection` via ConfigMap.
4. **Redis** (`redis-secret`) — `deployment/redis`.
5. **MongoDB** (`mongo-secret`) — `deployment/mongo`.
6. **Prometheus** — aplica `configmap.yaml` (com os jobs `prometheus`, `kubernetes-cadvisor`, `solidarity-connection-users-service` e `campaign-api`) e `deployment.yaml`, reiniciando o rollout. O job `kubernetes-cadvisor` usa o ServiceAccount `prometheus` com permissão `get` em `nodes/proxy` para consultar `/api/v1/nodes/$1/proxy/metrics/cadvisor` do kubelet.
7. **Tempo** — `k8s/tempo` (`--validate=false`).
8. **Logs (Loki + Promtail)** — `k8s/logs` (`--validate=false`), com Promtail como DaemonSet usando `kubernetes_sd_configs` (role `pod`).
9. **Grafana** (`grafana-secret`) — via Kustomize (`kubectl apply -k ./k8s/grafana`), com datasources e dashboards provisionados.
10. **Kong / Konga** (`kong-secrets`) — via Kustomize (`kubectl apply -k ./k8s/kong`): scala `kong` para 0, remove o job `kong-restore` anterior, aguarda `kong-database`, `kong-migrations`, aplica e aguarda `kong-restore` (importa `k8s/kong/kong-service/kong-backup.yaml`), scala `kong` para 1 e aguarda `konga-prepare` e `konga`.

Cada etapa usa `kubectl rollout status` ou `kubectl wait` com timeout para garantir disponibilidade antes de prosseguir.

### Derrubar a Infraestrutura

```bash
./down.sh
```

Remove os recursos na ordem inversa (RabbitMQ, PostgreSQL, Keycloak + `keycloak-secret`, Redis, MongoDB, Tempo, Logs, Prometheus, Grafana) e executa o reset do stack Kong/Konga: remove recursos do Kustomize, jobs `kong-restore`, `kong-migrations` e `konga-prepare`, e o PVC `kong-postgres-pvc`. Ao final, exibe um resumo dos pods, deployments, services, jobs e PVCs restantes no namespace `solidarity`.

### Rodando o Kubernetes localmente

Os manifestos foram pensados para **AWS EKS**: `k8s/storageclass.yml` usa `ebs.csi.eks.amazonaws.com` (`ebs-gp3`, default, exigido pelo PVC `kong-postgres-pvc`) e `k8s/ingress/ingress.yml` usa `ingressClassName: alb` com anotações `alb.ingress.kubernetes.io/*`. Para validar localmente, as opções são:

1. **Kind + `kubectl port-forward`** (mais simples para validar manifests): criar o cluster, ajustar a StorageClass para `standard`/`local-path` e expor `grafana`, `prometheus`, `kong`, `keycloak` e `rabbitmq` via port-forward, sem aplicar o Ingress ALB.
2. **Docker Desktop Kubernetes** ou **k3d**: clusters locais leves, com os mesmos ajustes de StorageClass/Ingress.

> Em qualquer opção local, é necessário substituir a StorageClass `ebs-gp3` por uma provisionadora local para que o PVC do PostgreSQL do Kong consiga fazer bind, e não aplicar o Ingress ALB (ou adaptá-lo ao controlador local).

---

## 🚀 CI/CD (GitHub Actions → AWS EKS)

O workflow `.github/workflows/action.yml` é disparado no push para `main` e realiza o deploy da infraestrutura no cluster EKS:

1. Configura credenciais AWS (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN`) e região (`vars.AWS_REGION`), e atualiza o kubeconfig via `aws eks update-kubeconfig --name ${{ vars.CLUSTER_NAME }}`.
2. Garante o namespace `solidarity` e aplica a StorageClass `ebs-gp3`.
3. Aplica cada componente criando as Secrets a partir de **GitHub Secrets** (mesmos nomes das variáveis de `deploy.sh`), na mesma ordem descrita acima.
4. Aplica `k8s/ingress/ingress.yml`: `/api` → `kong:8000` e `/` → `frontend-service:80` (Ingress ALB internet-facing, `target-type: ip`).

---

## 📥 Clonando e Implantando os Microsserviços

Cada microsserviço possui seu próprio repositório com uma pasta `k8s` (Deployment, ConfigMap, Secret e, quando aplicável, Service) para rodar no cluster.

> **Pré-requisito**: a infraestrutura compartilhada deste repositório já deve estar no ar (`./deploy.sh` ou pipeline), pois os serviços dependem de PostgreSQL, RabbitMQ, Redis, MongoDB e Keycloak.

| Microsserviço | Repositório |
| :--- | :--- |
| **Users** | [SolidarityConnection.Users](https://github.com/IgorAnthonyy/SolidarityConnection.Users.git) |
| **Campaign** | A definir |
| **Doacao** | [DoacaoWorker](https://github.com/pedrobarros01/DoacaoWorker.git) |

Após clonar os repositórios, aplique os manifestos de cada um no namespace `solidarity`:

```bash
kubectl apply -f <repo-users>/k8s -n solidarity
kubectl apply -f <repo-campaign>/k8s -n solidarity
kubectl apply -f <repo-doacao>/k8s -n solidarity
```

Acompanhe o rollout com `kubectl rollout status deployment/<nome-do-deployment> -n solidarity`. A ordem entre os microsserviços não é relevante, desde que a infraestrutura compartilhada já esteja disponível.

> **Doacao**: o pipeline do repositório `DoacaoWorker` cria a Secret `doacao-worker-secret` e aplica `./k8s/` automaticamente no namespace `solidarity` (ver seção de variáveis de ambiente). Se aplicar os manifestos manualmente, crie antes a Secret com as chaves listadas lá.

---

## 📊 Observabilidade

| Componente | Função | Endereço (Compose) |
| :--- | :--- | :--- |
| **Prometheus** | Coleta e armazenamento de métricas | [http://localhost:9090](http://localhost:9090) |
| **Grafana** | Dashboards de métricas, logs e traces | [http://localhost:3000](http://localhost:3000) |
| **Tempo** | Traces via OpenTelemetry (OTLP) | `localhost:4317` (gRPC) / `localhost:4318` (HTTP) / `localhost:3200` (Query) |
| **Loki** | Agregação e consulta de logs | [http://localhost:3100](http://localhost:3100) |
| **Promtail** | Agente coletor de logs para o Loki | [http://localhost:9080](http://localhost:9080) |

### Fluxo de Observabilidade

- **Métricas**: as APIs .NET expõem `/metrics` (via `prometheus-net`), coletadas pelo Prometheus nos jobs `users-api` (`users:8080`) e `campaign-api` (`campaign:8080`) no Compose, e via pod discovery no Kubernetes (`solidarity-connection-users-service` e `campaign-api`). No Kubernetes, o job `kubernetes-cadvisor` coleta métricas de CPU e memória dos containers diretamente do kubelet via API server.
- **Logs**: o Promtail coleta logs dos containers e envia ao Loki — via Docker service discovery no Compose (`container`, `service`, `project`) e via DaemonSet + `kubernetes_sd_configs` no Kubernetes (`namespace`, `pod`, `container`).
- **Traces**: a API `campaign` envia traces OTLP (`OTEL_EXPORTER_OTLP_ENDPOINT=http://tempo:4317`) para o Tempo, visualizados no Grafana.

### Dashboards Provisionados

O Grafana vem com os datasources **Prometheus** (padrão), **Loki** e **Tempo**, e com os seguintes dashboards:

| Dashboard | Compose (`config/grafana/dashboards/`) | Kubernetes (`k8s/grafana/`) |
| :--- | :--- | :--- |
| Users API | `UsersAPI-Dash.json` — requisições, latência P95, erros, traces e logs | `UsersAPI-Dash.json` — mesmos painéis, com job `solidarity-connection-users-service` |
| Campaign API | `CatalogAPI-Dash.json` — requisições, latência P95, erros, traces e logs (`job="campaign-api"`) | `CampaignAPI-Dash.json` — mesmos painéis |
| Doacao Worker | `DoacaoWorker-Dash.json` — **apenas logs** (Loki) | `DoacaoWorker-Dash.json` — CPU, memória (cAdvisor do kubelet) e logs |

> ⚠️ **Limitação do Compose — cAdvisor e métricas do worker**: o cAdvisor **não está funcionando no Compose** (não há serviço cAdvisor no `docker-compose.yml` nem job de scrape de containers no `config/prometheus/prometheus.yml`). Por isso, o Prometheus do Compose não coleta métricas de CPU e memória dos containers e o dashboard **Doacao Worker - Logs** exibe **somente os logs** do worker via Loki — os painéis gráficos de CPU e memória foram removidos **apenas do dashboard do Compose**. No Kubernetes, onde o Prometheus consulta `/metrics/cadvisor` do kubelet, o dashboard do Doacao Worker mantém os painéis de CPU, memória e logs.

---

## 🚪 API Gateway (Kong / Konga)

O **Kong 3.4** atua como API Gateway, com configuração persistida no PostgreSQL `kong-database` e gerenciamento via **Konga**.

| Componente | Função | Endereço (Compose) |
| :--- | :--- | :--- |
| **Kong** | Proxy, transformação de URI (`request-transformer`), RBAC | Proxy `8000` / Admin `8001` / Admin GUI `8002` |
| **Konga** | Interface gráfica de gerenciamento | [http://localhost:1337](http://localhost:1337) |
| **Kong Database** | PostgreSQL 11.16 dedicado (`kong`, `konga`) | `localhost:5433` (`kong` / `kong`) |

O backup `config/kong/kong-backup.yaml` (Compose) é importado automaticamente pelo job `kong-restore` quando o banco não possui services, definindo:

- `users-service` → `users:8080`, com rotas para `/user-service/(api/v1/auth/register|api/v1/auth/login|api/v1/users(?:/me)?|health|metrics)`.
- `campaign-service` → `campaign:8080`, com rota `~/campaign-service/(.+)$`.

No Kubernetes, `k8s/kong/kong-service/kong-backup.yaml` aponta para os serviços `solidarity-connection-users-service` e `campaign-api`. O Kong roda com `KONG_RBAC=on`, `KONG_FORCE_RBAC=on` e `KONG_ADMIN_GUI_AUTH=basic-auth` (GUI em `8002`).

### Configuração Inicial do Konga

Ao acessar o Konga pela primeira vez em [http://localhost:1337](http://localhost:1337):

1. Crie o usuário administrador: **Username** `admin` | **Password** `admin123`.
2. Adicione uma conexão com o Kong informando a URL da Admin API: `http://kong:8001` (no Kubernetes, dentro do namespace `solidarity`, o mesmo nome `kong:8001` resolve via DNS interno).

---

## ⚙️ Variáveis de Ambiente dos Microsserviços

Valores configurados no `docker-compose.yml` para o ambiente local (host `solidaritydb` no Compose; no Kubernetes, os valores vêm das Secrets criadas por `deploy.sh` / pipeline, apontando para os serviços do namespace `solidarity`).

### 1. Users (`users`)

| Variável | Descrição | Valor no Compose |
| :--- | :--- | :--- |
| `ASPNETCORE_ENVIRONMENT` | Ambiente ASP.NET Core | `Development` |
| `ConnectionStrings__DefaultConnection` | PostgreSQL do contexto de usuários | `Host=solidaritydb;Port=5432;Database=solidarity_connection_users;Username=solid_user;Password=solid_password` |
| `Keycloak__BaseUrl` | URL base do Keycloak | `http://keycloak:8080` |
| `Keycloak__Realm` | Realm OIDC | `solidarity-connection` |
| `Keycloak__ClientId` | Cliente confidencial | `solidarity-connection-users-api` |
| `Keycloak__ClientSecret` | Secret do cliente | `solidarity-connection-users-secret` |
| `Keycloak__RequireHttpsMetadata` | Desabilita exigência de HTTPS em dev | `false` |
| `Database__AutoEnsureCreated` | Criação automática do schema | `true` |

### 2. Campaign (`campaign`)

> ⚠️ **Em desenvolvimento**: o microsserviço Campaign ainda está em desenvolvimento e suas variáveis de ambiente / secrets ainda não estão consolidadas, **tanto no Kubernetes quanto no Docker Compose**. Por isso, não há uma tabela definitiva de envs aqui; consulte o repositório do Campaign para a configuração vigente.

### 3. Doacao Worker (`doacao-worker-service`)

**No Kubernetes**, o pipeline do repositório [DoacaoWorker](https://github.com/pedrobarros01/DoacaoWorker.git) (`.github/workflows/actions.yml`) cria a Secret `doacao-worker-secret` no namespace `solidarity` com as seguintes chaves a partir de GitHub Secrets:

| Chave da Secret | Origem (GitHub Secret) |
| :--- | :--- |
| `ConnectionStrings__DefaultConnection` | `Host=${{ secrets.DB_HOST }};Database=${{ secrets.DB_NAME }};Username=${{ secrets.DB_USERNAME }};Password=${{ secrets.DB_PASSWORD }}` |
| `RabbitMQ__Host` | `secrets.RABBITMQ_HOST` |
| `RabbitMQ__VirtualHost` | `secrets.RABBITMQ_VIRTUAL_HOST` |
| `RabbitMQ__Username` | `secrets.RABBITMQ_USERNAME` |
| `RabbitMQ__Password` | `secrets.RABBITMQ_PASSWORD` |

Além da Secret, o ConfigMap `doacao-worker-config` (em `DoacaoWorker/k8s/configmap.yml`) fornece `RabbitMQ__KeyQueueDonateReceived=donate-received` e `ApplyCampaignMigration=true`. O deploy do worker também usa `vars.AWS_REGION`, `vars.CLUSTER_NAME`, `secrets.AWS_ACCESS_KEY_ID`, `secrets.AWS_SECRET_ACCESS_KEY` e `secrets.AWS_SESSION_TOKEN` para publicar a imagem no ECR e atualizar o Deployment `doacao-worker` no EKS.

**No Docker Compose** (este repositório), o serviço `doacao-worker-service` é configurado com:

| Variável | Valor no Compose |
| :--- | :--- |
| `ASPNETCORE_ENVIRONMENT` | `Development` |
| `ConnectionStrings__DefaultConnection` | `Host=solidaritydb;Database=campaign;Username=solid_user;Password=solid_password` |
| `RabbitMQ__Host` / `RabbitMQ__Username` / `RabbitMQ__Password` / `RabbitMQ__VirtualHost` | `rabbitmq` / `solid_user` / `solid_password` / `/` |
| `RabbitMQ__KeyQueuePaymentProcessed` | `payment.processed` |

### 4. Secrets do Kubernetes / GitHub Actions

`deploy.sh` e `.github/workflows/action.yml` criam as Secrets no namespace `solidarity` a partir de variáveis de ambiente (locais) ou **GitHub Secrets** (pipeline), com os seguintes defaults locais:

| Secret | Chaves | Default local |
| :--- | :--- | :--- |
| `rabbitmq-secret` | `rabbitmq-username`, `rabbitmq-password` | `solid_user`, `solid_password` |
| `postgres-secret` | `postgres-username`, `postgres-password`, `connection-string-users` e as strings de contexto (`connection-string-catalog`/`connection-string-campaign` e `connection-string-payments`/`connection-string-doacao`, conforme `deploy.sh` ou pipeline) | `solid_user`, `solid_password`, strings para `solidarity_connection_users`, `campaign` e `solid_main` |
| `keycloak-secret` | `keycloak-admin-username`, `keycloak-admin-password` | `admin`, `admin` |
| `redis-secret` | `redis-connection-string` | `redis:6379` |
| `mongo-secret` | `mongo-username`, `mongo-password`, `connection-string-catalog` | `solid_user`, `solid_password`, `mongodb://solid_user:solid_password@mongo:27017/solid_campaign?authSource=admin` |
| `grafana-secret` | `grafana-username`, `grafana-password` | `admin`, `admin` |
| `kong-secrets` | `KONG_DB_PASSWORD`, `KONGA_TOKEN_SECRET` | `kong`, `konga` |
| `doacao-worker-secret` (criada pelo pipeline do DoacaoWorker) | `ConnectionStrings__DefaultConnection`, `RabbitMQ__Host`, `RabbitMQ__VirtualHost`, `RabbitMQ__Username`, `RabbitMQ__Password` | Definidas via GitHub Secrets do repositório DoacaoWorker (`DB_HOST`, `DB_NAME`, `DB_USERNAME`, `DB_PASSWORD`, `RABBITMQ_HOST`, `RABBITMQ_VIRTUAL_HOST`, `RABBITMQ_USERNAME`, `RABBITMQ_PASSWORD`) |

> **Campaign em desenvolvimento**: as variáveis de ambiente e secrets específicos do microsserviço Campaign ainda não estão consolidados, tanto no Kubernetes quanto no Docker Compose (ver seção 2 acima).

Variáveis de repositório/segredos usados pelo workflow deste repositório: `vars.AWS_REGION`, `vars.CLUSTER_NAME`, `secrets.AWS_ACCESS_KEY_ID`, `secrets.AWS_SECRET_ACCESS_KEY`, `secrets.AWS_SESSION_TOKEN`, `secrets.RABBITMQ_USERNAME`, `secrets.RABBITMQ_PASSWORD`, `secrets.POSTGRES_USERNAME`, `secrets.POSTGRES_PASSWORD`, `secrets.POSTGRES_CONNECTION_USER`, `secrets.POSTGRES_CONNECTION_CAMPAIGN`, `secrets.POSTGRES_CONNECTION_DOACAO`, `secrets.KEYCLOAK_ADMIN_USERNAME`, `secrets.KEYCLOAK_ADMIN_PASSWORD`, `secrets.REDIS_CONNECTION`, `secrets.MONGO_USERNAME`, `secrets.MONGO_PASSWORD`, `secrets.MONGO_CONNECTION`, `secrets.GRAFANA_USERNAME`, `secrets.GRAFANA_PASSWORD`, `secrets.KONG_DB_PASSWORD`, `secrets.KONGA_TOKEN_SECRET`.

> **Segurança**: as credenciais acima são padrão de desenvolvimento e devem ser substituídas por secrets gerenciados em ambientes compartilhados ou de produção. O `.gitignore` exclui `.env`, `*.key`, `*.secret` e `k8s/**/secret.y*ml`.
