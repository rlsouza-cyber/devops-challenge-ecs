# 📊 Estratégia de Monitoramento e Observabilidade

## Visão Geral

A plataforma implementa uma estratégia **híbrida e em camadas** de monitoramento para garantir visibilidade completa da aplicação Java Spring Boot rodando em AWS ECS Fargate.

```
┌─────────────────────────────────────────────────────────┐
│ Camada 4: Alertas Inteligentes & Dashboards Executivos │
│           (Grafana + CloudWatch Alarms)                 │
├─────────────────────────────────────────────────────────┤
│ Camada 3: Métricas de Aplicação (Prometheus)            │
│           (Scraping: /actuator/prometheus)              │
├─────────────────────────────────────────────────────────┤
│ Camada 2: Logs Centralizados (CloudWatch Logs)          │
│           (stdout/stderr → /ecs/transaction-api/{env})  │
├─────────────────────────────────────────────────────────┤
│ Camada 1: Health Checks Locais (Docker + ALB)           │
│           (/actuator/health, Docker HEALTHCHECK)        │
└─────────────────────────────────────────────────────────┘
```

---

## 1️⃣ Camada 1: Health Checks & Liveness Probes

### Docker HEALTHCHECK

**Localização:** [Dockerfile](../Dockerfile)

```dockerfile
HEALTHCHECK --interval=30s --timeout=5s --retries=3 --start-period=10s \
  CMD curl -f http://localhost:8080/actuator/health || exit 1
```

| Parâmetro | Valor | Justificativa |
|-----------|-------|---------------|
| `--interval` | 30s | Verifica saúde a cada 30 segundos |
| `--timeout` | 5s | Timeout de resposta máximo (5s) |
| `--retries` | 3 | 3 falhas consecutivas = container restart |
| `--start-period` | 10s | Aguarda 10s para JVM iniciar |

**Endpoint Monitorado:**
```bash
GET /actuator/health HTTP/1.1
Host: localhost:8080

Response (HTTP 200):
{
  "status": "UP",
  "components": {
    "diskSpace": {
      "status": "UP",
      "details": {"total": 31232, "free": 18522, "threshold": 10485760}
    }
  }
}
```

### ALB Target Group Health Check

**Localização:** [terraform/modules/alb/main.tf](../terraform/modules/alb/main.tf)

```hcl
health_check {
  enabled             = true
  path                = "/actuator/health"
  matcher             = "200"
  interval            = 15
  timeout             = 5
  healthy_threshold   = 2
  unhealthy_threshold = 3
  port                = "8080"
}
```

| Parâmetro | Valor | Justificativa |
|-----------|-------|---------------|
| `interval` | 15s | Verifica cada 15 segundos |
| `timeout` | 5s | Resposta em até 5s |
| `healthy_threshold` | 2 | Duas respostas 200 = TARGET_HEALTHY |
| `unhealthy_threshold` | 3 | Três falhas = TARGET_UNHEALTHY (drena tráfego) |

**Comportamento:**
- ✅ Status 200 → tráfego roteado
- ❌ 3 falhas consecutivas → tráfego drenado → pode ser descrita da target group

---

## 2️⃣ Camada 2: Logs Centralizados (CloudWatch)

### CloudWatch Log Group

**Localização:** [terraform/modules/ecs/main.tf](../terraform/modules/ecs/main.tf)

```hcl
cloudwatch_log_group {
  name              = "/ecs/transaction-api/${var.environment}"
  retention_in_days = 7  # HML: 7 dias | PRD: 30 dias
}
```

### Configuração de Logs na Task Definition

```hcl
log_configuration = {
  logDriver = "awslogs"
  options = {
    awslogs-group         = "/ecs/transaction-api/${var.environment}"
    awslogs-region        = var.aws_region
    awslogs-stream-prefix = "ecs"
  }
}
```

**Resultado:**
- Task 1 → `/ecs/transaction-api/hml/ecs/task-1/{task_id}`
- Task 2 → `/ecs/transaction-api/hml/ecs/task-2/{task_id}`

### Visualização de Logs

```bash
# Ver logs em tempo real (follow mode)
aws logs tail /ecs/transaction-api/hml --follow

# Filtrar apenas erros
aws logs filter-log-events \
  --log-group-name /ecs/transaction-api/prd \
  --filter-pattern "ERROR"

# Buscar latência de uma rota específica
aws logs filter-log-events \
  --log-group-name /ecs/transaction-api/prd \
  --filter-pattern "[timestamp, request_id, level=\"INFO\", method, path=\"/api/v1/transactions\"]"
```

### Exemplo de Log Output

```
2026-07-17T15:23:45.123Z | INFO  | TransactionController | POST /api/v1/transactions - Request received
2026-07-17T15:23:45.234Z | DEBUG | TransactionService    | Validating transaction: amount=5000.00, type=CREDIT
2026-07-17T15:23:45.345Z | INFO  | TransactionService    | Transaction created: id=txn-12345, status=COMPLETED
2026-07-17T15:23:45.456Z | INFO  | TransactionController | POST /api/v1/transactions - Response 201 Created (333ms)
```

