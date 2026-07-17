terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = { source = "hashicorp/aws"; version = "~> 5.0" }
  }
  backend "s3" {
    region         = "us-east-1"
    encrypt        = true
    dynamodb_table = "fintech-tf-locks"
  }
}

provider "aws" {
  region = var.aws_region
  default_tags {
    tags = {
      Environment = "prd"
      Project     = "fintech-transaction-api"
      ManagedBy   = "terraform"
      Repository  = "gitlab.com/rlsouza-cyber/devops-challenge-ecs"
    }
  }
}

data "aws_vpc" "default"       { default = true }
data "aws_subnets" "public"    { filter { name = "vpc-id"; values = [data.aws_vpc.default.id] } }
data "aws_caller_identity" "current" {}

# Em PRD, reutiliza o OIDC provider já criado em HML (apenas 1 por conta)
data "aws_iam_openid_connect_provider" "gitlab" {
  url = "https://gitlab.com"
}

module "ecr" {
  source          = "../../modules/ecr"
  repository_name = "fintech/transaction-api"
  tags            = { Environment = "prd" }
}

module "iam" {
  source              = "../../modules/iam"
  environment         = "prd"
  aws_region          = var.aws_region
  aws_account_id      = data.aws_caller_identity.current.account_id
  oidc_provider_arn   = data.aws_iam_openid_connect_provider.gitlab.arn
  gitlab_project_path = var.gitlab_project_path
  allowed_branch      = "main"
  ecr_repository_arns = [module.ecr.repository_arn]
  tf_state_bucket     = var.tf_state_bucket
  tf_lock_table       = "fintech-tf-locks"
}

module "alb" {
  source            = "../../modules/alb"
  app_name          = "transaction-api"
  environment       = "prd"
  vpc_id            = data.aws_vpc.default.id
  public_subnet_ids = data.aws_subnets.public.ids
  internal          = false
}

module "ecs" {
  source                  = "../../modules/ecs"
  app_name                = "transaction-api"
  environment             = "prd"
  aws_region              = var.aws_region
  ecr_repository_url      = module.ecr.repository_url
  image_tag               = var.image_tag
  task_execution_role_arn = module.iam.ecs_task_execution_role_arn
  task_cpu                = 256
  task_memory             = 512
  desired_count           = 2    # PRD: alta disponibilidade com 2 replicas
  vpc_id                  = data.aws_vpc.default.id
  private_subnet_ids      = data.aws_subnets.public.ids
  alb_security_group_id   = module.alb.alb_security_group_id
  target_group_arn        = module.alb.target_group_arn
  max_transaction_amount  = "100000.00"  # Limite completo em PRD
  fraud_check_enabled     = true
}

output "alb_url"            { value = "http://${module.alb.alb_dns_name}" }
output "ecr_repository_url" { value = module.ecr.repository_url }
output "gitlab_ci_role_arn" { value = module.iam.gitlab_ci_role_arn }
