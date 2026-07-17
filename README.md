# 🏦 Fintech Transaction API — DevOps Challenge (GitLab CI/CD + AWS ECS Fargate)

**Autor:** Rodrigo Souza ([@rlsouza-cyber](https://github.com/rlsouza-cyber))  
**Stack:** Java 17 · Spring Boot 3.2 · GitLab CI/CD · AWS ECS Fargate · ECR · Terraform · SSM

---

## 📋 Índice

1. [Visão Geral da Solução](#visão-geral)
2. [Arquitetura](#arquitetura)
3. [Aplicação Java](#aplicação-java)
4. [Pipeline CI/CD (.gitlab-ci.yml)](#pipeline-cicd)
5. [Segurança](#segurança)
6. [Infraestrutura como Código (Terraform)](#iac)
7. [Deploy e Rollback](#deploy-e-rollback)
8. [Observabilidade](#observabilidade)
9. [Como Rodar Localmente](#demo-local)
10. [Configuração do GitLab](#configuração-gitlab)
11. [Decisões Técnicas e Trade-offs](#decisões-técnicas)
12. [Limitações e Próximos Passos](#limitações)

---

## Visão Geral

Esta solução entrega um pipeline CI/CD completo que leva uma aplicação Java (Spring Boot) desde o commit até rodando no **AWS ECS Fargate**, de forma **automatizada, segura e repetível**.

### O que foi entregue

| Componente | Detalhe |
|---|---|
| Aplicação Java | Spring Boot 3.2 — CRUD de transações + Actuator |
| Testes | 14 casos (service + controller), happy path + edge cases |
| Dockerfile | Multi-stage (Maven builder → JRE Alpine) |
| Pipeline | 7 stages: build → SAST → dep-scan → build-image → container-scan → push → deploy |
| Segurança AWS | OIDC (sem access key estática) + roles com least privilege |
| IaC | Terraform modular: ECR, ECS Fargate, ALB, IAM OIDC, SSM |
| Ambientes | HML (automático) e PRD (gate de aprovação manual) |
| Rollback | Job `rollback:prd` manual com `ROLLBACK_IMAGE_TAG` |
| Demo local | `docker-compose up` — sem dependência de AWS |

---

## Arquitetura

```
┌─────────────────────────────────────────────────────────────────────────┐
│                        GitLab CI/CD Pipeline                            │
│                                                                         │
│  commit → [build+test] → [SAST] → [dep-scan] → [docker build] →        │
│           [container-scan] → [push ECR] → [tf plan] →                  │
│           [deploy HML (auto)] → [deploy PRD (manual gate)]             │
└──────────────────────────────────┬──────────────────────────────────────┘
                                   │ OIDC (JWT)
                                   ▼
┌─────────────────────────────────────────────────────────────────────────┐
│                            AWS (us-east-1)                              │
│                                                                         │
│   Internet → ALB (:80) → ECS Fargate → container(:8080)                │
│                             │                                           │
│               ┌─────────────┤                                           │
│               ▼             ▼                                           │
│           ECR (imagens)  SSM Parameter Store (configs)                  │
│               │             │                                           │
│           CloudWatch     KMS (encryp)                                   │
│           (logs + metrics)                                              │
└─────────────────────────────────────────────────────────────────────────┘
```

### Fluxo de Segredos (Zero credenciais hardcoded)

```
GitLab CI → JWT (OIDC) → AWS STS AssumeRoleWithWebIdentity
                          → Role IAM temporária (1h TTL)
                          → Permissões mínimas por ambiente
```

---

## Aplicação Java

### Endpoints

| Método | Endpoint | Descrição |
|--------|----------|-----------|
| `POST` | `/api/v1/transactions` | Cria uma nova transação |
| `GET`  | `/api/v1/transactions` | Lista todas as transações |
| `GET`  | `/api/v1/transactions/{id}` | Busca por ID |
| `DELETE` | `/api/v1/transactions/{id}` | Cancela uma transação |
| `GET`  | `/actuator/health` | Health check (usado pelo ALB) |
| `GET`  | `/actuator/info` | Versão, build time, nome |

### Exemplo de uso

```bash
# Criar transação
curl -X POST http://localhost:8080/api/v1/transactions \
  -H "Content-Type: application/json" \
  -d '{"description": "Salary deposit", "amount": 5000.00, "type": "CREDIT"}'

# Resposta
{
  "id": "550e8400-e29b-41d4-a716-446655440000",
  "description": "Salary deposit",
  "amount": 5000.00,
  "type": "CREDIT",
  "status": "COMPLETED",
  "createdAt": "2026-07-17T14:00:00Z"
}

# Buscar por ID
curl http://localhost:8080/api/v1/transactions/550e8400-e29b-41d4-a716-446655440000

# Cancelar
curl -X DELETE http://localhost:8080/api/v1/transactions/550e8400-e29b-41d4-a716-446655440000

# Health check
curl http://localhost:8080/actuator/health
# → {"status":"UP"}
```

### Configuração Externa (SSM Parameter Store)

A aplicação **não tem configuração sensível hardcoded**. As variáveis de negócio são injetadas pelo ECS via SSM Parameter Store:

| Variável de Ambiente | Parâmetro SSM | Default |
|---|---|---|
| `APP_TRANSACTION_MAX_AMOUNT` | `/fintech/{env}/transaction/max-amount` | `100000.00` |
| `APP_FEATURE_FRAUD_CHECK_ENABLED` | `/fintech/{env}/feature/fraud-check-enabled` | `false` |

---

## Pipeline CI/CD

### Estágios e Responsabilidades

```yaml
stages:
  - build        # Maven test + package → JUnit XML no GitLab
  - security     # SAST (Semgrep) + Dependency Scan (Trivy fs)
  - package      # Docker build + Container Scan (Trivy) + Push ECR
  - infra-plan   # Terraform plan (visível em MR) 
  - deploy-hml   # Terraform apply + ECS update (automático na main)
  - deploy-prd   # Manual gate → Terraform apply + ECS update + smoke test
```

### Regras de Execução (rules)

| Trigger | Estágios Executados |
|---|---|
| Merge Request | `build`, `security`, `infra-plan` (plan only) |
| Push na `main` | Todos, até `deploy-hml` automático |
| Aprovação Manual | `deploy-prd`, `rollback:prd` |

---

## Segurança

### Autenticação AWS — OIDC (sem access keys)

```
❌ NÃO FAZEMOS (critério eliminatório):
  AWS_ACCESS_KEY_ID=AKIA...
  AWS_SECRET_ACCESS_KEY=secret...

✅ FAZEMOS (OIDC):
  default:
    id_tokens:
      AWS_OIDC_TOKEN:
        aud: "https://gitlab.com"
```

O GitLab gera um JWT assinado para cada job. O pipeline troca esse JWT por credenciais temporárias AWS (TTL: 1 hora) via `sts:AssumeRoleWithWebIdentity`.

### Política de Corte de Vulnerabilidades

| Severidade | Ação |
|---|---|
| `CRITICAL` | **Pipeline falha** (exit 1) — zero tolerância |
| `HIGH` | Warning no log — não bloqueia |
| `MEDIUM` e abaixo | Ignorado |

**Justificativa:** CRITICALs têm exploit público com CVSS ≥ 9.0, representam risco imediato. HIGHs podem exigir contexto de negócio (ex: dependência sem patch disponível), portanto alertamos mas não bloqueamos, permitindo que o time tome a decisão.

### Ferramentas de Segurança

| Ferramenta | Uso | Stage |
|---|---|---|
| Semgrep | SAST — análise estática de código Java | `security` |
| Trivy fs | Dependency scanning — vulnerabilidades no pom.xml | `security` |
| Trivy image | Container scanning — scan da imagem final | `package` |
| ECR Scan | Scan adicional automático no push | Contínuo |

---

## IaC

### Estrutura Terraform

```
terraform/
├── modules/          # Módulos reutilizáveis
│   ├── ecr/         # Repositório ECR + lifecycle policy
│   ├── ecs/         # Cluster + Task Definition + Service + SSM
│   ├── alb/         # ALB + Target Group + Health Check
│   └── iam/         # Role OIDC (GitLab→AWS) + Task Execution Role
└── environments/     # Um diretório por ambiente
    ├── hml/          # Configuração de homologação
    └── prd/          # Configuração de produção
```

### Backend Remoto de State

```hcl
backend "s3" {
  bucket         = "fintech-tf-state-{env}"  # Estado no S3
  key            = "{env}/terraform.tfstate"
  region         = "us-east-1"
  encrypt        = true
  dynamodb_table = "fintech-tf-locks"        # Lock no DynamoDB
}
```

**Por que não commitar o state:** O state contém dados sensíveis (ARNs, IPs, IDs de recursos). O lock no DynamoDB previne apply concorrente (race condition).

### Separação de Ambientes

| Aspecto | HML | PRD |
|---|---|---|
| `desired_count` | 1 task | 2 tasks (HA) |
| `max_transaction_amount` | R$ 50.000 | R$ 100.000 |
| `fraud_check_enabled` | false | true |
| `deletion_protection` | false | true |
| Deploy | Automático (main) | Manual (gate) |
| `internal` (ALB) | false | false (pode ser true se houver API Gateway) |

---

## Deploy e Rollback

### Estratégia: ECS Rolling Update

**Escolha:** Rolling Update nativo do ECS com `minimum_healthy_percent=100` e `maximum_percent=200`.

**Justificativa vs. Blue/Green:**
- Blue/Green (CodeDeploy) exige 2x target groups, configuração de traffic shifting e lambda hooks — complexidade desproporcional para uma task de 0.25 vCPU
- Rolling Update com `min=100%` garante zero-downtime: a task antiga só é encerrada **após** a nova passar no health check do ALB
- Rollback automático: se a nova task não passar no health check, o ECS mantém a versão anterior (não termina)

### Rollback Manual

```bash
# Via GitLab UI: executar job rollback:prd com variável:
ROLLBACK_IMAGE_TAG=abc1234   # SHA do commit estável

# O job executa:
terraform apply -var="image_tag=abc1234"
aws ecs update-service --force-new-deployment
aws ecs wait services-stable
```

**MTTR estimado:** 2-3 minutos (tempo de boot do Spring Boot + health check convergência).

---

## Observabilidade

### Health Check em Camadas

```
Camada 1: Docker HEALTHCHECK
  → CMD wget -qO- http://localhost:8080/actuator/health | grep UP
  → interval=30s, timeout=5s, retries=3

Camada 2: ALB Target Group Health Check
  → path=/actuator/health, interval=15s, threshold=2
  → Se falhar: tráfego não vai para o container

Camada 3: aws ecs wait services-stable
  → Pipeline aguarda convergência (max 10min)
  → Job falha se ECS não estabilizar

Camada 4: Smoke Test (PRD)
  → curl /actuator/health (5 tentativas, 10s intervalo)
  → Pipeline falha se aplicação não responder 200
```

### Logs no CloudWatch

```bash
# Ver logs em tempo real
aws logs tail /ecs/transaction-api/prd --follow

# Buscar erros
aws logs filter-log-events \
  --log-group-name /ecs/transaction-api/prd \
  --filter-pattern "ERROR"
```

---

## Demo Local

### Pré-requisitos

- Docker + Docker Compose
- Java 17 (opcional — para rodar sem Docker)
- Maven 3.9+ (opcional)

### Opção 1: Docker Compose (recomendado)

```bash
# Clone do repositório
git clone https://github.com/rlsouza-cyber/devops-challenge-ecs.git
cd devops-challenge-ecs

# Subir a aplicação
docker-compose up --build

# Testar
curl http://localhost:8080/actuator/health
curl -X POST http://localhost:8080/api/v1/transactions \
  -H "Content-Type: application/json" \
  -d '{"description": "Test", "amount": 100.00, "type": "CREDIT"}'
```

### Opção 2: Maven local

```bash
cd app
mvn clean spring-boot:run

# Ou com variáveis de ambiente customizadas
APP_TRANSACTION_MAX_AMOUNT=5000.00 \
APP_FEATURE_FRAUD_CHECK_ENABLED=true \
mvn spring-boot:run
```

### Opção 3: Jar compilado

```bash
cd app
mvn clean package
java -jar target/transaction-api-1.0.0.jar
```

### Executar testes

```bash
cd app
mvn clean test

# Relatório de testes
open target/site/surefire-report.html  # macOS
xdg-open target/site/surefire-report.html  # Linux
```

---

## Configuração do GitLab

### Variáveis CI/CD necessárias (Settings → CI/CD → Variables)

| Variável | Tipo | Descrição |
|---|---|---|
| `AWS_ACCOUNT_ID` | Variable | ID da conta AWS (12 dígitos) |
| `TF_STATE_BUCKET` | Variable | Nome do bucket S3 para Terraform state |
| `CI_DEFAULT_BRANCH` | Variable | `main` |

> **Nenhuma** variável `AWS_ACCESS_KEY_ID` ou `AWS_SECRET_ACCESS_KEY` deve existir — a autenticação é 100% OIDC.

### Setup AWS (uma vez por conta)

```bash
# 1. Criar bucket S3 para Terraform state
aws s3 mb s3://fintech-tf-state-hml --region us-east-1
aws s3api put-bucket-versioning \
  --bucket fintech-tf-state-hml \
  --versioning-configuration Status=Enabled

# 2. Criar tabela DynamoDB para lock do Terraform
aws dynamodb create-table \
  --table-name fintech-tf-locks \
  --attribute-definitions AttributeName=LockID,AttributeType=S \
  --key-schema AttributeName=LockID,KeyType=HASH \
  --billing-mode PAY_PER_REQUEST \
  --region us-east-1

# 3. Primeiro apply (cria OIDC provider + roles + ECR)
cd terraform/environments/hml
terraform init
terraform apply -var="image_tag=initial" -var="gitlab_project_path=rlsouza-cyber/devops-challenge-ecs"
```

---

## Decisões Técnicas

### Por que ECS Fargate e não EKS?

O desafio especifica ECS Fargate, e para uma única API Spring Boot, Fargate é a escolha correta: sem overhead de nó de worker, escala para zero quando não há demanda, e pricing por vCPU/memória por segundo — ideal para ambientes de teste e cargas previsíveis.

### Por que Rolling Update e não Blue/Green?

Blue/Green com CodeDeploy exige: 2 target groups, listener rules de roteamento, Lambda hooks para health check, e configuração do AppSpec.yml. Toda essa complexidade faz sentido para aplicações com tráfego intenso onde o switch precisa ser atômico. Para este desafio, Rolling Update com `min_healthy_percent=100` entrega zero-downtime com muito menos configuração operacional.

### Por que Semgrep para SAST?

Semgrep tem regras prontas para Java/Spring Boot (OWASP Top 10, injection, deserialization) e é open-source. Alternativas: SpotBugs (mais profundo, mais lento), Checkmarx (pago). Para o contexto do desafio, Semgrep oferece o melhor custo-benefício.

### Por que eclipse-temurin:17-jre-alpine e não distroless?

`distroless/java17-debian12` é 15% menor, mas não tem shell — impossível usar `HEALTHCHECK CMD` com `wget` ou `curl`. A alternativa seria Health Check via Java process, mais complexo. `eclipse-temurin:17-jre-alpine` (~70MB) é um bom balance entre tamanho, segurança e operabilidade. Em produção real, distroless seria a escolha final com health check via exec probe do Kubernetes/ECS.

### Por que SSM Parameter Store e não Secrets Manager?

SSM Parameter Store com tipo `SecureString` (KMS) é suficiente para este caso de uso e está dentro do Free Tier. Secrets Manager ($0.40/segredo/mês + $0.05/10k chamadas) é mais adequado para credenciais de banco de dados que precisam de rotação automática — funcionalidade não necessária aqui.

---

## Limitações

| Limitação | Impacto | Próximo Passo |
|---|---|---|
| Dados em memória | Perda de dados ao reiniciar o container | Adicionar RDS PostgreSQL ou DynamoDB |
| HTTP (sem TLS) | Tráfego não criptografado no ALB | ACM certificate + HTTPS listener |
| Sem rate limiting | Vulnerável a abuso de API | API Gateway ou WAF na frente do ALB |
| Monorepo simples | Não escala para múltiplos serviços | Estrutura multi-projeto com Maven parent POM |
| Sem distributed tracing | Debug de latência limitado | AWS X-Ray ou OpenTelemetry |
| ALB público em PRD | Surface de ataque maior | API Gateway WAF + ALB interno |

### Com mais tempo, eu implementaria

1. **RDS Aurora Serverless v2** para persistência real
2. **HTTPS com ACM** — certificado gratuito + redirect HTTP→HTTPS
3. **Auto Scaling** do ECS baseado em CPU/memória (`aws_appautoscaling_*`)
4. **API Gateway WAF** com rate limiting e regras OWASP
5. **Dead Letter Queue (SQS)** para transações assíncronas
6. **Testes de integração** no pipeline (Testcontainers)
7. **Smoke tests** mais robustos (JMeter/k6 básico)
8. **SBOM (Software Bill of Materials)** gerado pelo Trivy para compliance

---

## Estrutura do Repositório

```
devops-challenge-ecs/
├── .gitlab-ci.yml              # Pipeline completo (7 stages)
├── README.md                   # Este arquivo
├── docker-compose.yml          # Demo local sem AWS
├── app/
│   ├── Dockerfile              # Multi-stage: Maven builder → JRE Alpine
│   ├── pom.xml                 # Spring Boot 3.2 + Actuator + Validation
│   └── src/
│       ├── main/java/com/fintech/
│       │   ├── Application.java
│       │   ├── controller/TransactionController.java
│       │   ├── service/TransactionService.java
│       │   ├── model/{Transaction,TransactionRequest}.java
│       │   └── exception/{GlobalExceptionHandler,...}.java
│       ├── main/resources/application.yml
│       └── test/java/com/fintech/
│           ├── service/TransactionServiceTest.java    # 8 casos
│           └── controller/TransactionControllerTest.java  # 6 casos
└── terraform/
    ├── modules/
    │   ├── ecr/    # ECR + lifecycle policy
    │   ├── ecs/    # Cluster + Task + Service + SSM + CW logs
    │   ├── alb/    # ALB + Target Group + Health Check
    │   └── iam/    # OIDC role (GitLab→AWS) + ECS execution role
    └── environments/
        ├── hml/    # HML: 1 task, max R$50k, fraud=false
        └── prd/    # PRD: 2 tasks, max R$100k, fraud=true
```

---

## Referências

- [AWS ECS Fargate — Rolling Update](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/deployment-type-ecs.html)
- [GitLab CI/CD — OIDC with AWS](https://docs.gitlab.com/ee/ci/cloud_services/aws/)
- [Spring Boot Actuator](https://docs.spring.io/spring-boot/reference/actuator/)
- [Trivy — Aqua Security](https://github.com/aquasecurity/trivy)
- [Semgrep Rules for Java](https://semgrep.dev/p/java)

---

*Rodrigo Souza · [github.com/rlsouza-cyber](https://github.com/rlsouza-cyber) · DevOps Challenge 2026*
