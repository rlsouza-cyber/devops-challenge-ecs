terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # Backend remoto: state no S3 + lock no DynamoDB
  # Nunca commitar o state no repositório
  backend "s3" {
    # Configurados via -backend-config no pipeline (não expostos aqui)
    # bucket = var.tf_state_bucket  ← passado pelo CI
    # key    = "hml/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true
    dynamodb_table = "fintech-tf-locks"
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Environment = "hml"
      Project     = "fintech-transaction-api"
      ManagedBy   = "terraform"
      Repository  = "gitlab.com/rlsouza-cyber/devops-challenge-ecs"
    }
  }
}

# ─── Data Sources ─────────────────────────────────────────────────────────────
data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "public" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

data "aws_caller_identity" "current" {}

# ─── GitLab OIDC Provider (criado uma vez por conta AWS) ─────────────────────
resource "aws_iam_openid_connect_provider" "gitlab" {
  url = "https://gitlab.com"
  client_id_list = ["https://gitlab.com"]
  thumbprint_list = ["b3dd7606d2b5a8b4a13771dbecc9ee1cecafa38a"]
}

# ─── Módulo ECR ───────────────────────────────────────────────────────────────
module "ecr" {
  source          = "../../modules/ecr"
  repository_name = "fintech/transaction-api"
  tags            = { Environment = "hml" }
}

# ─── Módulo IAM ───────────────────────────────────────────────────────────────
module "iam" {
  source               = "../../modules/iam"
  environment          = "hml"
  aws_region           = var.aws_region
  aws_account_id       = data.aws_caller_identity.current.account_id
  oidc_provider_arn    = aws_iam_openid_connect_provider.gitlab.arn
  gitlab_project_path  = var.gitlab_project_path
  allowed_branch       = "main"
  ecr_repository_arns  = [module.ecr.repository_arn]
  tf_state_bucket      = var.tf_state_bucket
  tf_lock_table        = "fintech-tf-locks"
}

# ─── Módulo ALB ───────────────────────────────────────────────────────────────
module "alb" {
  source            = "../../modules/alb"
  app_name          = "transaction-api"
  environment       = "hml"
  vpc_id            = data.aws_vpc.default.id
  public_subnet_ids = data.aws_subnets.public.ids
  internal          = false  # HML é acessível externamente para testes
}

# ─── Módulo ECS ───────────────────────────────────────────────────────────────
module "ecs" {
  source                 = "../../modules/ecs"
  app_name               = "transaction-api"
  environment            = "hml"
  aws_region             = var.aws_region
  ecr_repository_url     = module.ecr.repository_url
  image_tag              = var.image_tag
  task_execution_role_arn = module.iam.ecs_task_execution_role_arn
  task_cpu               = 256   # 0.25 vCPU (Free Tier friendly)
  task_memory            = 512   # 512 MB
  desired_count          = 1
  vpc_id                 = data.aws_vpc.default.id
  private_subnet_ids     = data.aws_subnets.public.ids  # Em HML, pode ser subnets públicas
  alb_security_group_id  = module.alb.alb_security_group_id
  target_group_arn       = module.alb.target_group_arn
  max_transaction_amount = "50000.00"   # Limite menor em HML
  fraud_check_enabled    = false
}

# ─── Outputs ───────────────────────────────────────────────────────────────────
output "alb_url"             { value = "http://${module.alb.alb_dns_name}" }
output "ecr_repository_url"  { value = module.ecr.repository_url }
output "gitlab_ci_role_arn"  { value = module.iam.gitlab_ci_role_arn }
output "ecs_cluster"         { value = module.ecs.cluster_name }
output "ecs_service"         { value = module.ecs.service_name }