---

## 3️⃣ Camada 3: Métricas de Aplicação (Prometheus)

### Spring Boot Actuator Metrics

**Localização:** [app/pom.xml](../app/pom.xml)

```xml
<dependency>
  <groupId>org.springframework.boot</groupId>
  <artifactId>spring-boot-starter-actuator</artifactId>
</dependency>
<dependency>
  <groupId>org.springdoc</groupId>
  <artifactId>springdoc-openapi-starter-webmvc-ui</artifactId>
  <version>2.5.0</version>
</dependency>
```

### Prometheus Scrape Configuration

```yaml
# Prometheus config (exemplo, rodará em sidecar ou container separado)
global:
  scrape_interval: 15s
  evaluation_interval: 15s

scrape_configs:
  - job_name: 'transaction-api'
    static_configs:
      - targets: ['localhost:8080']
    metrics_path: '/actuator/prometheus'
```

### Métricas Coletadas

#### 1. **JVM Metrics**

```
# Memory Pools
jvm_memory_used_bytes{area="heap",id="PS Survivor Space"}
jvm_memory_max_bytes{area="heap"}
jvm_memory_usage_percent

# Garbage Collection
jvm_gc_collection_seconds_count{gc="PS Scavenge"}
jvm_gc_collection_seconds_sum
jvm_gc_pause_seconds{action="end of major GC"}

# Thread Count
jvm_threads_current
jvm_threads_peak
jvm_threads_daemon
```

**Exemplo de Query (Grafana):**
```promql
# Heap utilization over time
rate(jvm_memory_used_bytes{area="heap"}[5m])

# GC pause frequency
rate(jvm_gc_collection_seconds_count[1m])
```

#### 2. **HTTP Request Metrics**

```
# Request Duration (histograms with percentiles)
http_server_requests_seconds_bucket{method="POST",path="/api/v1/transactions",le="0.1"}
http_server_requests_seconds_bucket{method="POST",path="/api/v1/transactions",le="0.5"}
http_server_requests_seconds_bucket{method="POST",path="/api/v1/transactions",le="+Inf"}

# Request Count by Status
http_server_requests_seconds_count{method="GET",path="/actuator/health",status="200"}
http_server_requests_seconds_count{method="POST",path="/api/v1/transactions",status="400"}
http_server_requests_seconds_count{method="POST",path="/api/v1/transactions",status="500"}
```

**Exemplo de Query (Grafana):**
```promql
# Latência P95 por endpoint
histogram_quantile(0.95, rate(http_server_requests_seconds_bucket[5m])) by (path)

# Taxa de erro (5XX) por minuto
rate(http_server_requests_seconds_count{status=~"5.."}[1m])
```

#### 3. **Business Metrics**

```
# Custom metrics (se implementado)
transaction_created_total{type="CREDIT"}
transaction_created_total{type="DEBIT"}
transaction_cancelled_total
transaction_max_amount_exceeded_total
```

### Endpoint de Métricas

```bash
# Prometheus format (formato nativo)
curl http://localhost:8080/actuator/prometheus

# Resposta (sample):
# HELP jvm_memory_used_bytes The amount of used memory
# TYPE jvm_memory_used_bytes gauge
jvm_memory_used_bytes{area="heap",id="PS Eden Space"} 1.23456e8
jvm_memory_used_bytes{area="non_heap"} 5.67890e7
...

# OpenAPI metadata
curl http://localhost:8080/actuator/info

# Resposta:
{
  "app": {
    "name": "Transaction API",
    "version": "1.0.0",
    "description": "AWS ECS Fargate DevOps Challenge"
  },
  "build": {
    "timestamp": "2026-07-17T15:20:00Z",
    "version": "1.0.0"
  }
}
```

---

## 4️⃣ Camada 4: Dashboards e Alertas

### Grafana Dashboards (Recomendado)

#### Dashboard 1: JVM Health

```
Title: JVM Heap Utilization & GC Activity
Panels:
  • Heap Used / Max (gauge)
  • GC Pause Duration (histogram)
  • Thread Count (line chart)
  • GC Collections per minute (rate)
```

**Query Examples:**

```promql
# Painel 1: Current Heap Usage
jvm_memory_used_bytes{area="heap"} / jvm_memory_max_bytes{area="heap"} * 100

# Painel 2: GC Pause Duration (avg, p95, p99)
histogram_quantile(0.95, rate(jvm_gc_pause_seconds_bucket[5m]))

# Painel 3: Thread Count
jvm_threads_current
```

#### Dashboard 2: HTTP Traffic & Latency

```
Title: Transaction API - Request Metrics
Panels:
  • Requests per second (by status code)
  • Latency P50 / P95 / P99 (by endpoint)
  • Error rate (% of 5XX)
  • Success rate (% of 2XX)
```

**Query Examples:**

```promql
# Painel 1: Throughput (RPS by status)
sum(rate(http_server_requests_seconds_count[1m])) by (status)

# Painel 2: Latency percentiles
histogram_quantile(0.95, rate(http_server_requests_seconds_bucket[5m])) by (path)

# Painel 3: Error rate
(sum(rate(http_server_requests_seconds_count{status=~"5.."}[1m]))
 / sum(rate(http_server_requests_seconds_count[1m]))) * 100
```

