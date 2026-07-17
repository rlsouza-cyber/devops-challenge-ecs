# ─── Módulo: ECR ─────────────────────────────────────────────────────────────

resource "aws_ecr_repository" "this" {
  name                 = var.repository_name
  image_tag_mutability = "IMMUTABLE"  # Impede sobrescrever tags (rastreabilidade)

  image_scanning_configuration {
    scan_on_push = true  # Scan básico automático do ECR ao fazer push
  }

  encryption_configuration {
    encryption_type = "KMS"
  }

  tags = var.tags
}

# Política de ciclo de vida: manter apenas as 30 imagens mais recentes por branch
resource "aws_ecr_lifecycle_policy" "this" {
  repository = aws_ecr_repository.this.name

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Manter apenas 30 imagens tagged por branch"
        selection = {
          tagStatus     = "tagged"
          tagPrefixList = ["main", "develop", "hml"]
          countType     = "imageCountMoreThan"
          countNumber   = 30
        }
        action = { type = "expire" }
      },
      {
        rulePriority = 2
        description  = "Remover imagens untagged após 7 dias"
        selection = {
          tagStatus   = "untagged"
          countType   = "sinceImagePushed"
          countUnit   = "days"
          countNumber = 7
        }
        action = { type = "expire" }
      }
    ]
  })
}
