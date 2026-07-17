# ─── Módulo: ECS Fargate ─────────────────────────────────────────────────────

resource "aws_ecs_cluster" "this" {
  name = "${var.app_name}-${var.environment}"

  setting {
    name  = "containerInsights"
    value = "enabled"  # CloudWatch Container Insights para observabilidade
  }

  tags = var.tags
}

resource "aws_ecs_cluster_capacity_providers" "this" {
  cluster_name       = aws_ecs_cluster.this.name
  capacity_providers = ["FARGATE", "FARGATE_SPOT"]

  default_capacity_provider_strategy {
    capacity_provider = "FARGATE"
    weight            = 1
  }
}

# ─── CloudWatch Log Group ─────────────────────────────────────────────────────
resource "aws_cloudwatch_log_group" "app" {
  name              = "/ecs/${var.app_name}/${var.environment}"
  retention_in_days = 30
  tags              = var.tags
}

# ─── SSM Parameters (configuração externa — nunca hardcoded na imagem) ────────
resource "aws_ssm_parameter" "max_amount" {
  name  = "/fintech/${var.environment}/transaction/max-amount"
  type  = "String"
  value = var.max_transaction_amount
  tags  = var.tags
}

resource "aws_ssm_parameter" "fraud_check" {
  name  = "/fintech/${var.environment}/feature/fraud-check-enabled"
  type  = "String"
  value = tostring(var.fraud_check_enabled)
  tags  = var.tags
}

# ─── Task Definition ──────────────────────────────────────────────────────────
resource "aws_ecs_task_definition" "app" {
  family                   = "${var.app_name}-${var.environment}"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = var.task_cpu     # 256 = 0.25 vCPU
  memory                   = var.task_memory  # 512 MB
  execution_role_arn       = var.task_execution_role_arn

  container_definitions = jsonencode([{
    name      = var.app_name
    image     = "${var.ecr_repository_url}:${var.image_tag}"
    essential = true

    portMappings = [{
      containerPort = 8080
      hostPort      = 8080
      protocol      = "tcp"
    }]

    # Configurações externas injetadas pelo ECS via SSM Parameter Store
    # Nunca hardcoded no Dockerfile ou repositório
    secrets = [
      {
        name      = "APP_TRANSACTION_MAX_AMOUNT"
        valueFrom = aws_ssm_parameter.max_amount.arn
      },
      {
        name      = "APP_FEATURE_FRAUD_CHECK_ENABLED"
        valueFrom = aws_ssm_parameter.fraud_check.arn
      }
    ]

    environment = [
      { name = "SPRING_PROFILES_ACTIVE", value = var.environment },
      { name = "SERVER_PORT",            value = "8080" }
    ]

    # Health check do container (antes do ALB target group)
    healthCheck = {
      command     = ["CMD-SHELL", "wget -qO- http://localhost:8080/actuator/health | grep -q UP || exit 1"]
      interval    = 30
      timeout     = 5
      retries     = 3
      startPeriod = 60  # Tempo de warm-up do Spring Boot
    }

    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.app.name
        "awslogs-region"        = var.aws_region
        "awslogs-stream-prefix" = "ecs"
      }
    }
  }])

  tags = var.tags
}

# ─── ECS Service ─────────────────────────────────────────────────────────────
resource "aws_ecs_service" "app" {
  name                               = "${var.app_name}-${var.environment}"
  cluster                            = aws_ecs_cluster.this.id
  task_definition                    = aws_ecs_task_definition.app.arn
  desired_count                      = var.desired_count
  launch_type                        = "FARGATE"
  health_check_grace_period_seconds  = 90  # Aguarda Spring Boot inicializar

  # Rolling Update: zero-downtime sem necessidade de CodeDeploy
  # min=100% garante que tasks antigas só são removidas após novas estarem saudáveis
  deployment_minimum_healthy_percent = 100
  deployment_maximum_percent         = 200

  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [aws_security_group.app.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = var.target_group_arn
    container_name   = var.app_name
    container_port   = 8080
  }

  # Impede que o Terraform destrua o serviço ao atualizar apenas a image tag
  # (o CI/CD cuida das atualizações de imagem via force-new-deployment)
  lifecycle {
    ignore_changes = [task_definition, desired_count]
  }

  tags = var.tags
}

# ─── Security Group do App (apenas recebe tráfego do ALB) ────────────────────
resource "aws_security_group" "app" {
  name        = "${var.app_name}-${var.environment}-app-sg"
  description = "Permite trafego apenas do ALB para a aplicacao"
  vpc_id      = var.vpc_id

  ingress {
    description     = "HTTP do ALB"
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [var.alb_security_group_id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Allow all outbound (AWS APIs, ECR, SSM)"
  }

  tags = var.tags
}
