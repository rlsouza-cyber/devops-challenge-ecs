# Prometheus & Grafana Monitoring Setup

Complete monitoring stack for Transaction API with Prometheus, Grafana, and AlertManager.

## 📁 Directory Structure

```
monitoring/
├── prometheus.yml               # Prometheus configuration (scrape targets, intervals)
├── prometheus-alerts.yml        # Alert rules (CPU, memory, latency, error rate)
├── alertmanager.yml             # Alert routing (Slack, PagerDuty, Email)
├── grafana-datasources.yml      # Grafana datasource provisioning
├── grafana-provisioning.yml     # Grafana dashboard provisioning
└── grafana-dashboards/
    └── transaction-api.json     # Pre-built dashboard with 8 key panels

docker-compose-monitoring.yml   # Complete stack definition
```

## 🚀 Quick Start

### 1. Start the Complete Stack

```bash
# Navigate to project root
cd devops-challenge-ecs

# Start all services (app + Prometheus + Grafana + AlertManager)
docker-compose -f docker-compose-monitoring.yml up -d

# Check status
docker-compose -f docker-compose-monitoring.yml ps
```

### 2. Access Monitoring Tools

| Service | URL | Credentials |
|---------|-----|-------------|
| **Grafana** | http://localhost:3000 | admin / admin |
| **Prometheus** | http://localhost:9090 | N/A |
| **AlertManager** | http://localhost:9093 | N/A |
| **Application** | http://localhost:8080 | N/A |

### 3. View Pre-Built Dashboard

1. Open Grafana: http://localhost:3000
2. Login: `admin` / `admin`
3. Go to **Dashboards → Manage**
4. Select **Transaction API - Production Monitoring**
5. Explore metrics in real-time

---

## 📊 What's Monitored?

### HTTP Metrics (Application Layer)

| Metric | Description | Threshold | Alert |
|--------|-------------|-----------|-------|
| Request Rate | Requests per second | > 100 req/s | Yellow |
| Error Rate | HTTP 5xx percentage | > 1% | Warning |
| Latency P95 | 95th percentile latency | > 1s | Warning |
| Latency P99 | 99th percentile latency | > 2s | **Critical** |

**Panel:** "HTTP Request Rate (5m)", "HTTP Error Rate (5xx %)", "HTTP Latency Percentiles"

### JVM Metrics (Java Runtime)

| Metric | Description | Threshold | Alert |
|--------|-------------|-----------|-------|
| Heap Usage | JVM heap memory % | > 85% | Warning |
| Threads | Active thread count | > 200 | Warning |
| GC Time | Garbage collection pause | > 0.5s/min | Warning |
| CPU Usage | Process CPU | > 80% | Warning |

**Panel:** "JVM Heap Memory Usage (%)", "JVM Thread Count", "GC Pause Duration", "Process CPU Usage"

### Business Metrics (Custom)

| Metric | Description | Example |
|--------|-------------|---------|
| Transaction Amount | Sum of transaction amounts | `transaction_amount_total` |
| Cancel Rate | Transaction cancellations/sec | `rate(cancel_requests[5m])` |
| Fraud Check Time | Fraud validation latency | `fraud_check_duration_seconds` |

---

## ⚙️ Configuration Details

### Prometheus Configuration

**File:** `monitoring/prometheus.yml`

- **Scrape Interval:** 15 seconds
- **Evaluation Interval:** 15 seconds
- **Targets:**
  - Application: `http://transaction-api:8080/actuator/prometheus`
  - Prometheus: `http://localhost:9090/metrics`
  - AlertManager: `http://alertmanager:9093/metrics`
  - Grafana: `http://grafana:3000/metrics`

**Example Query (Prometheus UI):**
```promql
# Request rate per endpoint
rate(http_server_requests_seconds_count[5m])

# Error percentage
100 * (rate(http_server_requests_seconds_count{status=~"5.."}[5m]) / rate(http_server_requests_seconds_count[5m]))

# Latency percentiles
histogram_quantile(0.95, rate(http_server_requests_seconds_bucket[5m]))
```

### Alert Rules

**File:** `monitoring/prometheus-alerts.yml`

**Key Alerts:**

1. **HighJVMHeapUsage** (Warning)
   - Condition: Heap > 85%
   - Duration: 2 minutes
   - Action: Scale up or optimize GC

2. **CriticalJVMHeapUsage** (Critical)
   - Condition: Heap > 95%
   - Duration: 1 minute
   - Action: Immediate restart required

3. **HighErrorRate** (Warning)
   - Condition: 5xx error rate > 1%
   - Duration: 2 minutes
   - Action: Check logs, investigate failures

4. **CriticalErrorRate** (Critical)
   - Condition: 5xx error rate > 5%
   - Duration: 1 minute
   - Action: **Trigger immediate rollback**

5. **HighLatencyP99** (Critical)
   - Condition: P99 latency > 2s
   - Duration: 2 minutes
   - Action: Scale up or optimize queries

6. **ApplicationDown** (Critical)
   - Condition: Cannot reach `/actuator/health`
   - Duration: 30 seconds
   - Action: Check ECS task, container logs

