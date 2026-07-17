# ─────────────────────────────────────────────────────────────────
# Stage 1: Build (Maven + JDK 17)
# Imagem pesada usada APENAS para compilar e testar
# ─────────────────────────────────────────────────────────────────
FROM maven:3.9.6-eclipse-temurin-17 AS builder

WORKDIR /build

# 1. Copiar apenas o pom.xml primeiro para cachear dependências do Maven
# (layers de dependências só rebuilt quando o pom muda)
COPY pom.xml .
RUN mvn dependency:go-offline -B --no-transfer-progress

# 2. Copiar o código-fonte e fazer build (inclui testes)
COPY src ./src
RUN mvn clean package -B --no-transfer-progress -DskipTests=false

# ─────────────────────────────────────────────────────────────────
# Stage 2: Runtime (JRE mínimo — sem Maven, sem JDK)
# eclipse-temurin:17-jre-alpine: ~70MB (vs ~400MB com JDK)
# Sem shell interativo, sem pacotes desnecessários
# ─────────────────────────────────────────────────────────────────
FROM eclipse-temurin:17-jre-alpine AS runtime

# Usuário não-root para execução (security best practice)
RUN addgroup -S appgroup && adduser -S appuser -G appgroup

WORKDIR /app

# Copiar APENAS o jar final do stage de build
COPY --from=builder /build/target/transaction-api-*.jar app.jar

# Ajustar propriedade do arquivo para o usuário não-root
RUN chown appuser:appgroup app.jar

USER appuser

# Documentar a porta exposta (não publica automaticamente)
EXPOSE 8080

# Health check nativo do Docker (também verificado pelo ECS)
HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 \
  CMD wget -qO- http://localhost:8080/actuator/health | grep -q '"status":"UP"' || exit 1

# JVM flags otimizados para containers Fargate (0.25 vCPU / 512 MB)
ENV JAVA_OPTS="-XX:MaxRAMPercentage=75.0 -XX:+UseContainerSupport -XX:+OptimizeStringConcat -Djava.security.egd=file:/dev/./urandom"

ENTRYPOINT ["sh", "-c", "java $JAVA_OPTS -jar app.jar"]