### CloudWatch Alarms

**Localização:** [terraform/modules/ecs/main.tf](../terraform/modules/ecs/main.tf)

```hcl
# Alarm 1: High CPU Utilization
resource "aws_cloudwatch_metric_alarm" "ecs_cpu_high" {
  alarm_name          = "transaction-api-cpu-high"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "CPUUtilization"
  namespace           = "AWS/ECS"
  period              = "60"
  statistic           = "Average"
  threshold           = "80"
  alarm_actions       = [aws_sns_topic.alerts.arn]
}

# Alarm 2: High Memory Utilization
resource "aws_cloudwatch_metric_alarm" "ecs_memory_high" {
  alarm_name          = "transaction-api-memory-high"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "MemoryUtilization"
  namespace           = "AWS/ECS"
  period              = "60"
  statistic           = "Average"
  threshold           = "85"
  alarm_actions       = [aws_sns_topic.alerts.arn]
}

# Alarm 3: Target Group Unhealthy
resource "aws_cloudwatch_metric_alarm" "alb_target_unhealthy" {
  alarm_name          = "transaction-api-target-unhealthy"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "1"
  metric_name         = "UnHealthyHostCount"
  namespace           = "AWS/ApplicationELB"
  period              = "60"
  statistic           = "Average"
  threshold           = "0"
  alarm_actions       = [aws_sns_topic.alerts.arn]
}

# Alarm 4: ALB 5XX Errors
resource "aws_cloudwatch_metric_alarm" "alb_5xx_errors" {
  alarm_name          = "transaction-api-5xx-errors"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "HTTPCode_Target_5XX_Count"
  namespace           = "AWS/ApplicationELB"
  period              = "60"
  statistic           = "Sum"
  threshold           = "10"
  alarm_actions       = [aws_sns_topic.alerts.arn]
}
```

### Notificações

```hcl
# SNS Topic para alertas
resource "aws_sns_topic" "alerts" {
  name = "transaction-api-alerts"
}

resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = "devops-team@fintech.com"
}
```

---

## 📈 Matriz de Métricas Críticas

| Métrica | Threshold | Ação | Ferramenta |
|---------|-----------|------|-----------|
| CPU Utilization | > 80% | Scale up + Slack alert | CloudWatch |
| Memory Utilization | > 85% | Investigate memory leak + Slack alert | CloudWatch |
| Heap Used | > 90% | Alert + Heap dump | Prometheus |
| GC Pause Time (p99) | > 500ms | Investigate GC tuning | Prometheus/Grafana |
| Error Rate (5XX) | > 1% | Page on-call + Rollback ready | Prometheus/CloudWatch |
| Response Latency (p95) | > 1s | Trace slow queries | Prometheus/Grafana |
| Target Unhealthy | > 0 | Immediate investigation + restart | CloudWatch |
| HTTP 4XX Rate | > 5% | Review API input validation | Prometheus |

---

## 🚀 Verificação Pós-Deploy

### Smoke Test (Pipeline Stage 6)

```bash
#!/bin/bash
set -e

echo "🔍 Verificando saúde da aplicação..."

for attempt in {1..5}; do
  response=$(curl -s -o /dev/null -w "%{http_code}" http://$ALB_DNS/actuator/health)
  
  if [ "$response" = "200" ]; then
    echo "✅ Health check passou (HTTP $response)"
    break
  else
    echo "⏳ Tentativa $attempt/5 - HTTP $response (aguardando...)"
    sleep 15
  fi
done

if [ "$response" != "200" ]; then
  echo "❌ Smoke test falhou após 5 tentativas"
  exit 1
fi

echo "📊 Verificando métricas iniciais..."
curl -s http://$ALB_DNS/actuator/prometheus | head -20
```

### Verificação Manual

```bash
# 1. Health check
curl http://<ALB_DNS>/actuator/health -i

# 2. Application info
curl http://<ALB_DNS>/actuator/info | jq

# 3. Prometheus metrics
curl http://<ALB_DNS>/actuator/prometheus | grep "jvm_memory_used"

# 4. View CloudWatch logs
aws logs tail /ecs/transaction-api/prd --follow

# 5. Check ECS task status
aws ecs describe-tasks \
  --cluster fintech-cluster \
  --tasks <task_arn> | jq .tasks[0].lastStatus
```

---

## 📚 Referências & Documentação

- [Spring Boot Actuator Docs](https://spring.io/guides/gs/actuator-service/)
- [Prometheus Query Language](https://prometheus.io/docs/prometheus/latest/querying/basics/)
- [Grafana Dashboard Best Practices](https://grafana.com/docs/grafana/latest/)
- [AWS CloudWatch Alarms](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/AlarmThatSendsEmail.html)
- [ECS CloudWatch Container Insights](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/ContainerInsights.html)

---

*Last Updated: 2026-07-17 | DevOps Challenge 2026*
