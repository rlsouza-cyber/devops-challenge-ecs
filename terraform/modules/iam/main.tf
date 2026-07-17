# ─── Módulo: IAM — Role OIDC para GitLab CI ────────────────────────────────
# Permite que o pipeline GitLab assuma roles AWS sem credenciais estáticas

# Trust policy: aceita tokens JWT do GitLab para o projeto específico
data "aws_iam_policy_document" "gitlab_oidc_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }

    condition {
      test     = "StringLike"
      variable = "gitlab.com:sub"
      # Restringe ao projeto e branch específicos (least privilege)
      values   = ["project_path:${var.gitlab_project_path}:ref_type:branch:ref:${var.allowed_branch}"]
    }
  }
}

# Role que o GitLab assume via OIDC
resource "aws_iam_role" "gitlab_ci" {
  name               = "gitlab-oidc-ecs-${var.environment}"
  assume_role_policy = data.aws_iam_policy_document.gitlab_oidc_trust.json
  tags               = var.tags
}

# Permissões mínimas para o pipeline CI/CD (least privilege)
data "aws_iam_policy_document" "ci_permissions" {
  # ECR — push/pull de imagens
  statement {
    effect = "Allow"
    actions = [
      "ecr:GetDownloadUrlForLayer",
      "ecr:BatchGetImage",
      "ecr:BatchCheckLayerAvailability",
      "ecr:PutImage",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:GetAuthorizationToken",
    ]
    resources = var.ecr_repository_arns
  }

  statement {
    effect    = "Allow"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  # ECS — atualizar serviço e aguardar estabilização
  statement {
    effect = "Allow"
    actions = [
      "ecs:UpdateService",
      "ecs:DescribeServices",
      "ecs:DescribeTaskDefinition",
      "ecs:RegisterTaskDefinition",
      "ecs:ListTasks",
      "ecs:DescribeTasks",
    ]
    resources = ["arn:aws:ecs:${var.aws_region}:${var.aws_account_id}:*"]
  }

  # SSM — ler parâmetros de configuração
  statement {
    effect    = "Allow"
    actions   = ["ssm:GetParameters", "ssm:GetParameter"]
    resources = ["arn:aws:ssm:${var.aws_region}:${var.aws_account_id}:parameter/fintech/${var.environment}/*"]
  }

  # ALB — smoke test pós-deploy
  statement {
    effect    = "Allow"
    actions   = ["elasticloadbalancing:DescribeLoadBalancers"]
    resources = ["*"]
  }

  # Terraform state (S3 + DynamoDB)
  statement {
    effect    = "Allow"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:ListBucket"]
    resources = [
      "arn:aws:s3:::${var.tf_state_bucket}",
      "arn:aws:s3:::${var.tf_state_bucket}/*",
    ]
  }

  statement {
    effect    = "Allow"
    actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:DeleteItem"]
    resources = ["arn:aws:dynamodb:${var.aws_region}:${var.aws_account_id}:table/${var.tf_lock_table}"]
  }
}

resource "aws_iam_role_policy" "ci_permissions" {
  name   = "gitlab-ci-permissions-${var.environment}"
  role   = aws_iam_role.gitlab_ci.id
  policy = data.aws_iam_policy_document.ci_permissions.json
}

# ─── Role de Execução do ECS (Task Execution Role) ─────────────────────────
resource "aws_iam_role" "ecs_task_execution" {
  name = "ecs-task-execution-${var.environment}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "ecs_task_execution_basic" {
  role       = aws_iam_role.ecs_task_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# Permissão para ler segredos do SSM (injetados no container pelo ECS)
resource "aws_iam_role_policy" "ecs_ssm_read" {
  name = "ecs-ssm-read-${var.environment}"
  role = aws_iam_role.ecs_task_execution.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = ["ssm:GetParameters", "kms:Decrypt"]
      Resource = [
        "arn:aws:ssm:${var.aws_region}:${var.aws_account_id}:parameter/fintech/${var.environment}/*"
      ]
    }]
  })
}