---

## 🔔 AlertManager Routing

**File:** `monitoring/alertmanager.yml`

**Alert Routing Rules:**

```
Prometheus Alerts
├─ severity: critical
│  └─ Route: PagerDuty (immediate)
│     └─ Also to Slack #devops-alerts
│
├─ severity: warning
│  └─ Route: Slack #devops-alerts
│     └─ Repeat every 1 hour
│
└─ component: business
   └─ Route: Slack #business-monitoring + Email
```

**Environment Variables Needed:**

```bash
export SLACK_WEBHOOK_URL="https://hooks.slack.com/services/YOUR/WEBHOOK/URL"
export PAGERDUTY_SERVICE_KEY="YOUR_PAGERDUTY_KEY"
export SMTP_PASSWORD="YOUR_SMTP_PASSWORD"
```

---

## 📈 Grafana Dashboard Panels

The pre-built dashboard includes:

### Row 1: HTTP Metrics
1. **HTTP Request Rate (5m)** - Line chart of requests/sec per endpoint
2. **HTTP Error Rate (5xx %)** - Gauge showing % of errors

### Row 2: Latency & Memory
3. **HTTP Latency Percentiles** - P50/P95/P99 latency
4. **JVM Heap Memory Usage (%)** - Gauge of heap utilization

### Row 3: JVM & GC
5. **JVM Thread Count** - Live and peak threads
6. **GC Pause Duration** - Time spent in garbage collection

### Row 4: System
7. **Process CPU Usage** - CPU usage trend

---

## 🛠️ Manual Queries (Prometheus UI)

### Health Check

```promql
# Application health (1 = up, 0 = down)
up{job="transaction-api"}
```

### Throughput Analysis

```promql
# Requests per second by status
rate(http_server_requests_seconds_count[5m]) by (status)

# Request volume per endpoint
topk(10, rate(http_server_requests_seconds_count[5m]) by (handler))
```

### Performance Analysis

```promql
# Latency distribution
histogram_quantile(0.50, rate(http_server_requests_seconds_bucket[5m]))  # P50
histogram_quantile(0.95, rate(http_server_requests_seconds_bucket[5m]))  # P95
histogram_quantile(0.99, rate(http_server_requests_seconds_bucket[5m]))  # P99

# Slow requests (> 1 second)
sum(rate(http_server_requests_seconds_bucket{le="1.0"}[5m])) / sum(rate(http_server_requests_seconds_count[5m]))
```

### Resource Analysis

```promql
# JVM memory used percentage
100 * (jvm_memory_used_bytes / jvm_memory_max_bytes) by (area)

# Thread pool utilization
jvm_threads_live_threads / jvm_threads_daemon_threads

# GC frequency
increase(jvm_gc_pause_seconds_count[5m]) by (gc)
```

---

## 🚨 Common Troubleshooting

### Prometheus Not Scraping Application

```bash
# Check Prometheus target status
curl http://localhost:9090/api/v1/targets

# Verify application endpoint is accessible
curl http://transaction-api:8080/actuator/prometheus

# Check Prometheus logs
docker-compose -f docker-compose-monitoring.yml logs prometheus
```

### Grafana Dashboard Not Showing Data

```bash
# 1. Verify Prometheus datasource connection in Grafana UI
# 2. Check if metrics exist in Prometheus:
curl 'http://localhost:9090/api/v1/query?query=http_server_requests_seconds_count'

# 3. Restart Grafana
docker-compose -f docker-compose-monitoring.yml restart grafana
```

### Alerts Not Firing

```bash
# Check AlertManager config
curl http://localhost:9093/api/v1/alerts

# Verify alert rules in Prometheus
curl http://localhost:9090/api/v1/rules

# View alert history
curl 'http://localhost:9090/api/v1/alerts?active=true'
```

---

## 📋 Pre-Deployment Checklist

```bash
☐ Prometheus scraping application endpoint
☐ Grafana connected to Prometheus datasource
☐ Dashboard displaying metrics
☐ AlertManager receiving alerts from Prometheus
☐ Critical alerts configured for error rate > 5%
☐ Health check endpoint responding with 200 OK
☐ Container resource limits set appropriately
☐ Persistent volumes configured for data retention
```

---

## 🔄 Stop & Cleanup

```bash
# Stop all services
docker-compose -f docker-compose-monitoring.yml down

# Remove volumes (warning: deletes data)
docker-compose -f docker-compose-monitoring.yml down -v

# View logs
docker-compose -f docker-compose-monitoring.yml logs -f prometheus
docker-compose -f docker-compose-monitoring.yml logs -f grafana
docker-compose -f docker-compose-monitoring.yml logs -f alertmanager
```

---

## 📚 Further Reading

- [Prometheus Documentation](https://prometheus.io/docs/)
- [Grafana Dashboards](https://grafana.com/grafana/dashboards/)
- [Spring Boot Actuator Metrics](https://docs.spring.io/spring-boot/docs/current/reference/html/actuator.html)
- [PromQL Query Language](https://prometheus.io/docs/prometheus/latest/querying/basics/)

---

*Last Updated: 2026-07-17 | Production Ready*
