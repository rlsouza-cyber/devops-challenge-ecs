# 🚀 Swap Fintech — CI/CD Pipeline & ECS Fargate Infrastructure

[![GitLab CI/CD](https://img.shields.io/badge/GitLab_CI%2FCD-Pipeline-orange?logo=gitlab&style=flat-square)](https://gitlab.com)
[![AWS ECS Fargate](https://img.shields.io/badge/AWS-ECS_Fargate-232F3E?logo=amazon-aws&style=flat-square)](https://aws.amazon.com/)
[![Terraform](https://img.shields.io/badge/IaC-Terraform_1.8-7B42BC?logo=terraform&style=flat-square)](https://www.terraform.io/)
[![Security](https://img.shields.io/badge/Security-Trivy_%2B_Semgrep-blueviolet?logo=aquasec&style=flat-square)](https://github.com/aquasec/trivy)
[![Java](https://img.shields.io/badge/Java-17_%2B_Spring_Boot_3.2-brightgreen?logo=spring&style=flat-square)](https://spring.io/)

Repositório do **DevOps Engineering Challenge**: pipeline CI/CD completo no GitLab que leva uma aplicação Java Spring Boot desde o commit até rodando em **AWS ECS Fargate** — de forma automatizada, segura e repetível.

---

## 📁 Estrutura do Projeto

```text
.
├── .gitlab-ci.yml                    # Pipeline: test → security → build → plan → deploy
├── Dockerfile                        # Multi-stage: Maven builder → JRE Alpine (usuário não-root)
├── docker-compose.yml                # Demo local sem AWS
├── README.md
├── app/
│   ├── pom.xml                       # Spring Boot 3.2 + Actuator + Validation + Springdoc
│   └── src/
│       ├── main/java/com/fintech/
│       │   ├── controller/           # TransactionController (POST, GET, DELETE)
│       │   ├── service/              # TransactionService (lógica + validação)
│       │   ├── model/                # Transaction, TransactionRequest
│       │   └── exception/            # GlobalExceptionHandler, custom exceptions
│       └── test/java/com/fintech/
│           ├── service/              # TransactionServiceTest  — 9 casos
│           └── controller/           # TransactionControllerTest — 7 casos
└── terraform/
    ├── modules/
    │   ├── ecr/                      # Repositório ECR + lifecycle policy
    │   ├── ecs/                      # Cluster, Task Definition, Service, SSM, CW Logs
    │   ├── alb/                      # ALB + Target Group + Health Check
    │   └── iam/                      # Role OIDC GitLab→AWS + ECS Task Execution Role
    └── environments/
        ├── hml/                      # HML: 1 task, limite R$50k, fraud=false
        └── prd/                      # PRD: 2 tasks, limite R$100k, fraud=true
```

---

## 🏗️ Arquitetura da Solução

```
┌─────────────────────────────────────────────────────────────────────┐
│                      GitLab CI/CD Pipeline                          │
│                                                                     │
│  push/MR → test → sast + dep-scan → kaniko build → tf plan →       │
│            deploy HML (auto) → [gate manual] → deploy PRD          │
└───────────────────────────┬─────────────────────────────────────────┘
                            │ OIDC JWT (sem access key estática)
                            ▼
┌─────────────────────────────────────────────────────────────────────┐
│                         AWS us-east-1                               │
│                                                                     │
│   Internet ──► ALB (:80) ──► ECS Fargate ──► container (:8080)     │
│                                  │                                  │
│                    ┌─────────────┤                                  │
│                    ▼             ▼                                  │
│               ECR (imagens)  SSM Parameter Store                   │
│               CloudWatch Logs (30 dias retenção)                    │
└─────────────────────────────────────────────────────────────────────┘
```

### Fluxo de Autenticação AWS (zero credenciais estáticas)

```
GitLab Runner → JWT assinado (OIDC)
              → AWS STS AssumeRoleWithWebIdentity
              → Credenciais temporárias (TTL: 1h)
              → Permissões mínimas por ambiente (least privilege)
```

---

## 🛠️ Stack Tecnológica

| Camada | Tecnologia | Decisão |
|---|---|---|
| **Runtime** | Java 17 + Spring Boot 3.2 | LTS com suporte longo, ecossistema maduro |
| **Build** | Maven 3.9 | Caching por hash do `pom.xml` no GitLab |
| **Containers** | Kaniko (rootless) | Sem Docker daemon privilegiado — mais seguro em CI |
| **Registry** | Amazon ECR | Tags imutáveis, scan automático no push |
| **Compute** | ECS Fargate | Serverless, sem gerência de nó, Free Tier compatível |
| **Roteamento** | Application Load Balancer | Health check em `/actuator/health` |
| **Configuração** | SSM Parameter Store | Segredos fora da imagem, criptografados com KMS |
| **SAST** | Semgrep | Rules auto para Java, open-source, rápido |
| **Dep Scan** | Trivy fs | Scan de `pom.xml` antes do build da imagem |
| **IaC** | Terraform 1.8 + módulos | Estado em S3 + lock em DynamoDB |
| **Auth CI→AWS** | OIDC + IAM Role | Zero access key estática — critério eliminatório |

---

## 🔐 Decisões Arquiteturais & Trade-offs

### Estratégia de Deploy: ECS Rolling Update

Optou-se pelo **Rolling Update nativo do ECS** com `minimum_healthy_percent=100` e `maximum_percent=200`.

> **Por quê não Blue/Green (CodeDeploy)?**  
> Blue/Green exige 2 Target Groups, configuração de traffic shifting, AppSpec.yml e Lambda hooks de validação — overhead desproporcional para uma task de 0.25 vCPU. O Rolling Update com `min=100%` garante zero-downtime: a task antiga só é encerrada **após** a nova passar no health check do ALB. Se falhar, o ECS mantém a versão anterior automaticamente.

### Gate de Segurança (Quality Gate)

| Severidade | Ação no Pipeline |
|---|---|
| `CRITICAL` | `exit 1` — pipeline bloqueado imediatamente |
| `HIGH` | Warning no log — não bloqueia |
| `MEDIUM` e abaixo | Ignorado |

> **Justificativa:** CRITICALs têm exploit público com CVSS ≥ 9.0. HIGHs podem ter contexto de negócio (ex: dependência sem patch disponível), portanto alertamos sem bloquear, permitindo que o time decida com evidência.

### Configuração Externa (Config Decoupling)

Nenhuma variável sensível está na imagem Docker. O ECS lê os parâmetros diretamente do **SSM Parameter Store** no momento de inicialização do container:

```
/fintech/hml/transaction/max-amount         → R$ 50.000
/fintech/prd/transaction/max-amount         → R$ 100.000
/fintech/{env}/feature/fraud-check-enabled  → false / true
```

### Kaniko vs Docker-in-Docker

Kaniko executa sem Docker daemon — elimina a necessidade de runners privilegiados (`--privileged`), reduzindo a superfície de ataque do pipeline. A autenticação no ECR é feita via `config.json` gerado com token temporário obtido por OIDC.

---

## 🔄 Pipeline Detalhado

```
┌──────────┐   ┌──────────────────┐   ┌──────────────┐   ┌──────────────┐   ┌─────────────────┐
│  test    │ → │    security      │ → │ build-image  │ → │  infra-plan  │ → │    deploy       │
│          │   │                  │   │              │   │              │   │                 │
│ mvn test │   │ semgrep (SAST)   │   │ kaniko build │   │ tf plan hml  │   │ deploy:hml      │
│ junit xml│   │ trivy fs (deps)  │   │ ecr push     │   │ tf plan prd  │   │ deploy:prd ◀ 🔒│
└──────────┘   └──────────────────┘   └──────────────┘   └──────────────┘   │ rollback:prd ◀🔒│
                                                                              └─────────────────┘
```

| Job | Trigger | Ambiente |
|---|---|---|
| `app:build-test` | MR + main | — |
| `security:sast` | MR + main | — |
| `security:dependency-scan` | MR + main | — |
| `image:build-push` | main only | ECR |
| `tf:plan:hml` | MR + main | HML |
| `tf:plan:prd` | main only | PRD |
| `deploy:hml` | main (auto) | HML |
| `deploy:prd` | main (**manual gate**) | PRD |
| `rollback:prd` | main (**manual**) | PRD |

---

## 🚀 Como Rodar Localmente

### Pré-requisitos

- Docker ≥ 24.0
- Java 17 (para rodar sem Docker)
- Maven 3.9 (opcional)

### Opção 1: Docker Compose (recomendado)

```bash
git clone https://github.com/rlsouza-cyber/devops-challenge-ecs.git
cd devops-challenge-ecs

docker compose up --build
```

### Opção 2: Maven direto

```bash
cd app
APP_TRANSACTION_MAX_AMOUNT=50000.00 \
APP_FEATURE_FRAUD_CHECK_ENABLED=false \
mvn spring-boot:run
```

### Testando a API

```bash
# Health check (usado pelo ALB)
curl http://localhost:8080/actuator/health

# Info + versão (build-info do Maven)
curl http://localhost:8080/actuator/info

# Criar transação
curl -X POST http://localhost:8080/api/v1/transactions \
  -H "Content-Type: application/json" \
  -d '{"description":"Depósito de salário","amount":5000.00,"type":"CREDIT"}'

# Swagger UI interativo
open http://localhost:8080/swagger-ui/index.html
```

### Executar testes

```bash
cd app
mvn clean test

# 16 testes: 9 service (happy path + edge cases) + 7 controller (WebMvcTest)
# Tests run: 16, Failures: 0, Errors: 0, Skipped: 0 — BUILD SUCCESS
```

---

## ⚙️ Configuração do GitLab

### Variáveis CI/CD necessárias

Adicione em **Settings → CI/CD → Variables** (sem marcar "Protected" em variáveis não sensíveis):

| Variável | Exemplo | Descrição |
|---|---|---|
| `AWS_ACCOUNT_ID` | `123456789012` | ID da conta AWS (12 dígitos) |
| `TF_STATE_BUCKET` | `swap-tf-state-hml` | Bucket S3 para Terraform state |

> Nenhuma variável `AWS_ACCESS_KEY_ID` ou `AWS_SECRET_ACCESS_KEY` deve existir — a autenticação é 100% OIDC.

### Setup AWS (uma única vez)

```bash
# 1. Bucket S3 para estado do Terraform
aws s3 mb s3://swap-tf-state-hml --region us-east-1
aws s3api put-bucket-versioning \
  --bucket swap-tf-state-hml \
  --versioning-configuration Status=Enabled

# 2. Tabela DynamoDB para lock (evita apply concorrente)
aws dynamodb create-table \
  --table-name fintech-tf-locks \
  --attribute-definitions AttributeName=LockID,AttributeType=S \
  --key-schema AttributeName=LockID,KeyType=HASH \
  --billing-mode PAY_PER_REQUEST

# 3. Primeiro apply (cria OIDC provider, roles IAM, ECR)
cd terraform/environments/hml
terraform init
terraform apply -var="image_tag=initial" \
                -var="gitlab_project_path=rlsouza-cyber/devops-challenge-ecs"
```

---

## ↩️ Rollback

Em caso de falha pós-deploy não capturada pelo health check:

**Via GitLab UI:** Executar o job `rollback:prd` com a variável:

```
ROLLBACK_IMAGE_TAG = abc1234   # SHA do commit estável
```

O job executa `terraform apply -var="image_tag=abc1234"` + `aws ecs update-service` + `ecs wait services-stable`.

**MTTR estimado:** 2-3 minutos (tempo de boot do Spring Boot + convergência do health check do ALB).

---

## 📊 Observabilidade

```
Camada 1 — Docker HEALTHCHECK
  CMD wget -qO- http://localhost:8080/actuator/health | grep UP
  interval=30s | timeout=5s | retries=3 | start_period=60s

Camada 2 — ALB Target Group Health Check
  path=/actuator/health | interval=15s | healthy_threshold=2
  → Tráfego não vai para container que não responde 200

Camada 3 — aws ecs wait services-stable
  → Pipeline aguarda convergência (bloqueante, max ~10min)
  → Job falha se ECS não estabilizar

Camada 4 — Smoke Test (PRD apenas)
  → 5 tentativas de curl /actuator/health com 15s de intervalo
  → Pipeline falha se não receber HTTP 200
```

```bash
# Logs em tempo real (CloudWatch)
aws logs tail /ecs/transaction-api/hml --follow

# Filtrando erros
aws logs filter-log-events \
  --log-group-name /ecs/transaction-api/prd \
  --filter-pattern "ERROR"
```

---

## ⚠️ Limitações Conhecidas

| Limitação | Impacto | Próximo Passo |
|---|---|---|
| Dados em memória | Perda no restart do container | RDS Aurora Serverless v2 |
| HTTP no ALB (sem TLS) | Tráfego não criptografado | ACM certificate + HTTPS listener |
| Sem rate limiting | Abuso de API possível | API Gateway WAF + throttling |
| Sem DAST | Vulnerabilidades em runtime não detectadas | OWASP ZAP no pipeline pós-HML |
| Sem distributed tracing | Debug de latência limitado | AWS X-Ray ou OpenTelemetry |
| Imagem não distroless | Surface de ataque ligeiramente maior | Migrar para `distroless/java17` com health check via exec |

## 🚀 Próximos Passos (com mais tempo)

1. **Rollback automatizado via CloudWatch Alarm** — alarme em taxa de HTTP 5XX > 5% dispara `rollback:prd` automaticamente
2. **Service Mesh** — AWS App Mesh para controle de tráfego leste-oeste entre microsserviços
3. **DAST** — OWASP ZAP integrado ao pipeline após deploy em HML
4. **Auto Scaling** — `aws_appautoscaling_*` baseado em CPU/memória do ECS
5. **SBOM** — Software Bill of Materials gerado pelo Trivy para compliance

---

*Desenvolvido por [Rodrigo Souza](https://github.com/rlsouza-cyber) · DevOps Engineering Challenge 2026*
