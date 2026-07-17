# 🚀 Deployment Runbook & Troubleshooting

## Overview

Este documento fornece instruções passo-a-passo para deploy, validação e troubleshooting da aplicação Transaction API no AWS ECS Fargate.

---

## 1️⃣ Deployment HML (Homologação)

### Prerequisites

- AWS CLI v2 configurado com credenciais
- Terraform 1.8+ instalado
- Git configurado com acesso ao repositório

### Step 1: Validar Código Localmente

```bash
# Clone do repositório
git clone https://github.com/rlsouza-cyber/devops-challenge-ecs.git
cd devops-challenge-ecs

# Executar testes
cd app
mvn clean test package

# Verificar resultado
# [INFO] BUILD SUCCESS
# [INFO] Tests run: 16, Failures: 0, Errors: 0

# Construir imagem Docker
docker build -t devops-challenge-ecs:local .

# Testar localmente
docker compose up --build
curl http://localhost:8080/actuator/health
# {"status":"UP"}
```

### Step 2: Deploy Infrastructure (Terraform)

```bash
# Navegar para ambiente HML
cd terraform/environments/hml

# Inicializar backend (primeira vez)
terraform init \
  -backend-config="bucket=fintech-tf-state-hml" \
  -backend-config="key=hml/terraform.tfstate" \
  -backend-config="region=us-east-1"

# Planejar deployment
terraform plan \
  -var="image_tag=initial" \
  -var="gitlab_project_path=rlsouza-cyber/devops-challenge-ecs" \
  -out=tfplan

# Revisar plano (verificar se está correto)
# Expected: Create aws_ecr_repository, aws_ecs_cluster, aws_ecs_service, etc.

# Aplicar plano
terraform apply tfplan

# Outputs esperados:
# alb_dns_name = "fintech-alb-hml-123456789.us-east-1.elb.amazonaws.com"
# ecr_repository_url = "123456789012.dkr.ecr.us-east-1.amazonaws.com/transaction-api"
```

### Step 3: Validar Deployment

```bash
# Aguardar ECS service estar "RUNNING"
aws ecs wait services-running \
  --cluster fintech-cluster-hml \
  --services transaction-api-hml \
  --region us-east-1

# Verificar tasks
aws ecs describe-tasks \
  --cluster fintech-cluster-hml \
  --tasks $(aws ecs list-tasks --cluster fintech-cluster-hml --query 'taskArns[0]' --output text) \
  --region us-east-1 \
  --query 'tasks[0].[taskArn,lastStatus,desiredStatus]'

# Testar health check
ALB_DNS=$(aws elbv2 describe-load-balancers \
  --query 'LoadBalancers[?LoadBalancerName==`fintech-alb-hml`].DNSName' \
  --output text)

curl -i http://$ALB_DNS/actuator/health
# Expected: HTTP 200 OK
# {"status":"UP"}

# Testar endpoint de aplicação
curl -X POST http://$ALB_DNS/api/v1/transactions \
  -H "Content-Type: application/json" \
  -d '{"description":"Test","amount":1000,"type":"CREDIT"}'

# Expected: HTTP 201 Created
```

### Step 4: Ver Logs

```bash
# Logs em tempo real
aws logs tail /ecs/transaction-api/hml --follow

# Filtrar por nível
aws logs filter-log-events \
  --log-group-name /ecs/transaction-api/hml \
  --filter-pattern "ERROR"

# Buscar padrão específico
aws logs filter-log-events \
  --log-group-name /ecs/transaction-api/hml \
  --filter-pattern "TransactionService"
```

---

## 2️⃣ Deployment PRD (Produção)

### Prerequisites

- Deployment HML validado ✅
- Testes de integração passando
- Aprovação de segurança (Semgrep + Trivy)

### Step 1: Manual Gate (GitLab UI)

1. Acesse GitLab: https://gitlab.com/rlsouza-cyber/devops-challenge-ecs
2. Vá em **CI/CD → Pipelines**
3. Clique no pipeline da branch `main`
4. Localize o stage `deploy:prd`
5. Clique em **Play** (▶️) para disparar manualmente

### Step 2: Pipeline Executa

```bash
# Pipeline stages na ordem:
# 1. TEST              ✓
# 2. SECURITY          ✓
# 3. BUILD-IMAGE       ✓ (push ECR)
# 4. CONTAINER-SCAN    ✓
# 5. INFRA-PLAN (prd)  ✓ (artifact: tfplan)
# 6. DEPLOY (prd)      ⏳ (waiting for manual trigger)
```

### Step 3: Smoke Test Automático

