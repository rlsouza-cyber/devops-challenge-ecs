# ─── Módulo: ALB (Application Load Balancer) ─────────────────────────────────

resource "aws_lb" "this" {
  name               = "${var.app_name}-${var.environment}-alb"
  internal           = var.internal  # false = público, true = interno
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = var.public_subnet_ids

  enable_deletion_protection = var.environment == "prd" ? true : false

  tags = var.tags
}

resource "aws_lb_target_group" "app" {
  name        = "${var.app_name}-${var.environment}-tg"
  port        = 8080
  protocol    = "HTTP"
  vpc_id      = var.vpc_id
  target_type = "ip"  # Fargate usa IP (não instance)

  health_check {
    enabled             = true
    path                = "/actuator/health"  # Spring Boot Actuator
    port                = "traffic-port"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = 5
    interval            = 15
    matcher             = "200"
  }

  tags = var.tags
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}

# Security Group do ALB (aceita HTTP da internet)
resource "aws_security_group" "alb" {
  name        = "${var.app_name}-${var.environment}-alb-sg"
  description = "ALB — aceita HTTP externo"
  vpc_id      = var.vpc_id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "HTTP publico"
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Allow all outbound"
  }

  tags = var.tags
}

output "alb_dns_name"          { value = aws_lb.this.dns_name }
output "alb_arn"               { value = aws_lb.this.arn }
output "target_group_arn"      { value = aws_lb_target_group.app.arn }
output "alb_security_group_id" { value = aws_security_group.alb.id }