Após deploy, o pipeline executa:

```bash
#!/bin/bash
# Script from .gitlab-ci.yml

for i in {1..5}; do
  HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" \
    http://$ALB_PRD_DNS/actuator/health)
  
  if [ "$HTTP_CODE" = "200" ]; then
    echo "✅ PRD Health Check OK (HTTP $HTTP_CODE)"
    exit 0
  fi
  
  echo "⏳ Attempt $i/5 - Waiting..."
  sleep 15
done

echo "❌ Smoke test failed"
exit 1
```

### Step 4: Validar PRD

```bash
# Obter ALB DNS de PRD
ALB_PRD_DNS=$(aws elbv2 describe-load-balancers \
  --query 'LoadBalancers[?LoadBalancerName==`fintech-alb-prd`].DNSName' \
  --output text)

# Health check
curl -i http://$ALB_PRD_DNS/actuator/health

# Testar transações
curl -X POST http://$ALB_PRD_DNS/api/v1/transactions \
  -H "Content-Type: application/json" \
  -d '{
    "description":"Payment to Invoice #12345",
    "amount":50000,
    "type":"DEBIT"
  }'

# Expected: HTTP 201 Created
# Response: {"id":"txn-xxxxx","status":"COMPLETED","..."}

# Logs PRD
aws logs tail /ecs/transaction-api/prd --follow
```

---

## 3️⃣ Rollback Strategy

### Cenário: Deployment Problemático

Se PRD apresentar erros pós-deploy:

### Quick Rollback (Manual)

```bash
# Opção 1: Via GitLab UI
# 1. CI/CD → Pipelines → main branch
# 2. Clique no pipeline anterior (último commit estável)
# 3. Clique em **Rollback** (se disponível)

# Opção 2: Via Manual Job
# 1. Vá ao pipeline atual
# 2. Clique em "rollback:prd"
# 3. Configure variável: ROLLBACK_IMAGE_TAG = <commit_sha_anterior>
# 4. Clique em Play (▶️)

# Opção 3: Manual AWS CLI
PREVIOUS_IMAGE_TAG="abc12345"  # SHA anterior estável

aws ecs update-service \
  --cluster fintech-cluster-prd \
  --service transaction-api-prd \
  --force-new-deployment \
  --task-definition transaction-api-prd:$(aws ecs describe-task-definition \
    --task-definition transaction-api-prd \
    --query 'taskDefinition.revision' --output text)

# Aguardar estabilização
aws ecs wait services-stable \
  --cluster fintech-cluster-prd \
  --services transaction-api-prd

# MTTR (Mean Time To Recovery): ~2-3 minutos
```

---

## 4️⃣ Troubleshooting Common Issues

### Issue 1: Tasks Não Iniciam (CrashLoopBackOff)

**Sintomas:**
```
Task Status: STOPPED | lastStatus: STOPPED
Container Status: STOPPED
Exit Code: 1
```

**Diagnóstico:**

```bash
# Ver logs da task
aws logs tail /ecs/transaction-api/hml | grep "ERROR"

# Possíveis causas:
# 1. Imagem não encontrada em ECR
# 2. SSM Parameter não existe
# 3. Falta de permissão IAM
```

**Solução:**

```bash
# Verificar imagem em ECR
aws ecr describe-images \
  --repository-name transaction-api \
  --query 'imageDetails[].[imageTags,imagePushedAt]'

# Verificar SSM Parameter
aws ssm get-parameter \
  --name "/fintech/hml/transaction/max-amount" \
  --with-decryption

# Se faltar, criar:
aws ssm put-parameter \
  --name "/fintech/hml/transaction/max-amount" \
  --value "50000" \
  --type "String"

# Reiniciar task
aws ecs update-service \
  --cluster fintech-cluster-hml \
  --service transaction-api-hml \
  --force-new-deployment
```

### Issue 2: Health Check Falha (Unhealthy Target)

**Sintomas:**
```
ALB Target Group Status: Unhealthy
HTTP Response: 503 Service Unavailable
```

**Diagnóstico:**

```bash
# Ver logs da aplicação
aws logs tail /ecs/transaction-api/hml --follow

# Verificar conectividade
curl -v http://localhost:8080/actuator/health

# Check Port
netstat -tlnp | grep 8080
```

**Soluções:**

```bash
# 1. Aumentar start-period (esperar JVM iniciar)
# Editar: terraform/modules/ecs/main.tf
start_period = 30  # aumentar de 10 para 30 segundos

# 2. Verificar logs por erro de startup
aws logs filter-log-events \
  --log-group-name /ecs/transaction-api/hml \
  --filter-pattern "Exception"

# 3. Reapply terraform
terraform apply -auto-approve
```

### Issue 3: Latência Alta em PRD

**Sintomas:**
```
Latência P95 > 2 segundos
Error Rate > 5%
CPU Utilization: 95%
```

**Diagnóstico:**

```bash
# Ver métricas Prometheus
curl http://$ALB_DNS/actuator/prometheus \
  | grep "http_server_requests_seconds_bucket"

# Verificar GC pauses
curl http://$ALB_DNS/actuator/prometheus \
  | grep "jvm_gc_pause_seconds"

# Verificar heap usage
curl http://$ALB_DNS/actuator/prometheus \
  | grep "jvm_memory_used_bytes"
```

**Soluções:**

```bash
# 1. Escalar tasks de 1 para 2
terraform apply -var="desired_count=2"

# 2. Aumentar recursos (CPU/Memory)
# Editar: terraform/environments/prd/main.tf
cpu    = 512  # aumentar de 256
memory = 1024 # aumentar de 512

# 3. Otimizar JVM heap
# Editar: Dockerfile
ENV JAVA_OPTS="-Xmx256m -XX:+UseG1GC"

# 4. Implementar cache (Redis)
# Future enhancement
```

### Issue 4: Deployment Lento (Terraform Apply > 15 min)

**Diagnóstico:**

```bash
# Ver progresso
terraform apply -var="...=" -lock-timeout=30m

# Se travado, remover lock
aws dynamodb delete-item \
  --table-name terraform-locks \
  --key '{"LockID":{"S":"fintech-tf-state-prd"}}'

# Retry
terraform apply
```

---

## 5️⃣ Maintenance & Escalation

### Daily Checks

```bash
#!/bin/bash

echo "🔍 Daily Health Checks"

# 1. Check tasks status
aws ecs describe-services \
  --cluster fintech-cluster-prd \
  --services transaction-api-prd \
  --query 'services[0].[desiredCount,runningCount,pendingCount]'

# Expected: desiredCount == runningCount, pendingCount = 0

# 2. Check ALB targets
aws elbv2 describe-target-health \
  --target-group-arn <target_group_arn> \
  --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State]'

# Expected: All HEALTHY

# 3. Check error rate (last hour)
aws cloudwatch get-metric-statistics \
  --namespace AWS/ApplicationELB \
  --metric-name HTTPCode_Target_5XX_Count \
  --start-time $(date -u -d '1 hour ago' +%Y-%m-%dT%H:%M:%S) \
  --end-time $(date -u +%Y-%m-%dT%H:%M:%S) \
  --period 300 \
  --statistics Sum

# 4. Check logs for warnings
aws logs filter-log-events \
  --log-group-name /ecs/transaction-api/prd \
  --filter-pattern "[ERROR,WARN]" \
  --start-time $(($(date +%s) - 3600)) \
  --query 'events[*].message'
```

### On-Call Escalation

**Level 1 - DevOps Engineer:**
- Health check falha → check logs
- Latência alta → scale up
- Memory leak → heap dump + analyze

**Level 2 - Platform Engineer:**
- RDS connection issue → database team
- VPC routing problem → networking team
- IAM permission issue → security team

**Level 3 - Incident Manager:**
- Cascade failure across regions
- Data loss / corruption
- Major outage (> 30 min)

---

## 📞 Emergency Contacts

| Role | Slack | Phone |
|------|-------|-------|
| DevOps Team | #devops-alerts | +55 1234-5678 |
| Database Team | #database-on-call | +55 1234-5679 |
| Security Team | #security-incident | +55 1234-5680 |

---

## ✅ Deployment Checklist

```bash
# Pre-Deployment
☐ All tests passing (16/16)
☐ Security scans OK (Semgrep + Trivy)
☐ Terraform plan reviewed
☐ Code review approved
☐ Change ticket created

# During Deployment
☐ Pipeline running without errors
☐ ECR image pushed successfully
☐ Container scan passed
☐ Terraform apply completed
☐ Smoke tests passing

# Post-Deployment
☐ Health check endpoints responding
☐ Business transactions working
☐ Logs aggregating normally
☐ Metrics visible in Prometheus/Grafana
☐ No high-priority alarms firing
☐ Change ticket marked complete

# Rollback Readiness (if needed)
☐ Previous stable image tag identified
☐ Rollback job ready to trigger
☐ MTTR target: 3 minutes
```

---

*Last Updated: 2026-07-17 | For emergencies, page on-call DevOps engineer*
